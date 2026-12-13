import fetch from "node-fetch";

export interface EspnCompetitor {
  id: string;
  homeAway: string;
  score?: string;
  /** Points per period when the scoreboard includes them. Not always present. */
  linescores?: unknown;
  team: {
    id: string;
    displayName: string;
    abbreviation: string;
    logo?: string;
  };
}

export interface EspnCompetitionNote {
  type?: string;
  headline?: string;
}

export interface EspnEvent {
  id: string;
  date?: string;
  competitions?: Array<{
    /** Bowl name or CFP round label — keep in sync with iOS ESPN parsing. */
    notes?: EspnCompetitionNote[];
    competitors?: EspnCompetitor[];
    status?: {
      type?: {
        completed?: boolean;
        state?: string;
        /** e.g. `STATUS_CANCELED` — keep in sync with iOS `ESPNService.canonicalDisruptionLabel`. */
        name?: string;
        shortDetail?: string;
        detail?: string;
      };
    };
    odds?: Array<{
      spread?: number;
      details?: string;
      homeTeamOdds?: { favorite?: boolean };
      awayTeamOdds?: { favorite?: boolean };
    }>;
    broadcasts?: Array<{ market?: string; names?: string[] }>;
    geoBroadcasts?: Array<{ media?: { shortName?: string; name?: string } }>;
    neutralSite?: boolean;
  }>;
}

export interface ParsedEventScores {
  homeScore: number | null;
  awayScore: number | null;
  homeTeamId: string;
  awayTeamId: string;
  completed: boolean;
  inProgress: boolean;
  /** Per-period points. Null when ESPN omitted linescores or any entry was unusable. */
  homeLineScores?: number[] | null;
  awayLineScores?: number[] | null;
  /** False when slate team ids could not both be matched on the ESPN competitors. */
  teamIdsMatched?: boolean;
}

function storedScoreNumber(raw: unknown): number | null {
  return typeof raw === "number" && Number.isFinite(raw) ? raw : null;
}

/**
 * True when the stored slate already has meaningful scores (lock home/away orientation).
 * ESPN sends `"0"` for unstarted games; a scoring pass can persist `0`/`0` while still
 * `scheduled` — that must not block bowl team refresh.
 */
export function gameHasRecordedScores(game: {
  homeScore?: unknown;
  awayScore?: unknown;
  status?: unknown;
}): boolean {
  const status = typeof game.status === "string" ? game.status : "";
  if (status === "inProgress" || status === "final") return true;

  const home = storedScoreNumber(game.homeScore);
  const away = storedScoreNumber(game.awayScore);
  if (home == null && away == null) return false;
  if (status === "scheduled" && home === 0 && away === 0) return false;

  return true;
}

const SCOREBOARD_BASE =
  "https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard";

const SUMMARY_BASE =
  "https://site.api.espn.com/apis/site/v2/sports/football/college-football/summary";

/** Primary postseason headline (bowl title or CFP round). */
export function competitionEventNote(event: EspnEvent): string | null {
  const notes = event.competitions?.[0]?.notes;
  if (!notes?.length) return null;
  for (const note of notes) {
    const headline = note.headline?.trim();
    if (headline) return headline;
  }
  return null;
}

export function scoreboardURL(options?: { week?: number; seasonType?: number }): string {
  const params = new URLSearchParams({ groups: "80", limit: "300" });
  if (options?.week != null) params.set("week", String(options.week));
  if (options?.seasonType != null) params.set("seasontype", String(options.seasonType));
  return `${SCOREBOARD_BASE}?${params.toString()}`;
}

export function parseCompetitorScore(raw: string | undefined): number | null {
  if (raw == null || raw.trim() === "") return null;
  const value = Number(raw);
  return Number.isFinite(value) ? value : null;
}

/**
 * ESPN linescores are points scored in each period (not a running total).
 * One bad entry drops the list so halftime math cannot run on a hole.
 */
export function parseLineScoreList(raw: unknown): number[] | null {
  if (!Array.isArray(raw) || raw.length === 0) return null;
  const scores: number[] = [];
  for (const item of raw) {
    const value = lineScoreValue(item);
    if (value == null || value < 0) return null;
    scores.push(value);
  }
  return scores;
}

