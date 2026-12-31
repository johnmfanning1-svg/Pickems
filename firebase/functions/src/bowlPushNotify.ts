import { FieldValue, type DocumentReference, type Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import {
  buildPlayoffMatchupPlans,
  gamePickableForPlayoffPush,
  leagueTargetsWithoutPick,
  matchupLabelFromGame,
  playoffMatchupPushBody,
  PLAYOFF_MATCHUP_PICKABLE_TITLE,
  type PlayoffLeagueTarget,
} from "./playoffMatchupPickable";
import {
  buildBowlDayBeforePlans,
  dedupeDocIdBowlDayBefore,
  dedupeDocIdPlayoffPickable,
  firstKickoffMillis,
  groupGamesByEasternDay,
  in24hWindowBeforeFirstKickoff,
  memberNeedsDayBeforeReminder,
  type BowlDayGame,
  type BowlDayWeekContext,
} from "./bowlDayBeforeReminder";
import { leagueDisplayName } from "./pushAlert";
import { sendToUser, shouldSendDeadlinePush } from "./notifications";
import { isBowlFullSlateWeek } from "./bowlWeek";
import type { MemberPushPrefFields } from "./deadlinePushPrefs";
import { claimPushDedupe, completePushAfterClaim, releasePushDedupe } from "./pushDedupe";
import { clipPushText, uniqueLeagueNames } from "./pushLeagueList";
import { MAX_PUSH_BODY_LENGTH, MAX_PUSH_TITLE_LENGTH } from "./pushCopy";

export type ActiveBowlWeek = {
  groupId: string;
  weekId: string;
  weekRef: DocumentReference;
  week: Record<string, unknown>;
  leagueName: string;
  memberIds: string[];
  games: BowlDayGame[];
  picksByUserId: Map<string, Record<string, string>>;
  /** When false, picks were not loaded yet (lazy load before notifying). */
  picksLoaded?: boolean;
};

export type PlayoffNotifyPreload = {
  pickingWeeks: ActiveBowlWeek[];
  markerWeeks: ActiveBowlWeek[];
};

export function refreshActiveBowlWeekGames(
  week: ActiveBowlWeek,
  games: ReadonlyArray<{ id: string }>
): void {
  const byId = new Map(games.map((g) => [g.id, g as Record<string, unknown>]));
  week.games = week.games.map((game) => {
    const next = byId.get(game.id);
    return next ? ({ ...game, ...next } as BowlDayGame) : game;
  });
}

export function activeBowlWeekFromSlate(input: {
  groupId: string;
  weekId: string;
  weekRef: DocumentReference;
  week: Record<string, unknown>;
  leagueName: string;
  memberIds: string[];
  gamesDocs: Array<{ id: string; data: () => Record<string, unknown> }>;
}): ActiveBowlWeek | null {
  if (!isBowlFullSlateWeek(input.week, input.weekId)) return null;
  if (input.gamesDocs.length === 0) return null;
  const games: BowlDayGame[] = input.gamesDocs.map((doc) => ({
    id: doc.id,
    ...doc.data(),
  })) as BowlDayGame[];
  return {
    groupId: input.groupId,
    weekId: input.weekId,
    weekRef: input.weekRef,
    week: { ...input.week },
    leagueName: input.leagueName,
    memberIds: input.memberIds,
    games,
    picksByUserId: new Map(),
    picksLoaded: false,
  };
}

export function bowlPushWeeksForStatuses(
  weeks: Iterable<ActiveBowlWeek>,
  statuses: readonly string[]
): ActiveBowlWeek[] {
  const allowed = new Set(statuses);
  return [...weeks].filter((week) => allowed.has(String(week.week.status ?? "")));
}

/** Keep playoff-push preload aligned with Firestore after lock/score in the same run. */
export function patchCachedBowlWeek(
  cache: Map<string, ActiveBowlWeek>,
  groupId: string,
  weekId: string,
  patch: Record<string, unknown>
): void {
  const row = cache.get(`${groupId}\0${weekId}`);
  if (!row) return;
  Object.assign(row.week, patch);
}

export async function ensurePicksLoaded(weeks: readonly ActiveBowlWeek[]): Promise<void> {
  const loads: Promise<void>[] = [];
  for (const week of weeks) {
    if (week.picksLoaded) continue;
    loads.push(
      (async () => {
        week.picksByUserId = await loadPicksByUser(week.weekRef);
        week.picksLoaded = true;
      })()
    );
  }
  await Promise.all(loads);
}

const DEDUPE_COLLECTION = "pushDedupe";

export async function loadPickingBowlWeeksForPush(db: Firestore): Promise<ActiveBowlWeek[]> {
  return loadBowlWeeksForPush(db, ["picking"]);
}

export async function loadBowlWeeksForPush(
  db: Firestore,
  statuses: readonly string[]
): Promise<ActiveBowlWeek[]> {
  const groups = await db.collection("groups").get();
  const out: ActiveBowlWeek[] = [];
  for (const groupDoc of groups.docs) {
    const memberIds = (groupDoc.data().memberIds as string[]) ?? [];
    const leagueName = leagueDisplayName(groupDoc.data().name);
    const weeks = await groupDoc.ref.collection("weeks").where("status", "in", [...statuses]).get();
    for (const weekDoc of weeks.docs) {
      const week = weekDoc.data();
      const weekId = weekDoc.id;
      if (!isBowlFullSlateWeek(week, weekId)) continue;
      const gamesSnap = await weekDoc.ref.collection("games").get();
      if (gamesSnap.empty) continue;
      const games: BowlDayGame[] = gamesSnap.docs.map((doc) => ({
        id: doc.id,
        ...doc.data(),
      })) as BowlDayGame[];
      const picksByUserId = await loadPicksByUser(weekDoc.ref);
      out.push({
        groupId: groupDoc.id,
        weekId,
        weekRef: weekDoc.ref,
        week,
        leagueName,
        memberIds,
        games,
        picksByUserId,
      });
    }
  }
  return out;
}

export function collectPendingPlayoffGameIds(weeks: readonly ActiveBowlWeek[]): string[] {
  const ids = new Set<string>();
  for (const week of weeks) {
    for (const game of week.games) {
      if (game.playoffPickableNotifyPending === true) ids.add(game.id);
    }
  }
  return [...ids];
}

export function hasPickablePlayoffCopy(
  gameId: string,
  weeks: readonly ActiveBowlWeek[],
  nowMs: number
): boolean {
  for (const week of weeks) {
    const game = week.games.find((g) => g.id === gameId);
    if (game && gamePickableForPlayoffPush(game, week.week, nowMs)) return true;
  }
  return false;
}

export function shouldClearPlayoffPickablePending(
  allRecipientsSettled: boolean,
  stillPickable: boolean
): boolean {
  return allRecipientsSettled || !stillPickable;
}

export async function processPlayoffPickablePendingNotifications(
  db: Firestore,
  nowMs: number,
  extraGameIds: readonly string[] = [],
  preload?: PlayoffNotifyPreload
): Promise<void> {
  const markerWeeks =
    preload?.markerWeeks ?? (await loadBowlWeeksForPush(db, ["picking", "locked"]));
  const gameIds = new Set([...collectPendingPlayoffGameIds(markerWeeks), ...extraGameIds]);
  if (gameIds.size === 0) return;

  const pickingWeeks =
    preload?.pickingWeeks ?? (await loadPickingBowlWeeksForPush(db));
  if (preload?.pickingWeeks) {
    await ensurePicksLoaded(pickingWeeks);
  }

  for (const gameId of gameIds) {
    const allClear = await notifyOnePlayoffGamePickable(db, gameId, pickingWeeks, nowMs);
    const stillPickable = hasPickablePlayoffCopy(gameId, pickingWeeks, nowMs);
    if (shouldClearPlayoffPickablePending(allClear, stillPickable)) {
      await clearPlayoffPickablePending(db, markerWeeks, gameId);
    }
  }
}

async function clearPlayoffPickablePending(
  db: Firestore,
  weeks: readonly ActiveBowlWeek[],
  gameId: string
): Promise<void> {
  const writes: Promise<unknown>[] = [];
  for (const week of weeks) {
    const game = week.games.find((g) => g.id === gameId);
    if (game?.playoffPickableNotifyPending !== true) continue;
    writes.push(
      week.weekRef.collection("games").doc(gameId).update({
        playoffPickableNotifyPending: FieldValue.delete(),
        playoffPickableNotifyPendingAt: FieldValue.delete(),
      })
    );
  }
  await Promise.all(writes);
}

export async function notifyPlayoffMatchupsBecamePickable(
  db: Firestore,
  gameIds: readonly string[],
  weeks: readonly ActiveBowlWeek[],
  nowMs: number = Date.now()
): Promise<void> {
  await processPlayoffPickablePendingNotifications(db, nowMs, gameIds);
}

async function notifyOnePlayoffGamePickable(
  db: Firestore,
  gameId: string,
  weeks: readonly ActiveBowlWeek[],
  nowMs: number
): Promise<boolean> {
  const leagues: Array<
    PlayoffLeagueTarget & {
      memberIds: readonly string[];
      picksByUserId: ReadonlyMap<string, Record<string, string>>;
    }
  > = [];
  let sampleGame: Record<string, unknown> | null = null;

  for (const week of weeks) {
    const game = week.games.find((g) => g.id === gameId);
    if (!game) continue;
    if (!gamePickableForPlayoffPush(game, week.week, nowMs)) continue;
    sampleGame = game as Record<string, unknown>;
    leagues.push({
      groupId: week.groupId,
      weekId: week.weekId,
      leagueName: week.leagueName,
      memberIds: week.memberIds,
      picksByUserId: week.picksByUserId,
    });
  }

  if (!sampleGame || leagues.length === 0) return true;

  const memberSet = new Set<string>();
  for (const league of leagues) {
    for (const id of league.memberIds) memberSet.add(id);
  }

  const byUser = new Map<string, PlayoffLeagueTarget[]>();
  for (const userId of memberSet) {
    const targets = leagueTargetsWithoutPick({ gameId, leagues, userId });
    if (targets.length > 0) byUser.set(userId, targets);
  }

  const matchupLabel = matchupLabelFromGame(sampleGame);
  const plans = buildPlayoffMatchupPlans({ gameId, matchupLabel, byUser });

  let allClear = true;
  for (const plan of plans) {
    const delivered = await deliverPlayoffPickablePlan(db, plan, gameId, nowMs);
    if (!delivered) allClear = false;
  }
  return allClear;
}

async function deliverPlayoffPickablePlan(
  db: Firestore,
  plan: ReturnType<typeof buildPlayoffMatchupPlans>[number],
  gameId: string,
  nowMs: number
): Promise<boolean> {
  const userSnap = await db.collection("users").doc(plan.userId).get();
  const userData = userSnap.data();
  const eligible = await filterLeaguesByPushPref(db, plan.userId, plan.leagues, userData, "pickems_open");
  if (eligible.length === 0) return true;

  const names = uniqueLeagueNames(eligible.map((l) => l.leagueName));
  const title = clipPushText(PLAYOFF_MATCHUP_PICKABLE_TITLE, MAX_PUSH_TITLE_LENGTH);
  const body = clipPushText(playoffMatchupPushBody(plan.matchupLabel, names), MAX_PUSH_BODY_LENGTH);

  const dedupeRef = db
    .collection("users")
    .doc(plan.userId)
    .collection(DEDUPE_COLLECTION)
    .doc(dedupeDocIdPlayoffPickable(gameId));

  const claim = await claimPushDedupe(
    db,
    dedupeRef,
    { kind: "playoffPickable", gameId },
    nowMs
  );
  if (claim !== "claimed") return claim === "sent";

  const primary = eligible[0];
  const extra: Record<string, string> = {
    groupId: primary.groupId,
    weekId: primary.weekId,
    gameId,
  };
  const memberSnap = await db
    .collection("groups")
    .doc(primary.groupId)
    .collection("members")
    .doc(plan.userId)
    .get();
  const ok = await sendToUser(
    plan.userId,
    title,
    body,
    "pickems_open",
    extra,
    memberSnap.data() as MemberPushPrefFields | undefined
  );
  const delivered = await completePushAfterClaim(dedupeRef, ok);
  if (!delivered) {
    logger.warn("playoff_pickable push retryable failure", { userId: plan.userId, gameId });
  }
  return delivered;
}

export async function runBowlDayBeforeReminders(db: Firestore, nowMs: number): Promise<void> {
  const weeks = await loadPickingBowlWeeksForPush(db);
  type Slice = {
    groupId: string;
    weekId: string;
    leagueName: string;
    dayKey: string;
    gameIds: string[];
    memberIds: string[];
    picksByUserId: Map<string, Record<string, string>>;
  };
  const slices: Slice[] = [];

  for (const week of weeks) {
    const weekCtx: BowlDayWeekContext = {
      pickLockMode: week.week.pickLockMode,
      remainingLockAt: week.week.remainingLockAt,
      pickDeadline: week.week.pickDeadline,
      gameKickoffs: week.week.gameKickoffs as Record<string, unknown> | undefined,
    };
    const byDay = groupGamesByEasternDay(week.games, weekCtx, nowMs);
    for (const [dayKey, dayGames] of byDay) {
      const first = firstKickoffMillis(dayGames);
      if (first == null || !in24hWindowBeforeFirstKickoff(first, nowMs)) continue;
      slices.push({
        groupId: week.groupId,
        weekId: week.weekId,
        leagueName: week.leagueName,
        dayKey,
        gameIds: dayGames.map((g) => g.id).sort(),
        memberIds: week.memberIds,
        picksByUserId: week.picksByUserId,
      });
    }
  }

  const claimedByUserDay = new Map<
    string,
  { dayKey: string; leagues: Array<{ groupId: string; weekId: string; leagueName: string }>; dedupeRefs: DocumentReference[] }
  >();

  for (const slice of slices) {
    for (const userId of slice.memberIds) {
      if (!memberNeedsDayBeforeReminder(userId, slice.gameIds, slice.picksByUserId)) continue;

      const userSnap = await db.collection("users").doc(userId).get();
      const userData = userSnap.data();
      const memberSnap = await db
        .collection("groups")
        .doc(slice.groupId)
        .collection("members")
        .doc(userId)
        .get();
      if (!shouldSendDeadlinePush(userData, "deadline_reminder", memberSnap.data())) continue;

      const dedupeRef = db
        .collection("users")
        .doc(userId)
        .collection(DEDUPE_COLLECTION)
        .doc(dedupeDocIdBowlDayBefore(slice.dayKey, slice.groupId));

      const claim = await claimPushDedupe(
        db,
        dedupeRef,
        { kind: "bowlDayBefore", dayKey: slice.dayKey, groupId: slice.groupId },
        nowMs
      );
      if (claim !== "claimed") continue;

      const key = `${userId}\0${slice.dayKey}`;
      const bucket = claimedByUserDay.get(key) ?? {
        dayKey: slice.dayKey,
        leagues: [],
        dedupeRefs: [],
      };
      bucket.leagues.push({
        groupId: slice.groupId,
        weekId: slice.weekId,
        leagueName: slice.leagueName,
      });
      bucket.dedupeRefs.push(dedupeRef);
      claimedByUserDay.set(key, bucket);
    }
  }

  for (const [key, batch] of claimedByUserDay) {
    const userId = key.split("\0")[0] ?? "";
    const plans = buildBowlDayBeforePlans({
      dayKey: batch.dayKey,
      byUser: new Map([[userId, batch.leagues]]),
    });
    const plan = plans[0];
    if (!plan) continue;
    const primary = plan.leagues[0];
    const extra: Record<string, string> = {
      groupId: primary.groupId,
      weekId: primary.weekId,
      gameDay: batch.dayKey,
    };
    const memberSnap = await db
      .collection("groups")
      .doc(primary.groupId)
      .collection("members")
      .doc(userId)
      .get();
    const ok = await sendToUser(
      userId,
      plan.title,
      plan.body,
      "deadline_reminder",
      extra,
      memberSnap.data() as MemberPushPrefFields | undefined
    );
    if (!ok) {
      await Promise.all(batch.dedupeRefs.map((ref) => releasePushDedupe(ref)));
      logger.warn("bowl_day_before push retryable failure", { userId, dayKey: batch.dayKey });
      continue;
    }
    await Promise.all(batch.dedupeRefs.map((ref) => completePushAfterClaim(ref, true)));
  }
}

export async function filterLeaguesByPushPref(
  db: Firestore,
  userId: string,
  leagues: PlayoffLeagueTarget[],
  userData: FirebaseFirestore.DocumentData | undefined,
  prefType: string
): Promise<PlayoffLeagueTarget[]> {
  const out: PlayoffLeagueTarget[] = [];
  for (const league of leagues) {
    const memberSnap = await db
      .collection("groups")
      .doc(league.groupId)
      .collection("members")
      .doc(userId)
      .get();
    if (shouldSendDeadlinePush(userData, prefType, memberSnap.data())) {
      out.push(league);
    }
  }
  return out;
}

export async function loadPicksByUser(
  weekRef: FirebaseFirestore.DocumentReference
): Promise<Map<string, Record<string, string>>> {
  const picksSnap = await weekRef.collection("picks").get();
  const picksByUserId = new Map<string, Record<string, string>>();
  for (const doc of picksSnap.docs) {
    const data = doc.data();
    const picks = (data.picks as Record<string, string> | undefined) ?? {};
    picksByUserId.set(doc.id, picks);
    const uid = data.userId;
    if (typeof uid === "string" && uid) picksByUserId.set(uid, picks);
  }
  return picksByUserId;
}

export function playoffNotifyPendingPatch(): Record<string, unknown> {
  return {
    playoffPickableNotifyPending: true,
    playoffPickableNotifyPendingAt: FieldValue.serverTimestamp(),
  };
}