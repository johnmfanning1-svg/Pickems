import { clipPushText, formatLeagueNames, uniqueLeagueNames } from "./pushLeagueList";
import { MAX_PUSH_BODY_LENGTH, MAX_PUSH_TITLE_LENGTH } from "./pushCopy";
import { gameIsLocked } from "./pickLock";
import { kickoffMillisFromUnknown } from "./bowlDayBeforeReminder";

export const PLAYOFF_MATCHUP_PICKABLE_TITLE = "Playoff pick ready";

export type PlayoffGameSnapshot = {
  teamsPending?: unknown;
  isPlayoff?: unknown;
  playoffRound?: unknown;
  voided?: unknown;
  status?: unknown;
};

/** Playoff / CFP slate game (not a non-playoff bowl). */
export function isPlayoffSlateGame(game: PlayoffGameSnapshot): boolean {
  if (game.isPlayoff === true) return true;
  const round = game.playoffRound;
  return typeof round === "string" && round.length > 0;
}

export function isVoidedGame(game: { voided?: unknown; status?: unknown }): boolean {
  return game.voided === true || game.status === "voided";
}

export type PlayoffPushWeekContext = {
  status?: unknown;
  pickLockMode?: unknown;
  remainingLockAt?: unknown;
  pickDeadline?: unknown;
  gameKickoffs?: Record<string, unknown>;
};

export function gamePickableForPlayoffPush(
  game: PlayoffGameSnapshot & { id: string; kickoff?: unknown },
  week: PlayoffPushWeekContext,
  nowMs: number
): boolean {
  if (week.status !== "picking") return false;
  if (!isPlayoffSlateGame(game)) return false;
  if (isVoidedGame(game) || game.teamsPending === true) return false;
  const kickoffMs = kickoffMillisFromUnknown(game.kickoff);
  if (kickoffMs == null || kickoffMs <= nowMs) return false;
  if (gameIsLocked(week, game.id, game.kickoff, nowMs)) return false;
  return true;
}

/** True when both teams just became set on a playoff game. */
export function playoffMatchupBecamePickable(
  before: PlayoffGameSnapshot,
  after: PlayoffGameSnapshot
): boolean {
  if (!isPlayoffSlateGame(after)) return false;
  if (isVoidedGame(after)) return false;
  const wasPending = before.teamsPending === true;
  const nowPending = after.teamsPending === true;
  if (!wasPending || nowPending) return false;
  return true;
}

export function playoffMatchupBecamePickableFromStored(
  stored: PlayoffGameSnapshot,
  patch: PlayoffGameSnapshot
): boolean {
  const before = stored;
  const after = { ...stored, ...patch };
  return playoffMatchupBecamePickable(before, after);
}

export type PlayoffLeagueTarget = {
  groupId: string;
  weekId: string;
  leagueName: string;
};

export type PlayoffMatchupPlan = {
  userId: string;
  gameId: string;
  title: string;
  body: string;
  leagues: PlayoffLeagueTarget[];
  matchupLabel: string;
};

export function matchupLabelFromGame(game: {
  awayTeamAbbreviation?: unknown;
  homeTeamAbbreviation?: unknown;
  awayTeamName?: unknown;
  homeTeamName?: unknown;
}): string {
  const away = teamShort(game.awayTeamAbbreviation, game.awayTeamName, "Away");
  const home = teamShort(game.homeTeamAbbreviation, game.homeTeamName, "Home");
  return `${away} at ${home}`;
}

function teamShort(abbrev: unknown, name: unknown, fallback: string): string {
  if (typeof abbrev === "string" && abbrev.trim()) return abbrev.trim();
  if (typeof name === "string" && name.trim()) {
    const trimmed = name.trim();
    return trimmed.length <= 12 ? trimmed : trimmed.slice(0, 11) + "…";
  }
  return fallback;
}

/** Leagues where the member has not picked this game yet. */
export function leagueTargetsWithoutPick(input: {
  gameId: string;
  leagues: ReadonlyArray<
    PlayoffLeagueTarget & {
      memberIds: readonly string[];
      picksByUserId: ReadonlyMap<string, Record<string, string>>;
    }
  >;
  userId: string;
}): PlayoffLeagueTarget[] {
  const { gameId, userId } = input;
  const out: PlayoffLeagueTarget[] = [];
  for (const league of input.leagues) {
    if (!league.memberIds.includes(userId)) continue;
    const picks = league.picksByUserId.get(userId) ?? {};
    const picked = picks[gameId];
    if (typeof picked === "string" && picked.length > 0) continue;
    out.push({
      groupId: league.groupId,
      weekId: league.weekId,
      leagueName: league.leagueName,
    });
  }
  return out;
}

export function buildPlayoffMatchupPlans(input: {
  gameId: string;
  matchupLabel: string;
  /** Per user — already aggregated league targets. */
  byUser: ReadonlyMap<string, PlayoffLeagueTarget[]>;
}): PlayoffMatchupPlan[] {
  const plans: PlayoffMatchupPlan[] = [];
  for (const [userId, leagues] of input.byUser) {
    if (!userId || leagues.length === 0) continue;
    const names = uniqueLeagueNames(leagues.map((l) => l.leagueName));
    const body = clipPushText(
      playoffMatchupPushBody(input.matchupLabel, names),
      MAX_PUSH_BODY_LENGTH
    );
    plans.push({
      userId,
      gameId: input.gameId,
      title: clipPushText(PLAYOFF_MATCHUP_PICKABLE_TITLE, MAX_PUSH_TITLE_LENGTH),
      body,
      leagues,
      matchupLabel: input.matchupLabel,
    });
  }
  plans.sort((a, b) => (a.userId < b.userId ? -1 : a.userId > b.userId ? 1 : 0));
  return plans;
}

export function playoffMatchupPushBody(matchup: string, leagueNames: string[]): string {
  const label = matchup.trim() || "A playoff game";
  const leagues = formatLeagueNames(leagueNames);
  if (!leagues) {
    return `${label} is ready. Make your pick before kickoff.`;
  }
  return `${label} is ready in ${leagues}. Make your pick before kickoff.`;
}