function lineScoreValue(item: unknown): number | null {
  if (typeof item === "number" && Number.isFinite(item)) return item;
  if (typeof item === "string" && item.trim() !== "") {
    const parsed = Number(item);
    return Number.isFinite(parsed) ? parsed : null;
  }
  if (!item || typeof item !== "object") return null;
  const record = item as { value?: unknown; displayValue?: unknown };
  if (typeof record.value === "number" && Number.isFinite(record.value)) return record.value;
  if (typeof record.displayValue === "string" && record.displayValue.trim() !== "") {
    const parsed = Number(record.displayValue);
    return Number.isFinite(parsed) ? parsed : null;
  }
  return null;
}

export async function fetchScoreboard(options?: {
  week?: number;
  seasonType?: number;
  timeoutMs?: number;
}): Promise<EspnEvent[]> {
  const url = scoreboardURL(options);
  const timeoutMs = options?.timeoutMs ?? 10_000;
  const res = await fetch(url, { timeout: timeoutMs });
  if (!res.ok) {
    throw new Error(`ESPN scoreboard failed: ${res.status}`);
  }
  const json = (await res.json()) as { events?: EspnEvent[] };
  return json.events ?? [];
}

/**
 * Favorite for a stored slate: flags first, then ESPN's home-centric spread
 * (negative = home favored, positive = away favored). Never default to away
 * just because `homeTeamOdds.favorite` is missing.
 */
export function resolveSpreadTeamId(options: {
  homeTeamId: string;
  awayTeamId: string;
  spread?: number;
  homeFavorite?: boolean;
  awayFavorite?: boolean;
}): string {
  if (options.homeFavorite === true) return options.homeTeamId;
  if (options.awayFavorite === true) return options.awayTeamId;
  if (typeof options.spread === "number" && options.spread > 0) return options.awayTeamId;
  return options.homeTeamId;
}

/** Reference line from the scoreboard. Not the graded league spread. */
export function liveSpreadFromEvent(
  event: EspnEvent,
  homeTeamId: string,
  awayTeamId: string
): { liveSpread: number; liveSpreadTeamId: string } | null {
  const odds = event.competitions?.[0]?.odds?.[0];
  if (!odds || typeof odds.spread !== "number" || !Number.isFinite(odds.spread)) return null;
  return {
    liveSpread: Math.abs(odds.spread),
    liveSpreadTeamId: resolveSpreadTeamId({
      homeTeamId,
      awayTeamId,
      spread: odds.spread,
      homeFavorite: odds.homeTeamOdds?.favorite,
      awayFavorite: odds.awayTeamOdds?.favorite,
    }),
  };
}

function espnStatusToken(raw: string | undefined): string | null {
  if (raw == null) return null;
  const token = raw.trim().toUpperCase();
  return token.length > 0 ? token : null;
}

function disruptionFromToken(token: string): string | null {
  if (token.includes("POSTPON")) return "Postponed";
  if (token.includes("CANCEL")) return "Canceled";
  if (token.includes("SUSPEND")) return "Suspended";
  if (token.includes("DELAY")) return "Delayed";
  return null;
}

/** ESPN postponed/canceled/etc. tokens — mirror `ESPNService.canonicalDisruptionLabel` on iOS. */
export function espnDisruptionLabel(
  name?: string,
  shortDetail?: string,
  detail?: string
): string | null {
  const nameToken = espnStatusToken(name);
  if (nameToken) {
    const fromName = disruptionFromToken(nameToken);
    if (fromName) return fromName;
    // When ESPN sends `STATUS_*`, the name wins over incidental shortDetail text.
    if (nameToken.startsWith("STATUS_")) return null;
  }
  for (const raw of [shortDetail, detail]) {
    const token = espnStatusToken(raw);
    if (!token) continue;
    const label = disruptionFromToken(token);
    if (label) return label;
  }
  return null;
}

export function eventSummaryURL(eventId: string): string {
  return `${SUMMARY_BASE}?event=${encodeURIComponent(eventId)}`;
}

