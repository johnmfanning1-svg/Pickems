import { FieldValue, type Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import {
  buildPlayoffMatchupPlans,
  isPlayoffSlateGame,
  isVoidedGame,
  leagueTargetsWithoutPick,
  matchupLabelFromGame,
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
import { sendToUser } from "./notifications";
import { isBowlFullSlateWeek } from "./bowlWeek";
import { pickedTeamId } from "./scoring";

export type ActiveBowlWeek = {
  groupId: string;
  weekId: string;
  week: Record<string, unknown>;
  leagueName: string;
  memberIds: string[];
  games: BowlDayGame[];
  picksByUserId: Map<string, Record<string, string>>;
};

export async function loadActiveBowlWeeksForPush(db: Firestore): Promise<ActiveBowlWeek[]> {
  const groups = await db.collection("groups").get();
  const out: ActiveBowlWeek[] = [];
  for (const groupDoc of groups.docs) {
    const memberIds = (groupDoc.data().memberIds as string[]) ?? [];
    const leagueName = leagueDisplayName(groupDoc.data().name);
    const weeks = await groupDoc.ref
      .collection("weeks")
      .where("status", "in", ["picking", "locked"])
      .get();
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

const DEDUPE_COLLECTION = "pushDedupe";

export async function notifyPlayoffMatchupsBecamePickable(
  db: Firestore,
  gameIds: readonly string[],
  weeks: readonly ActiveBowlWeek[]
): Promise<void> {
  const uniqueIds = [...new Set(gameIds.filter((id) => typeof id === "string" && id.length > 0))];
  if (uniqueIds.length === 0 || weeks.length === 0) return;

  for (const gameId of uniqueIds) {
    await notifyOnePlayoffGamePickable(db, gameId, weeks);
  }
}

async function notifyOnePlayoffGamePickable(
  db: Firestore,
  gameId: string,
  weeks: readonly ActiveBowlWeek[]
): Promise<void> {
  const leagues: Array<
    PlayoffLeagueTarget & {
      memberIds: readonly string[];
      picksByUserId: ReadonlyMap<string, Record<string, string>>;
    }
  > = [];
  let sampleGame: Record<string, unknown> | null = null;

  for (const week of weeks) {
    const weekStatus = week.week.status;
    if (weekStatus !== "picking" && weekStatus !== "locked") continue;
    const game = week.games.find((g) => g.id === gameId);
    if (!game) continue;
    if (!isPlayoffSlateGame(game)) continue;
    if (isVoidedGame(game) || game.teamsPending === true) continue;
    sampleGame = game as Record<string, unknown>;
    leagues.push({
      groupId: week.groupId,
      weekId: week.weekId,
      leagueName: week.leagueName,
      memberIds: week.memberIds,
      picksByUserId: week.picksByUserId,
    });
  }

  if (!sampleGame || leagues.length === 0) return;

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

  for (const plan of plans) {
    const dedupeRef = db
      .collection("users")
      .doc(plan.userId)
      .collection(DEDUPE_COLLECTION)
      .doc(dedupeDocIdPlayoffPickable(gameId));

    const claimed = await db.runTransaction(async (tx) => {
      const snap = await tx.get(dedupeRef);
      if (snap.exists) return false;
      tx.set(dedupeRef, {
        kind: "playoffPickable",
        gameId,
        sentAt: FieldValue.serverTimestamp(),
      });
      return true;
    });

    if (!claimed) continue;

    const primary = plan.leagues[0];
    const extra: Record<string, string> = {
      groupId: primary.groupId,
      weekId: primary.weekId,
      gameId,
    };
    try {
      await sendToUser(plan.userId, plan.title, plan.body, "pickems_open", extra);
    } catch (err) {
      logger.error("playoff_pickable push failed", {
        userId: plan.userId,
        gameId,
        error: String(err),
      });
    }
  }
}

export async function runBowlDayBeforeReminders(db: Firestore, nowMs: number): Promise<void> {
  const groups = await db.collection("groups").get();
  const slicesByDay = new Map<
    string,
    Array<{
      groupId: string;
      weekId: string;
      leagueName: string;
      gameIds: string[];
      memberIds: string[];
      picksByUserId: Map<string, Record<string, string>>;
    }>
  >();

  for (const groupDoc of groups.docs) {
    const groupId = groupDoc.id;
    const memberIds = (groupDoc.data().memberIds as string[]) ?? [];
    const leagueName = leagueDisplayName(groupDoc.data().name);
    const weeks = await groupDoc.ref
      .collection("weeks")
      .where("status", "==", "picking")
      .get();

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

      const weekCtx: BowlDayWeekContext = {
        pickLockMode: week.pickLockMode,
        remainingLockAt: week.remainingLockAt,
        pickDeadline: week.pickDeadline,
        gameKickoffs: week.gameKickoffs as Record<string, unknown> | undefined,
      };

      const byDay = groupGamesByEasternDay(games, weekCtx, nowMs);
      const picksByUserId = await loadPicksByUser(weekDoc.ref);

      for (const [dayKey, dayGames] of byDay) {
        const first = firstKickoffMillis(dayGames);
        if (first == null) continue;
        if (!in24hWindowBeforeFirstKickoff(first, nowMs)) continue;

        const gameIds = dayGames.map((g) => g.id).sort();
        const bucket = slicesByDay.get(dayKey) ?? [];
        bucket.push({
          groupId,
          weekId,
          leagueName,
          gameIds,
          memberIds,
          picksByUserId,
        });
        slicesByDay.set(dayKey, bucket);
      }
    }
  }

  for (const [dayKey, slices] of slicesByDay) {
    await notifyBowlDayBeforeForDay(db, dayKey, slices, nowMs);
  }
}

async function notifyBowlDayBeforeForDay(
  db: Firestore,
  dayKey: string,
  slices: Array<{
    groupId: string;
    weekId: string;
    leagueName: string;
    gameIds: string[];
    memberIds: string[];
    picksByUserId: Map<string, Record<string, string>>;
  }>,
  _nowMs: number
): Promise<void> {
  const memberSet = new Set<string>();
  for (const slice of slices) {
    for (const id of slice.memberIds) memberSet.add(id);
  }

  const byUser = new Map<
    string,
    Array<{ groupId: string; weekId: string; leagueName: string }>
  >();

  for (const userId of memberSet) {
    const leagues: Array<{ groupId: string; weekId: string; leagueName: string }> = [];
    for (const slice of slices) {
      if (!slice.memberIds.includes(userId)) continue;
      if (!memberNeedsDayBeforeReminder(userId, slice.gameIds, slice.picksByUserId)) {
        continue;
      }
      leagues.push({
        groupId: slice.groupId,
        weekId: slice.weekId,
        leagueName: slice.leagueName,
      });
    }
    if (leagues.length > 0) byUser.set(userId, leagues);
  }

  const plans = buildBowlDayBeforePlans({ dayKey, byUser });

  for (const plan of plans) {
    const dedupeRef = db
      .collection("users")
      .doc(plan.userId)
      .collection(DEDUPE_COLLECTION)
      .doc(dedupeDocIdBowlDayBefore(dayKey));

    const claimed = await db.runTransaction(async (tx) => {
      const snap = await tx.get(dedupeRef);
      if (snap.exists) return false;
      tx.set(dedupeRef, {
        kind: "bowlDayBefore",
        dayKey,
        sentAt: FieldValue.serverTimestamp(),
      });
      return true;
    });

    if (!claimed) continue;

    const primary = plan.leagues[0];
    const extra: Record<string, string> = {
      groupId: primary.groupId,
      weekId: primary.weekId,
      gameDay: dayKey,
    };
    try {
      await sendToUser(plan.userId, plan.title, plan.body, "deadline_reminder", extra);
    } catch (err) {
      logger.error("bowl_day_before push failed", {
        userId: plan.userId,
        dayKey,
        error: String(err),
      });
    }
  }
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

/** Exported for tests — whether user already picked any game on the day in a league. */
export function userPickedAnyGameOnDay(
  userId: string,
  gameIds: readonly string[],
  picksByUserId: ReadonlyMap<string, Record<string, string>>
): boolean {
  const picks = picksByUserId.get(userId) ?? {};
  for (const gameId of gameIds) {
    if (pickedTeamId(picks, gameId)) return true;
  }
  return false;
}