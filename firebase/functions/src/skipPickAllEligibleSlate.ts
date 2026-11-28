import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions";
import { fetchScoreboard } from "./espn";
import { espnScoreboardWeek, parsePickemsWeekId } from "./cfbWeekCalendar";
import { assertWeekOperator, type LeagueAuthGroup } from "./coordinators";
import {
  isBowlFullSlateWeek,
  isBowlWeekId,
} from "./bowlWeek";
import { materializePickAllEligibleGames } from "./pickAllEligible";
import { offersPickAllEligibleSlate } from "./regularSeasonSpecialWeek";
import { kickoffMillis, lockSnapshotFromGames, pickemsOpenSkipReason } from "./pickLock";
import { notifyPickemsOpen } from "./pickemsOpenNotify";
import { userFacingWeekLabel } from "./bowlWeek";

function memberIdsFromGroup(data: Record<string, unknown> | undefined): string[] {
  const raw = data?.memberIds;
  if (!Array.isArray(raw)) return [];
  return raw.filter((id): id is string => typeof id === "string" && id.length > 0);
}

async function espnEventsForWeek(
  weekId: string,
  week: Record<string, unknown>
): Promise<import("./espn").EspnEvent[]> {
  if (isBowlWeekId(weekId)) {
    throw new HttpsError("failed-precondition", "This flow is for regular-season special weeks only.");
  }
  const parsed = parsePickemsWeekId(weekId);
  if (parsed?.weekNumber == null) {
    throw new HttpsError("failed-precondition", "Couldn't resolve this week's calendar.");
  }
  const seasonType = (week.seasonType as number) ?? 2;
  return fetchScoreboard({ week: espnScoreboardWeek(parsed.weekNumber), seasonType });
}

function optionalString(value: unknown, field: string): string | null {
  if (value == null) return null;
  if (typeof value !== "string" || value.trim().length === 0) {
    throw new HttpsError("invalid-argument", `\`${field}\` must be a non-empty string.`);
  }
  return value.trim();
}

/**
 * Commissioner skip-Selections on W14/W15: materialize all eligible ESPN games and open Pickems.
 * Uses the Admin SDK so week flags (`pickAllEligibleSlate`, `slateSource`) are allowed.
 */
export const skipSelectionsPickAllEligible = onCall(async (request) => {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  const data = (request.data ?? {}) as { groupId?: unknown; weekId?: unknown };
  const groupId = optionalString(data.groupId, "groupId");
  const weekId = optionalString(data.weekId, "weekId");
  if (!groupId || !weekId) {
    throw new HttpsError("invalid-argument", "`groupId` and `weekId` are required.");
  }

  const db = getFirestore();
  const groupRef = db.collection("groups").doc(groupId);
  const weekRef = groupRef.collection("weeks").doc(weekId);
  const [groupSnap, weekSnap] = await Promise.all([groupRef.get(), weekRef.get()]);
  if (!groupSnap.exists) {
    throw new HttpsError("not-found", "League not found.");
  }
  if (!weekSnap.exists) {
    throw new HttpsError("not-found", "Week not found.");
  }
  const group = groupSnap.data() as LeagueAuthGroup;
  assertWeekOperator({
    callerUid: auth.uid,
    callerIsAdmin: auth.token.admin === true,
    group,
  });

  const week = weekSnap.data() ?? {};
  if (week.status !== "selection") {
    throw new HttpsError("failed-precondition", "Selections are already closed for this week.");
  }
  if (!offersPickAllEligibleSlate(weekId, week)) {
    throw new HttpsError("failed-precondition", "This week doesn't support pick-all eligible slate.");
  }

  const nowMs = Date.now();
  const events = await espnEventsForWeek(weekId, week);
  const written = await materializePickAllEligibleGames(groupId, weekId, events, nowMs);

  const gamesSnap = await weekRef.collection("games").get();
  const games = gamesSnap.docs.map((doc) => ({ id: doc.id, kickoff: doc.data().kickoff }));
  const futureGames = games.filter((game) => {
    const ms = kickoffMillis(game.kickoff);
    return ms != null && ms > nowMs;
  });
  const skip = pickemsOpenSkipReason(futureGames, nowMs);
  if (skip === "no_kickoffs") {
    throw new HttpsError(
      "failed-precondition",
      written > 0
        ? "Every eligible game has already kicked off."
        : "No eligible games are on the board yet."
    );
  }
  if (skip === "first_kickoff_passed") {
    throw new HttpsError("failed-precondition", "No upcoming games left to open Pickems.");
  }

  const groupRules = groupSnap.data()?.rules as { pickDeadline?: unknown } | undefined;
  const snapshot = lockSnapshotFromGames(
    futureGames,
    groupRules?.pickDeadline,
    isBowlFullSlateWeek(week, weekId) ? { bowlFullSlate: true } : undefined
  );
  const nominationCount = gamesSnap.size;
  await weekRef.update({
    status: "picking",
    pickAllEligibleSlate: true,
    slateSource: "eligibleScoreboard",
    nominationCount,
    selectionDeadlinePassedNotified: true,
    ...snapshot,
  });

  const weekLabel = userFacingWeekLabel(weekId, week.weekNumber);
  try {
    await notifyPickemsOpen(memberIdsFromGroup(groupSnap.data()), weekLabel, { groupId, weekId });
  } catch (err) {
    logger.error("pickems-open push failed after skip-all open", {
      groupId,
      weekId,
      error: String(err),
    });
  }

  return {
    gameCount: futureGames.length,
    materialized: written,
    openedAt: Timestamp.fromMillis(nowMs).toDate().toISOString(),
  };
});