/** Single-event ESPN summary — same competition shape as scoreboard events. */
export async function fetchEspnEventSummary(
  eventId: string,
  options?: { timeoutMs?: number }
): Promise<EspnEvent | null> {
  const id = eventId.trim();
  if (!id) return null;
  const timeoutMs = options?.timeoutMs ?? 8_000;
  const res = await fetch(eventSummaryURL(id), { timeout: timeoutMs });
  if (!res.ok) return null;
  const json = (await res.json()) as { header?: { competitions?: EspnEvent["competitions"] }; id?: string };
  const header = json.header;
  if (!header?.competitions?.length) return null;
  return { id: json.id ?? id, competitions: header.competitions };
}

/** True when ESPN reports the game canceled (not merely postponed). */
export function espnCanceledStatus(name?: string, shortDetail?: string, detail?: string): boolean {
  const nameToken = espnStatusToken(name);
  if (nameToken) {
    if (nameToken.includes("CANCEL")) return true;
    if (nameToken.startsWith("STATUS_")) return false;
  }
  for (const raw of [shortDetail, detail]) {
    const token = espnStatusToken(raw);
    if (token?.includes("CANCEL")) return true;
  }
  return false;
}

export function espnCompetitionCanceled(
  competition: NonNullable<EspnEvent["competitions"]>[0]
): boolean {
  const type = competition.status?.type;
  return espnCanceledStatus(type?.name, type?.shortDetail, type?.detail);
}

/** True when ESPN reports the game postponed (not canceled). */
export function espnPostponedStatus(name?: string, shortDetail?: string, detail?: string): boolean {
  const nameToken = espnStatusToken(name);
  if (nameToken) {
    if (nameToken.includes("POSTPON")) return true;
    if (nameToken.startsWith("STATUS_")) return false;
  }
  for (const raw of [shortDetail, detail]) {
    const token = espnStatusToken(raw);
    if (token?.includes("POSTPON")) return true;
  }
  return false;
}

export function espnCompetitionPostponed(
  competition: NonNullable<EspnEvent["competitions"]>[0]
): boolean {
  const type = competition.status?.type;
  if (espnCanceledStatus(type?.name, type?.shortDetail, type?.detail)) return false;
  return espnPostponedStatus(type?.name, type?.shortDetail, type?.detail);
}

function competitionProgress(competition: NonNullable<EspnEvent["competitions"]>[0]): {
  completed: boolean;
  inProgress: boolean;
} {
  const type = competition.status?.type;
  const state = type?.state ?? "";
  if (state === "in") {
    return { completed: false, inProgress: true };
  }
  if (espnDisruptionLabel(type?.name, type?.shortDetail, type?.detail)) {
    return { completed: false, inProgress: false };
  }
  return {
    completed: type?.completed === true,
    inProgress: state === "in",
  };
}

/** True when every non-voided slate game is `final` — used before auto-scoring a week. */
export function allSlateGamesFinal(
  games: Array<{ status: string; voided?: boolean }>
): boolean {
  const active = games.filter((g) => g.status !== "voided" && g.voided !== true);
  return active.length > 0 && active.every((g) => g.status === "final");
}

/**
 * Map ESPN competitor scores onto a stored slate's home/away team ids.
 * Never falls back to positional `homeAway` matching. When either id is missing,
 * scores and line scores are left null and `teamIdsMatched` is false.
 */
export function parseSlateEventScores(
  event: EspnEvent,
  slateHomeTeamId: string,
  slateAwayTeamId: string
): ParsedEventScores | null {
  const competition = event.competitions?.[0];
  if (!competition?.competitors || competition.competitors.length < 2) {
    return null;
  }
  const { completed, inProgress } = competitionProgress(competition);
  const homeComp = competition.competitors.find((c) => c.team.id === slateHomeTeamId);
  const awayComp = competition.competitors.find((c) => c.team.id === slateAwayTeamId);
  if (!homeComp || !awayComp) {
    return {
      homeScore: null,
      awayScore: null,
      homeTeamId: slateHomeTeamId,
      awayTeamId: slateAwayTeamId,
      completed,
      inProgress,
      homeLineScores: null,
      awayLineScores: null,
      teamIdsMatched: false,
    };
  }
  return {
    homeScore: parseCompetitorScore(homeComp.score),
    awayScore: parseCompetitorScore(awayComp.score),
    homeTeamId: slateHomeTeamId,
    awayTeamId: slateAwayTeamId,
    completed,
    inProgress,
    homeLineScores: parseLineScoreList(homeComp.linescores),
    awayLineScores: parseLineScoreList(awayComp.linescores),
    teamIdsMatched: true,
  };
}

