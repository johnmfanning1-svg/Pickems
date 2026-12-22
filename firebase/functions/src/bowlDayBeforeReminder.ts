import { gameIsLocked } from "./pickLock";
import { isVoidedSlateGame, pickedTeamId } from "./scoring";
import { MAX_PUSH_BODY_LENGTH, MAX_PUSH_TITLE_LENGTH } from "./pushCopy";
import { clipPushText, formatLeagueNames } from "./pushLeagueList";

export const MS_PER_MINUTE = 60 * 1000;
export const MS_PER_HOUR = 60 * MS_PER_MINUTE;

export const BOWL_DAY_BEFORE_TITLE = "Picks due soon";

export type BowlDayGame = {
  id: string;
  kickoff?: unknown;
  teamsPending?: unknown;
  voided?: boolean;
  status?: string;
  playoffPickableNotifyPending?: boolean;
};

export type BowlDayWeekContext = {
  pickLockMode?: unknown;
  remainingLockAt?: unknown;
  pickDeadline?: unknown;
  gameKickoffs?: Record<string, unknown>;
};

/** Eastern calendar day for a kickoff instant (`YYYY-MM-DD`). */
export function gameDayKeyEastern(kickoffMs: number): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/New_York",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(kickoffMs));
}

/** True when the first kickoff of a game day falls in the 24h reminder window. */
export function in24hWindowBeforeFirstKickoff(firstKickoffMs: number, nowMs: number): boolean {
  const msUntil = firstKickoffMs - nowMs;
  return msUntil >= 23 * MS_PER_HOUR && msUntil <= 25 * MS_PER_HOUR;
}

export function kickoffMillisFromUnknown(value: unknown): number | null {
  if (value == null) return null;
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (typeof value === "object" && value !== null && "toMillis" in value) {
    const ms = (value as { toMillis: () => number }).toMillis();
    return Number.isFinite(ms) ? ms : null;
  }
  return null;
}

export function gamePickableForDayBefore(
  game: BowlDayGame,
  week: BowlDayWeekContext,
  nowMs: number
): boolean {
  if (isVoidedSlateGame(game)) return false;
  if (game.teamsPending === true) return false;
  const kickoffMs = kickoffMillisFromUnknown(game.kickoff);
  if (kickoffMs == null || kickoffMs <= nowMs) return false;
  if (gameIsLocked(week, game.id, game.kickoff, nowMs)) return false;
  return true;
}

export type GamesByDay = Map<string, BowlDayGame[]>;

export function groupGamesByEasternDay(
  games: readonly BowlDayGame[],
  week: BowlDayWeekContext,
  nowMs: number
): GamesByDay {
  const byDay: GamesByDay = new Map();
  for (const game of games) {
    if (!gamePickableForDayBefore(game, week, nowMs)) continue;
    const kickoffMs = kickoffMillisFromUnknown(game.kickoff);
    if (kickoffMs == null) continue;
    const dayKey = gameDayKeyEastern(kickoffMs);
    const bucket = byDay.get(dayKey) ?? [];
    bucket.push(game);
    byDay.set(dayKey, bucket);
  }
  return byDay;
}

export function firstKickoffMillis(games: readonly BowlDayGame[]): number | null {
  let first: number | null = null;
  for (const game of games) {
    const ms = kickoffMillisFromUnknown(game.kickoff);
    if (ms == null) continue;
    if (first == null || ms < first) first = ms;
  }
  return first;
}

export type BowlDayLeagueSlice = {
  groupId: string;
  weekId: string;
  leagueName: string;
  dayKey: string;
  gameIds: string[];
  memberIds: readonly string[];
  picksByUserId: ReadonlyMap<string, Record<string, string>>;
};

/** Member still needs a reminder when they have zero picks on that day's slate in this league. */
export function memberNeedsDayBeforeReminder(
  userId: string,
  gameIds: readonly string[],
  picksByUserId: ReadonlyMap<string, Record<string, string>>
): boolean {
  const picks = picksByUserId.get(userId) ?? {};
  for (const gameId of gameIds) {
    if (pickedTeamId(picks, gameId)) return false;
  }
  return gameIds.length > 0;
}

export type BowlDayBeforePlan = {
  userId: string;
  dayKey: string;
  title: string;
  body: string;
  leagues: Array<{ groupId: string; weekId: string; leagueName: string }>;
};

export function easternDayLabel(dayKey: string): string {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(dayKey.trim());
  if (!match) return dayKey;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const noonUtc = Date.UTC(year, month - 1, day, 17, 0, 0);
  return new Intl.DateTimeFormat("en-US", {
    timeZone: "America/New_York",
    weekday: "long",
    month: "short",
    day: "numeric",
  }).format(new Date(noonUtc));
}

export function buildBowlDayBeforePlans(input: {
  dayKey: string;
  /** Users mapped to league slices they still owe picks in. */
  byUser: ReadonlyMap<string, Array<{ groupId: string; weekId: string; leagueName: string }>>;
}): BowlDayBeforePlan[] {
  const plans: BowlDayBeforePlan[] = [];
  for (const [userId, leagues] of input.byUser) {
    if (!userId || leagues.length === 0) continue;
    const names = leagues.map((l) => l.leagueName);
    const body = clipPushText(bowlDayBeforePushBody(names, input.dayKey), MAX_PUSH_BODY_LENGTH);
    plans.push({
      userId,
      dayKey: input.dayKey,
      title: clipPushText(BOWL_DAY_BEFORE_TITLE, MAX_PUSH_TITLE_LENGTH),
      body,
      leagues,
    });
  }
  plans.sort((a, b) => (a.userId < b.userId ? -1 : a.userId > b.userId ? 1 : 0));
  return plans;
}

export function bowlDayBeforePushBody(leagueNames: string[], dayKey: string): string {
  const dayLabel = easternDayLabel(dayKey);
  const leagues = formatLeagueNames(leagueNames);
  if (!leagues) {
    return `You have no picks yet for ${dayLabel}'s games. Submit before kickoff.`;
  }
  return `You have no picks yet for ${dayLabel}'s games in ${leagues}. Submit before kickoff.`;
}

export function dedupeDocIdPlayoffPickable(gameId: string): string {
  return `playoffPickable_${sanitizeDocPart(gameId)}`;
}

export function dedupeDocIdBowlDayBefore(dayKey: string, groupId: string): string {
  return `bowlDayBefore_${sanitizeDocPart(dayKey)}_${sanitizeDocPart(groupId)}`;
}

function sanitizeDocPart(value: string): string {
  return value.trim().replace(/\//g, "_");
}