/** ESPN `homeAway` orientation — for tests and non-slate consumers only. */
export function parseEventScores(event: EspnEvent): ParsedEventScores | null {
  const competition = event.competitions?.[0];
  if (!competition?.competitors || competition.competitors.length < 2) {
    return null;
  }
  const home = competition.competitors.find((c) => c.homeAway === "home");
  const away = competition.competitors.find((c) => c.homeAway === "away");
  if (!home || !away) return null;
  const { completed, inProgress } = competitionProgress(competition);
  return {
    homeScore: parseCompetitorScore(home.score),
    awayScore: parseCompetitorScore(away.score),
    homeTeamId: home.team.id,
    awayTeamId: away.team.id,
    completed,
    inProgress,
    homeLineScores: parseLineScoreList(home.linescores),
    awayLineScores: parseLineScoreList(away.linescores),
    teamIdsMatched: true,
  };
}

/** Final only when ESPN says complete *and* both scores are present — never invent 0–0. */
export function nextGameStatus(
  current: "scheduled" | "inProgress" | "final",
  parsed: ParsedEventScores | null
): "scheduled" | "inProgress" | "final" {
  if (!parsed) return current;
  const hasScores = parsed.homeScore != null && parsed.awayScore != null;
  if (parsed.completed && hasScores) return "final";
  if (parsed.inProgress) return "inProgress";
  return current;
}

/**
 * `lockAndScoreWeeks` status — never mark `final` unless scores are being written
 * (`scoredParsed`). Without matched scores at most `scheduled` → `inProgress`.
 */
export function nextLockAndScoreStatus(
  current: "scheduled" | "inProgress" | "final" | "voided",
  parsed: ParsedEventScores | null,
  scoredParsed: ParsedEventScores | null
): "scheduled" | "inProgress" | "final" | "voided" {
  if (current === "final") return "final";
  if (current === "voided") return "voided";
  if (scoredParsed) return nextGameStatus(current, scoredParsed);
  if (!parsed) return current;
  if (parsed.inProgress && current === "scheduled") return "inProgress";
  return current;
}

export function slateGameNeedsWrite(
  game: {
    status: string;
    homeScore?: number | null;
    awayScore?: number | null;
  },
  nextStatus: string,
  parsed: ParsedEventScores
): boolean {
  if (parsed.teamIdsMatched === false) return false;
  if (game.status !== nextStatus) return true;
  if (parsed.homeScore != null && game.homeScore !== parsed.homeScore) return true;
  if (parsed.awayScore != null && game.awayScore !== parsed.awayScore) return true;
  return false;
}

const ESPN_NCAA_TEAM_LOGO_BASE = "https://a.espncdn.com/i/teamlogos/ncaa/500";

/** True when `id` is a positive base-10 integer (excludes bowl TBD placeholders like -1). */
function isPositiveNumericTeamId(id: string): boolean {
  if (!/^\d+$/.test(id)) return false;
  const n = Number(id);
  return Number.isSafeInteger(n) && n > 0;
}

/** ESPN logo href when present; otherwise the standard NCAA CDN URL for a positive numeric `team.id`.
 * Keep in sync with `TeamDisplay.resolvedEspnTeamLogoURL` in iOS `TeamRankLookup.swift`. */
export function resolveEspnTeamLogoUrl(team: { id: string; logo?: string }): string | null {
  const logo = typeof team.logo === "string" ? team.logo.trim() : "";
  if (logo) return logo;
  const id = typeof team.id === "string" ? team.id.trim() : "";
  if (isPositiveNumericTeamId(id)) return `${ESPN_NCAA_TEAM_LOGO_BASE}/${id}.png`;
  return null;
}
