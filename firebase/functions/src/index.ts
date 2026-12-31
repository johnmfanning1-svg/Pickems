import { initializeApp } from "firebase-admin/app";
import {
  FieldValue,
  Timestamp,
  getFirestore,
  type DocumentReference,
  type QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { onDocumentUpdated, onDocumentCreated } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions";
import {
  allSlateGamesFinal,
  fetchScoreboard,
  parseSlateEventScores,
  liveSpreadFromEvent,
  nextLockAndScoreStatus,
  slateGameNeedsWrite,
  type EspnEvent,
} from "./espn";
import { espnScoreboardWeek, parsePickemsWeekId } from "./cfbWeekCalendar";
import {
  AUTO_CLOSE_SEASONS_SCHEDULE,
  groupShouldSkipAutoClose,
  isAutoCloseSeasonsRunMonth,
  seasonYearToArchive,
} from "./autoCloseSeasonsLogic";
import {
  BOWL_SEASON_TYPE,
  ESPN_BOWL2_POSTSEASON_WEEK,
  isBowlFullSlateWeek,
  isBowlWeekId,
  playoffEventIdsFromCatalog,
  userFacingWeekLabel,
  type BowlSeasonRules,
} from "./bowlWeek";
import {
  bowlGameAllowsEspnScoreUpdate,
  catalogGameLockMirrorChanged,
  syncBowlCatalogSlate,
  type BowlCatalogSyncOptions,
  type BowlSlateGameDoc,
} from "./bowlCatalogSync";
import {
  buildScoreboardFetchTargets,
  bowlWeekCatalogEvents,
  collectSlateEspnEventIds,
  fillMissingEspnEventsFromSummaries,
  postseasonEspnWeeksForWeekDocs,
} from "./scoreboardLoad";
import { revertBowlStandingsToggleIfLocked } from "./bowlRulesGuard";
import {
  bowlLeaderboardTotalsForRefresh,
  bowlLeaderboardTotalsInTransaction,
  memberScoresOnSlate,
} from "./bowlLeaderboardTotals";
import {
  COUNTS_TOWARD_SEASON_AT_SCORE,
  countsTowardSeasonStandingsAtScoreForNewlyScoredWeek,
} from "./bowlStandingsStamp";
import {
  DEFAULT_SELECTION_STAMP,
  futureDefaultSelectionDeadline,
  shouldStampDefaultSelection,
  type DefaultSelectionLock,
} from "./defaultSelectionLock";
import { shouldSendSelectionDeadlineNudge } from "./selectionDeadlineNudge";
import { kickoffsMillisByEspnEventId } from "./selectionCatalog";
import {
  cappedSlateSize,
  scaledSelectionsPerMember,
  eligibleGameCountFromEspnEvents,
  isShortSlateCapActive,
} from "./shortSlate";
import {
  defaultsToPickAllEligibleSlate,
  offersPickAllEligibleSlate,
} from "./regularSeasonSpecialWeek";
import { materializePickAllEligibleGames } from "./pickAllEligible";
import { sendToUser, sendToUsers } from "./notifications";
import { notifyPickemsOpen } from "./pickemsOpenNotify";
import { pushLiveActivityUpdates } from "./liveActivityPush";
import { shouldSendDeadlinePush } from "./deadlinePushPrefs";
import {
  classifyGameFinal,
  gameFinalPickSubtitle,
  gameFinalPushCopy,
  periodInputFromGame,
  readLastSpicyGameFinal,
  resolveSpicyAlerts,
  spicyGameFinalKey,
} from "./pushCopy";
import { noPickGameFromSlate, notifiedNoPickGameIds, planNoPickPush, type NoPickGame } from "./noPickPush";
import {
  buildGameFinalPush,
  buildLeadPush,
  buildNoPickPush,
  leagueDisplayName,
  matchupFromGame,
} from "./pushAlert";
import {
  SlateGameDoc,
  MemberDoc,
  PickDoc,
  coveredTeamId,
  rankEntries,
  computeWeekAwards,
  membersOnRoster,
  toMillis,
  resolvePickMode,
  resolveWeekPickMode,
  isVoidedSlateGame,
  type PickMode,
} from "./scoring";
import { materializeNominations } from "./materialize";
import { espnShouldAutoVoidCompetition, voidedFromStatus } from "./slateVoid";
import {
  isRollingLock,
  lockSnapshotFromGames,
  effectiveWeekLockMillis,
  lastKickoffMillis,
  revealLockedGames,
  selectionWeekReadyToOpen,
  pickemsOpenSkipReason,
  firstKickoffMillis,
  gameIsLocked,
  kickoffMillis,
  type PickemsOpenSkipReason,
} from "./pickLock";
import { shouldRefreshLiveStandings } from "./liveStandings";
import {
  canonicalPhase,
  phaseLockedGameIds,
  gameEffectivelyLocked,
  gradingLine,
  lockedSpreadPatch,
  oddsRefreshPatch,
} from "./spreadLock";
import {
  shouldClaimLeadAlert,
  shouldNotifyGameFinal,
  tookTheLeadRecipients,
  userIdsWithPicks,
} from "./leadAlert";
import {
  activeBowlWeekFromSlate,
  bowlPushWeeksForStatuses,
  patchCachedBowlWeek,
  processPlayoffPickablePendingNotifications,
  refreshActiveBowlWeekGames,
  runBowlDayBeforeReminders,
  type ActiveBowlWeek,
} from "./bowlPushNotify";

initializeApp();
const db = getFirestore();

// Public /support form — inbox address lives in env / adminConfig, not HTML.
export { submitSupport } from "./support";

// Callable admin surface for the web portal — claim-gated, audit-logged.
export {
  setAdminRole,
  adminSetWeekStatus,
  adminRematerializeNominations,
  adminUpsertPick,
  adminRemoveMember,
  adminTransferCommissioner,
  adminAuditWeekIds,
  adminRescoreWeek,
  adminMigrateWeek0Split,
  adminVoidSlateGame,
  adminUnvoidSlateGame,
} from "./admin";

// Group chat — push fan-out plus the report counter clients cannot write.
export { onMessageCreated, onReportCreated } from "./chat";

// Selection vetoes — members write a vote; this removes the Selection and notifies.
export {
  onSelectionVetoVoteCreated,
  onGroupVetoSettingsUpdated,
  onSelectionNominationUpdated,
} from "./selectionVetoTrigger";

// Shock tweet drafts. Admin SDK writes; does not post to X.
export { detectShockTweets, runDetectShockTweets } from "./shockTweets";

// Commissioner switch to rolling pick lock, optionally for the week in progress.
export { setRollingLock } from "./rollingLock";
export { setLeaguePickMode } from "./leaguePickMode";
export { writeMemberBowlPick } from "./bowlMemberPick";
export { skipSelectionsPickAllEligible } from "./skipPickAllEligibleSlate";
export { deleteGroup, deleteGroupForAccountDeletion } from "./deleteGroup";

// OC / DC appointment pushes, and cleanup when a seat holder leaves the roster.
export { onCoordinatorRolesChanged } from "./coordinators";

/** When a week flips to picking, materialize nominations into games if needed. */
export const onWeekStatusChange = onDocumentUpdated(
  "groups/{groupId}/weeks/{weekId}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after) return;
    if (before.status === after.status) return;

    const groupId = event.params.groupId;
    const weekId = event.params.weekId;

    if (after.status === "picking" && before.status === "selection") {
      await materializeNominations(groupId, weekId);
    }

    if (after.status === "scored" && before.status !== "scored") {
      const group = await db.collection("groups").doc(groupId).get();
      const memberIds = (group.data()?.memberIds as string[]) ?? [];
      await sendToUsers(
        memberIds,
        "Week locked in",
        `${userFacingWeekLabel(weekId, after.weekNumber)} is scored — check the leaderboard.`,
        "week_scored",
        { groupId, weekId }
      );
    }
  }
);

async function stampDefaultSelectionDeadlineIfEmpty(
  weekRef: DocumentReference,
  deadline: Date
): Promise<boolean> {
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(weekRef);
    if (!snap.exists) return false;
    const existing = snap.data()?.selectionDeadline;
    if (existing) return false;
    tx.update(weekRef, {
      selectionDeadline: Timestamp.fromDate(deadline),
      selectionDeadlineSetAt: FieldValue.serverTimestamp(),
      selectionDeadlineSetBy: DEFAULT_SELECTION_STAMP,
    });
    return true;
  });
}

/**
 * When a week doc is created in selection (member mode), nudge the commissioner
 * to set a nomination deadline.
 */
export const onWeekCreated = onDocumentCreated(
  "groups/{groupId}/weeks/{weekId}",
  async (event) => {
    const data = event.data?.data();
    if (!data) return;
    if (data.status !== "selection") return;
    if (data.selectionMode !== "member") return;
    if (data.selectionDeadline) return;
    if (data.selectionDeadlineNudgeSent) return;

    const groupId = event.params.groupId;
    const weekId = event.params.weekId;
    const weekRef = event.data?.ref ?? db.collection("groups").doc(groupId).collection("weeks").doc(weekId);
    const group = await db.collection("groups").doc(groupId).get();
    const groupData = group.data();
    const rules = groupData?.rules as { defaultSelectionLock?: DefaultSelectionLock } | undefined;
    const lock = rules?.defaultSelectionLock;
    const seasonYear = (data.seasonYear as number | undefined) ?? new Date().getFullYear();
    const weekNumber = data.weekNumber as number | undefined;
    const nowMs = Date.now();

    if (
      shouldStampDefaultSelection({
        lock,
        selectionMode: data.selectionMode as string,
        weekNumber,
        slateSource: data.slateSource as string | null | undefined,
        status: data.status as string,
        existingDeadline: data.selectionDeadline,
      })
    ) {
      const deadline = futureDefaultSelectionDeadline(lock, seasonYear, weekNumber ?? 0, nowMs, weekId);
      if (deadline) {
        const stamped = await stampDefaultSelectionDeadlineIfEmpty(weekRef, deadline);
        if (stamped) return;
      }
    }

    const latestWeek = await weekRef.get();
    const latest = latestWeek.data();
    if (!shouldSendSelectionDeadlineNudge({
      selectionDeadline: latest?.selectionDeadline,
      selectionDeadlineNudgeSent: latest?.selectionDeadlineNudgeSent ?? data.selectionDeadlineNudgeSent,
    })) {
      return;
    }

    const commissionerId = groupData?.commissionerId as string | undefined;
    if (!commissionerId) return;

    await sendToUser(
      commissionerId,
      "Set Selection deadline",
      `${userFacingWeekLabel(weekId, data.weekNumber)} needs a Selection deadline so members finish before kickoff.`,
      "set_selection_deadline",
      { groupId, weekId }
    );
    await event.data?.ref.update({ selectionDeadlineNudgeSent: true });
  }
);

/**
 * Nudge commissioners who haven't set a selection deadline, remind members
 * before it hits, and open Pickems when the deadline passes.
 */
export const selectionDeadlineJobs = onSchedule(
  { schedule: "every 15 minutes", memory: "512MiB" },
  async () => {
  const nowMs = Date.now();
  const MS_PER_MIN = 60 * 1000;
  const MS_PER_HOUR = 60 * MS_PER_MIN;
  const groups = await db.collection("groups").get();
  const espnBoardCache = new Map<string, EspnEvent[]>();

  const espnEventsForWeek = async (
    weekId: string,
    week: FirebaseFirestore.DocumentData
  ): Promise<EspnEvent[] | null> => {
    if (isBowlWeekId(weekId)) return null;
    const parsed = parsePickemsWeekId(weekId);
    if (parsed?.weekNumber == null) return null;
    const seasonYear = (week.seasonYear as number) ?? parsed.seasonYear;
    const seasonType = (week.seasonType as number) ?? 2;
    const espnWeek = espnScoreboardWeek(parsed.weekNumber);
    const key = `${seasonYear}-${seasonType}-${espnWeek}`;
    if (espnBoardCache.has(key)) return espnBoardCache.get(key) ?? null;
    try {
      const events = await fetchScoreboard({ week: espnWeek, seasonType });
      espnBoardCache.set(key, events);
      return events;
    } catch (error) {
      logger.warn("selectionDeadlineJobs ESPN fetch failed", { key, error });
      return null;
    }
  };

  for (const groupDoc of groups.docs) {
    try {
      const groupData = groupDoc.data();
      const commissionerId = groupData.commissionerId as string | undefined;
      const memberIds = (groupData.memberIds as string[]) ?? [];
      const rules = groupData.rules as { defaultSelectionLock?: DefaultSelectionLock } | undefined;
      const defaultLock = rules?.defaultSelectionLock;
      if (!commissionerId) continue;

      const weeks = await groupDoc.ref
        .collection("weeks")
        .where("status", "==", "selection")
        .get();

      for (const weekDoc of weeks.docs) {
        const week = weekDoc.data();
        if (week.selectionMode !== "member" && week.selectionMode !== "commissioner") continue;

        const groupId = groupDoc.id;
        const weekId = weekDoc.id;
        const weekLabel = userFacingWeekLabel(weekId, week.weekNumber);
        let deadline = week.selectionDeadline as Timestamp | undefined;
        const payload = { groupId, weekId };
        const isMemberWeek = week.selectionMode !== "commissioner";

        if (
          isMemberWeek &&
          !deadline &&
          shouldStampDefaultSelection({
            lock: defaultLock,
            selectionMode: week.selectionMode as string,
            weekNumber: week.weekNumber as number | undefined,
            slateSource: week.slateSource as string | null | undefined,
            status: week.status as string,
            existingDeadline: week.selectionDeadline,
          })
        ) {
          const computed = futureDefaultSelectionDeadline(
            defaultLock,
            (week.seasonYear as number | undefined) ?? new Date().getFullYear(),
            (week.weekNumber as number) ?? 0,
            nowMs,
            weekId
          );
          if (computed) {
            const stamped = await stampDefaultSelectionDeadlineIfEmpty(weekDoc.ref, computed);
            if (stamped) {
              deadline = Timestamp.fromDate(computed);
            }
          }
        }

        const deadlineMs = deadline ? deadline.toMillis() : null;
        const deadlinePassed = deadlineMs != null && deadlineMs <= nowMs;

        if (isMemberWeek && !deadline && !week.selectionDeadlineNudgeSent) {
          await sendToUser(
            commissionerId,
            "Set Selection deadline",
            `${weekLabel} needs a Selection deadline so members finish before kickoff.`,
            "set_selection_deadline",
            payload
          );
          await weekDoc.ref.update({ selectionDeadlineNudgeSent: true });
        }

      if (isMemberWeek && deadline && deadline.toMillis() > nowMs) {
        const msUntil = deadline.toMillis() - nowMs;
        const in24hWindow = msUntil >= 23 * MS_PER_HOUR && msUntil <= 25 * MS_PER_HOUR;
        const in1hWindow = msUntil >= 50 * MS_PER_MIN && msUntil <= 70 * MS_PER_MIN;
        const need24h = in24hWindow && !week.selectionReminder24hSent;
        const need1h = in1hWindow && !week.selectionReminder1hSent;
        if (need24h || need1h) {
          const pending = await membersMissingSelections(
            weekDoc.ref,
            memberIds,
            week.selectionsPerMember as number | undefined
          );
          const hours = need1h ? "1 hour" : "24 hours";
          await sendToUsers(
            pending,
            `Selections due in ${hours}`,
            `${weekLabel}: finish Selections before the deadline.`,
            "selection_deadline_reminder",
            payload
          );
          await weekDoc.ref.update(
            need1h
              ? { selectionReminder1hSent: true }
              : { selectionReminder24hSent: true }
          );
        }
      }

      const nominationCounts: Record<string, number> = {};
      const noms = await weekDoc.ref.collection("nominations").get();
      const nominationKickoffs = noms.docs.map((doc) => ({ kickoff: doc.data().kickoff }));
      if (isMemberWeek) {
        for (const doc of noms.docs) {
          const uid = doc.data().submittedBy as string | undefined;
          if (!uid) continue;
          nominationCounts[uid] = (nominationCounts[uid] ?? 0) + 1;
        }
      }
      const members = memberIds.filter((id) => id.length > 0);
      const perMember = Math.max(Number(week.selectionsPerMember) || 1, 1);
      const slateSize = Number(week.slateSize) || 0;
      const espnEvents = await espnEventsForWeek(weekId, week);
      const eligibleGameCount =
        espnEvents != null && offersPickAllEligibleSlate(weekId, week)
          ? eligibleGameCountFromEspnEvents(espnEvents, nowMs)
          : null;
      const cappedSlate = cappedSlateSize(slateSize, eligibleGameCount);
      const scaledPer = scaledSelectionsPerMember(perMember, cappedSlate, members.length);
      const allSelectionsIn =
        isMemberWeek &&
        members.length > 0 &&
        members.every((id) => (nominationCounts[id] ?? 0) >= scaledPer);
      const nominationCount = Number(week.nominationCount) || 0;
      const shortCap = isShortSlateCapActive(slateSize, eligibleGameCount);
      const commissionerTarget = shortCap ? cappedSlate : Math.max(slateSize, 1);
      const commissionerSlateFull =
        !isMemberWeek && commissionerTarget > 0 && nominationCount >= commissionerTarget;
      const memberSlateFull =
        isMemberWeek && shortCap && cappedSlate > 0 && nominationCount >= cappedSlate;
      const specialRegularWeek = offersPickAllEligibleSlate(weekId, week);
      const pickAllActive =
        week.pickAllEligibleSlate === true
        || (defaultsToPickAllEligibleSlate(weekId, week)
          && week.status === "selection"
          && week.pickAllEligibleSlate !== false);
      if (
        pickAllActive
        && espnEvents != null
        && offersPickAllEligibleSlate(weekId, week)
      ) {
        await materializePickAllEligibleGames(groupId, weekId, espnEvents, nowMs);
      }
      if (!deadlinePassed && !allSelectionsIn && !commissionerSlateFull && !memberSlateFull) {
        if (!pickAllActive) continue;
      }

      // Never open a week whose slate has already kicked off. Check the
      // existing games, or the nominations if there are none, before
      // materializing so a stale week gets no writes at all.
      const trigger = deadlinePassed ? "selection_deadline" : "slate_complete";
      const existingGames = await weekDoc.ref.collection("games").get();
      const preSource = existingGames.empty ? "nominations" : "games";
      const preKickoffs = existingGames.empty
        ? nominationKickoffs
        : existingGames.docs.map((doc) => ({ kickoff: doc.data().kickoff }));
      const preSkip = pickemsOpenSkipReason(preKickoffs, nowMs);
      if (preSkip) {
        logStaleOpenSkip(groupId, weekId, preSkip, {
          source: preSource,
          trigger,
          firstKickoffMs: firstKickoffMillis(preKickoffs),
          nowMs,
        });
      }
      const allowKickoffPassedOpen =
        specialRegularWeek && pickAllActive && week.pickAllEligibleSlate !== false;
      if (preSkip === "first_kickoff_passed" && !allowKickoffPassedOpen) continue;

      if (!preSkip) {
        await materializeNominations(groupId, weekId);
      } else if (preSkip === "first_kickoff_passed" && allowKickoffPassedOpen && espnEvents != null) {
        await materializePickAllEligibleGames(groupId, weekId, espnEvents, nowMs);
      }
      const gamesSnap = await weekDoc.ref.collection("games").get();
      const games = gamesSnap.docs.map((doc) => ({ id: doc.id, kickoff: doc.data().kickoff }));
      const skipGames =
        allowKickoffPassedOpen && preSkip === "first_kickoff_passed"
          ? games.filter((game) => {
              const ms = kickoffMillis(game.kickoff);
              return ms != null && ms > nowMs;
            })
          : games;
      const postSkip =
        preSkip === "first_kickoff_passed" && allowKickoffPassedOpen
          ? pickemsOpenSkipReason(skipGames, nowMs)
          : preSkip ?? pickemsOpenSkipReason(games, nowMs);
      if (postSkip && !preSkip) {
        logStaleOpenSkip(groupId, weekId, postSkip, {
          source: "games",
          trigger,
          firstKickoffMs: firstKickoffMillis(games),
          nowMs,
        });
      }
      const gameCount = skipGames.filter((game) => kickoffMillis(game.kickoff) != null).length;
      const kickoffBlocksOpen =
        postSkip === "no_kickoffs" ||
        (postSkip === "first_kickoff_passed" && !(allowKickoffPassedOpen && gameCount > 0));
      const ready = selectionWeekReadyToOpen({
        nowMs,
        selectionDeadlineMs: deadlineMs,
        selectionMode: week.selectionMode,
        memberIds,
        nominationCounts,
        selectionsPerMember: week.selectionsPerMember,
        gameCount,
        slateSize: week.slateSize,
        eligibleGameCount,
        pickAllEligibleSlate: pickAllActive || week.pickAllEligibleSlate === true,
      });

      if (ready && !kickoffBlocksOpen) {
        const lockGames =
          allowKickoffPassedOpen && preSkip === "first_kickoff_passed" ? skipGames : games;
        const snapshot = lockSnapshotFromGames(
          lockGames,
          groupDoc.data().rules?.pickDeadline,
          isBowlFullSlateWeek(week, weekId) ? { bowlFullSlate: true } : undefined
        );
        await weekDoc.ref.update({
          status: "picking",
          selectionDeadlinePassedNotified: true,
          ...snapshot,
        });
        await notifyPickemsOpen(memberIds, weekLabel, payload);
        continue;
      }

      if (deadlinePassed && isMemberWeek && !week.selectionDeadlinePassedNotified) {
        await sendToUser(
          commissionerId,
          "Selection deadline passed",
          `${weekLabel}: fill remaining games or open with fewer.`,
          "selection_deadline_passed",
          payload
        );
        await weekDoc.ref.update({ selectionDeadlinePassedNotified: true });
      }
    }
    } catch (err) {
      logger.error("selectionDeadlineJobs: group iteration failed", {
        groupId: groupDoc.id,
        error: err instanceof Error ? err.message : String(err),
      });
    }
  }
  }
);

function logStaleOpenSkip(
  groupId: string,
  weekId: string,
  reason: PickemsOpenSkipReason,
  detail: {
    source: "games" | "nominations";
    trigger: "selection_deadline" | "slate_complete";
    firstKickoffMs: number | null;
    nowMs: number;
  }
): void {
  logger.info("selectionDeadlineJobs: skipped opening Pickems", {
    groupId,
    weekId,
    reason,
    source: detail.source,
    trigger: detail.trigger,
    firstKickoff:
      detail.firstKickoffMs == null ? null : new Date(detail.firstKickoffMs).toISOString(),
    now: new Date(detail.nowMs).toISOString(),
  });
}

async function membersMissingSelections(
  weekRef: DocumentReference,
  memberIds: string[],
  selectionsPerMember: number | undefined
): Promise<string[]> {
  const perMember = Math.max(selectionsPerMember ?? 1, 1);
  const noms = await weekRef.collection("nominations").get();
  const byUser: Record<string, number> = {};
  for (const doc of noms.docs) {
    const uid = doc.data().submittedBy as string | undefined;
    if (!uid) continue;
    byUser[uid] = (byUser[uid] ?? 0) + 1;
  }
  return memberIds.filter((id) => (byUser[id] ?? 0) < perMember);
}

/** Bowl season: 24h before the first kickoff on each Eastern game day. */
export const bowlDayBeforeReminders = onSchedule(
  { schedule: "every 15 minutes", timeoutSeconds: 120 },
  async () => {
    await runBowlDayBeforeReminders(db, Date.now());
  }
);

/** Reminders 24h and 1h before pickDeadline for weeks still in picking. */
export const deadlineReminders = onSchedule("every 15 minutes", async () => {
  const nowMs = Date.now();
  const MS_PER_MIN = 60 * 1000;
  const MS_PER_HOUR = 60 * MS_PER_MIN;
  const groups = await db.collection("groups").get();

  for (const groupDoc of groups.docs) {
    const weeks = await groupDoc.ref
      .collection("weeks")
      .where("status", "==", "picking")
      .get();

    for (const weekDoc of weeks.docs) {
      const week = weekDoc.data();
      const deadline = week.pickDeadline as Timestamp | undefined;
      if (!deadline) continue;

      const msUntil = deadline.toMillis() - nowMs;
      if (msUntil <= 0) continue;

      const in24hWindow = msUntil >= 23 * MS_PER_HOUR && msUntil <= 25 * MS_PER_HOUR;
      const in1hWindow = msUntil >= 50 * MS_PER_MIN && msUntil <= 70 * MS_PER_MIN;
      if (!in24hWindow && !in1hWindow) continue;

      const need24h = in24hWindow && !week.deadlineReminder24hSent;
      const need1h = in1hWindow && !week.deadlineReminder1hSent;
      if (!need24h && !need1h) continue;

      const rolling = isRollingLock(week.pickLockMode);
      const memberIds = (groupDoc.data().memberIds as string[]) ?? [];
      const submissions = await weekDoc.ref.collection("submissions").get();
      const submitted = new Set(
        submissions.docs.filter((d) => d.data().isLocked === true).map((d) => d.id)
      );
      const pending = memberIds.filter((id) => !submitted.has(id));
      const data = { groupId: groupDoc.id, weekId: weekDoc.id };
      const weekLabel = userFacingWeekLabel(weekDoc.id, week.weekNumber);

      if (need24h) {
        await sendToUsers(
          pending,
          rolling ? "First Pickems lock in 24 hours" : "Pickems lock in 24 hours",
          rolling
            ? `${weekLabel}: the first game locks in 24 hours. Later games stay open.`
            : `${weekLabel} Pickems lock in 24 hours. Submit before the deadline.`,
          "deadline_reminder",
          data
        );
        await weekDoc.ref.update({ deadlineReminder24hSent: true });
      }

      if (need1h) {
        await sendToUsers(
          pending,
          rolling ? "First Pickems lock in 1 hour" : "Pickems lock in 1 hour",
          rolling
            ? `${weekLabel}: the first game locks in 1 hour. Later games stay open.`
            : `${weekLabel} Pickems lock in 1 hour. Submit before the deadline.`,
          "deadline_reminder",
          data
        );
        await weekDoc.ref.update({ deadlineReminder1hSent: true });
      }
    }
  }
});

async function loadScoreboardPages(
  weekNumbers: Iterable<number>,
  postseasonEspnWeeks: Iterable<number>
): Promise<{
  byWeek: Map<number, EspnEvent[]>;
  postseasonByEspnWeek: Map<number, EspnEvent[]>;
  byId: Map<string, EspnEvent>;
}> {
  const targets = buildScoreboardFetchTargets(weekNumbers, postseasonEspnWeeks);
  const pages = await Promise.all(
    targets.map(async ({ week, seasonType }) => {
      try {
        const events = await fetchScoreboard(
          week == null ? { seasonType } : { week, seasonType }
        );
        return { week, seasonType, events };
      } catch (err) {
        logger.error("ESPN fetch failed", err);
        return { week, seasonType, events: [] as EspnEvent[] };
      }
    })
  );
  const byWeek = new Map<number, EspnEvent[]>();
  const postseasonByEspnWeek = new Map<number, EspnEvent[]>();
  const byId = new Map<string, EspnEvent>();
  for (const page of pages) {
    if (page.seasonType === BOWL_SEASON_TYPE && page.week != null) {
      postseasonByEspnWeek.set(page.week, page.events);
    } else if (page.week != null) {
      byWeek.set(page.week, page.events);
    }
    for (const event of page.events) byId.set(event.id, event);
  }
  return { byWeek, postseasonByEspnWeek, byId };
}

function bowlCatalogSyncOptions(
  groupRules: unknown,
  postseasonByEspnWeek: Map<number, EspnEvent[]>
): BowlCatalogSyncOptions {
  const week999 = postseasonByEspnWeek.get(ESPN_BOWL2_POSTSEASON_WEEK) ?? [];
  return {
    groupRules: groupRules as { bowlSeason?: BowlSeasonRules | null },
    playoffEventIds: playoffEventIdsFromCatalog(week999),
  };
}

/**
 * Selection weeks have no slate docs yet. Publish ESPN kickoffs onto
 * gameLock/current so a member swap has to use the real kickoff. An empty
 * scoreboard (fetch failure or no games) leaves an existing catalog in place.
 * Mode B also runs `syncBowlCatalogSlate`, which writes the full-catalog
 * kickoff map (and `liveIds` as games finalize) on `gameLock/current`.
 */
function rememberBowlWeekForPush(
  cache: Map<string, ActiveBowlWeek>,
  input: {
    groupId: string;
    weekId: string;
    weekRef: DocumentReference;
    week: Record<string, unknown>;
    leagueName: string;
    memberIds: string[];
    gamesDocs: BowlSlateGameDoc[];
  }
): void {
  const row = activeBowlWeekFromSlate({
    groupId: input.groupId,
    weekId: input.weekId,
    weekRef: input.weekRef,
    week: input.week,
    leagueName: input.leagueName,
    memberIds: input.memberIds,
    gamesDocs: input.gamesDocs,
  });
  if (row) cache.set(`${input.groupId}\0${input.weekId}`, row);
}

async function publishSelectionKickoffCatalog(
  weekDoc: QueryDocumentSnapshot,
  eventsByScoreboardWeek: Map<number, EspnEvent[]>,
  postseasonByEspnWeek: Map<number, EspnEvent[]>,
  syncOptions?: BowlCatalogSyncOptions,
  playoffPickableOut?: Set<string>
): Promise<BowlSlateGameDoc[] | null> {
  const weekNumber = weekDoc.data().weekNumber;
  if (typeof weekNumber !== "number") return null;
  const data = weekDoc.data();
  const bowl =
    isBowlWeekId(weekDoc.id) ||
    (data.seasonType as number | undefined) === BOWL_SEASON_TYPE;
  const events = bowl
    ? bowlWeekCatalogEvents(weekDoc.id, data, postseasonByEspnWeek)
    : eventsByScoreboardWeek.get(espnScoreboardWeek(weekNumber)) ?? [];
  if (!events || events.length === 0) return null;
  if (isBowlFullSlateWeek(data, weekDoc.id)) {
    const syncResult = await syncBowlCatalogSlate(weekDoc.ref, weekDoc.id, data, events, syncOptions);
    if (syncResult && playoffPickableOut) {
      for (const id of syncResult.playoffPickableGameIds) playoffPickableOut.add(id);
    }
    return syncResult?.gamesDocs ?? null;
  }
  const millisById = kickoffsMillisByEspnEventId(events);
  const ids = Object.keys(millisById);
  if (ids.length === 0) return null;
  const kickoffs: Record<string, Timestamp> = {};
  const phases: Record<string, string> = {};
  for (const id of ids) {
    kickoffs[id] = Timestamp.fromMillis(millisById[id]);
    phases[id] = "pre";
  }
  const lockRef = weekDoc.ref.collection("gameLock").doc("current");
  const lockSnap = await lockRef.get();
  const lockExisting = lockSnap.exists ? lockSnap.data() : undefined;
  if (catalogGameLockMirrorChanged(lockExisting, kickoffs, phases, [])) {
    await lockRef.set(
      {
        kickoffs,
        phases,
        liveIds: [],
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  }
  return null;
}

/** Lock weeks past deadline; score finals from ESPN. Also catalogs Selection kickoffs. */
export const lockAndScoreWeeks = onSchedule(
  { schedule: "every 5 minutes", timeoutSeconds: 300, memory: "512MiB" },
  async () => {
  const now = Date.now();
  const playoffPickableGameIds = new Set<string>();
  const bowlWeeksForPush = new Map<string, ActiveBowlWeek>();
  const groups = await db.collection("groups").get();
  const activeWeeksByGroup: Array<{
    groupDoc: QueryDocumentSnapshot;
    memberIds: string[];
    scoringWeeks: QueryDocumentSnapshot[];
    selectionWeeks: QueryDocumentSnapshot[];
  }> = [];
  const weekNumbers = new Set<number>();
  const postseasonEspnWeeks = new Set<number>();

  for (const groupDoc of groups.docs) {
    const memberIds = (groupDoc.data().memberIds as string[]) ?? [];
    const weeks = await groupDoc.ref
      .collection("weeks")
      .where("status", "in", ["selection", "picking", "locked"])
      .get();
    const scoringWeeks: QueryDocumentSnapshot[] = [];
    const selectionWeeks: QueryDocumentSnapshot[] = [];
    for (const weekDoc of weeks.docs) {
      const number = weekDoc.data().weekNumber;
      if (typeof number === "number") weekNumbers.add(number);
      const data = weekDoc.data();
      for (const w of postseasonEspnWeeksForWeekDocs([{ id: weekDoc.id, data }])) {
        postseasonEspnWeeks.add(w);
      }
      if (weekDoc.data().status === "selection") selectionWeeks.push(weekDoc);
      else scoringWeeks.push(weekDoc);
    }
    activeWeeksByGroup.push({ groupDoc, memberIds, scoringWeeks, selectionWeeks });
  }

  const scoringWeekRefs = activeWeeksByGroup.flatMap(({ scoringWeeks }) =>
    scoringWeeks.map((weekDoc) => weekDoc.ref)
  );
  const slateEspnEventIds = await collectSlateEspnEventIds(scoringWeekRefs);

  const { byWeek, postseasonByEspnWeek, byId: eventById } = await loadScoreboardPages(
    weekNumbers,
    postseasonEspnWeeks
  );
  await fillMissingEspnEventsFromSummaries(slateEspnEventIds, eventById, { log: logger });

  for (const { selectionWeeks, groupDoc } of activeWeeksByGroup) {
    const syncOptions = bowlCatalogSyncOptions(groupDoc.data()?.rules, postseasonByEspnWeek);
    const memberIds = (groupDoc.data().memberIds as string[]) ?? [];
    const leagueName = leagueDisplayName(groupDoc.data()?.name);
    for (const weekDoc of selectionWeeks) {
      const gamesDocs = await publishSelectionKickoffCatalog(
        weekDoc,
        byWeek,
        postseasonByEspnWeek,
        syncOptions,
        playoffPickableGameIds
      );
      if (gamesDocs && gamesDocs.length > 0) {
        const refreshed = await weekDoc.ref.get();
        const weekData = refreshed.exists ? (refreshed.data() ?? weekDoc.data()) : weekDoc.data();
        rememberBowlWeekForPush(bowlWeeksForPush, {
          groupId: groupDoc.id,
          weekId: weekDoc.id,
          weekRef: weekDoc.ref,
          week: weekData,
          leagueName,
          memberIds,
          gamesDocs,
        });
      }
    }
  }

  const playoffIdsForSync = playoffEventIdsFromCatalog(
    postseasonByEspnWeek.get(ESPN_BOWL2_POSTSEASON_WEEK) ?? []
  );

  for (const { groupDoc, memberIds, scoringWeeks } of activeWeeksByGroup) {
    const groupId = groupDoc.id;
    const leagueName = leagueDisplayName(groupDoc.data()?.name);
    const leaguePickMode = resolvePickMode(groupDoc.data()?.rules?.pickMode);

    for (const weekDoc of scoringWeeks) {
      const week = weekDoc.data();
      const weekId = weekDoc.id;
      const pickMode = resolveWeekPickMode(week.pickMode, leaguePickMode);
      const rolling = isRollingLock(week.pickLockMode);

      let gamesDocs: BowlSlateGameDoc[] | null = null;
      if (isBowlFullSlateWeek(week, weekId)) {
        const catalogEvents = bowlWeekCatalogEvents(weekId, week, postseasonByEspnWeek);
        if (catalogEvents.length > 0) {
          // Catalog sync (slate + pick cleanup) must run before ESPN scoring reads games below.
          const syncResult = await syncBowlCatalogSlate(weekDoc.ref, weekId, week, catalogEvents, {
            groupRules: groupDoc.data()?.rules as { bowlSeason?: BowlSeasonRules | null },
            playoffEventIds: playoffIdsForSync,
            skipGameLockMirror: true,
          });
          if (syncResult) {
            for (const id of syncResult.playoffPickableGameIds) playoffPickableGameIds.add(id);
            gamesDocs = syncResult.gamesDocs;
          }
        }
      }

      const gamesSnap =
        gamesDocs != null && gamesDocs.length > 0
          ? { docs: gamesDocs, empty: gamesDocs.length === 0 }
          : await weekDoc.ref.collection("games").get();
      if (gamesSnap.empty) {
        if (week.status === "picking") {
          await materializeNominations(groupId, weekId);
        }
        continue;
      }

      rememberBowlWeekForPush(bowlWeeksForPush, {
        groupId,
        weekId,
        weekRef: weekDoc.ref,
        week,
        leagueName,
        memberIds,
        gamesDocs: gamesSnap.docs as BowlSlateGameDoc[],
      });

      const gameLockSnap = await weekDoc.ref.collection("gameLock").doc("current").get();
      const gameLockExisting = gameLockSnap.exists ? gameLockSnap.data() : undefined;

      if (rolling && week.status === "picking") {
        await revealLockedGames({
          weekRef: weekDoc.ref,
          week,
          games: gamesSnap,
          now,
        });
      }

      let fullLockMs = effectiveWeekLockMillis(week);
      if (fullLockMs == null && rolling) {
        fullLockMs = lastKickoffMillis(
          gamesSnap.docs.map((doc) => ({ kickoff: doc.data().kickoff }))
        );
      }
      if (!rolling) {
        const deadline = week.pickDeadline as Timestamp | undefined;
        fullLockMs = deadline ? deadline.toMillis() : fullLockMs;
      }

      if (week.status === "picking" && fullLockMs != null && fullLockMs <= now) {
        await weekDoc.ref.update({
          status: "locked",
          lockedAt: FieldValue.serverTimestamp(),
        });
        await sendToUsers(
          memberIds,
          "Pickems are locked",
          `${userFacingWeekLabel(weekId, week.weekNumber)} is locked. Good luck.`,
          "deadline_locked",
          { groupId, weekId }
        );
        week.status = "locked";
        patchCachedBowlWeek(bowlWeeksForPush, groupId, weekId, { status: "locked" });
      }

      let anyFinalizedThisPass = false;
      const changedGameIds = new Set<string>();
      const scoreChangedGameIds = new Set<string>();
      const updatedGames: SlateGameDoc[] = [];
      const noPickGames: NoPickGame[] = [];
      const lockKickoffs: Record<string, Timestamp> = {};
      const lockPhases: Record<string, string> = {};
      const weekForLock = {
        ...week,
        allowLatePicks: groupDoc.data()?.rules?.allowLatePicks === true,
      };
      for (const gameDoc of gamesSnap.docs) {
        const game = { id: gameDoc.id, ...gameDoc.data() } as unknown as SlateGameDoc;
        const kickoffMsForLock = kickoffMillis(game.kickoff);
        if (kickoffMsForLock != null) lockKickoffs[game.id] = Timestamp.fromMillis(kickoffMsForLock);

        if (isVoidedSlateGame(game)) {
          lockPhases[game.id] = canonicalPhase("voided");
          updatedGames.push(game);
          continue;
        }

        const event = eventById.get(game.espnEventId);
        const competition = event?.competitions?.[0];
        // Operator unvoid (`adminUnvoidSlateGame`) can restore a game; the next poll re-applies
        // auto-void when ESPN still reports a credible canceled stub (`espnShouldAutoVoidCompetition`).
        if (competition && espnShouldAutoVoidCompetition(competition)) {
          const voidPatch = {
            status: "voided" as const,
            voided: true,
            voidedAt: FieldValue.serverTimestamp(),
            voidReason: "espnCanceled" as const,
            voidedFromStatus: voidedFromStatus(game.status),
          };
          await gameDoc.ref.update(voidPatch);
          const voidedGame: SlateGameDoc = { ...game, ...voidPatch };
          lockPhases[game.id] = canonicalPhase("voided");
          updatedGames.push(voidedGame);
          continue;
        }

        const parsed = event
          ? parseSlateEventScores(event, game.homeTeamId, game.awayTeamId)
          : null;
        if (parsed?.teamIdsMatched === false) {
          logger.warn("espn_score_team_id_mismatch", {
            groupId,
            weekId,
            gameId: game.id,
            espnEventId: game.espnEventId,
            slateHomeTeamId: game.homeTeamId,
            slateAwayTeamId: game.awayTeamId,
          });
        }
        const allowBowlScore =
          !isBowlFullSlateWeek(week, weekId) || bowlGameAllowsEspnScoreUpdate(game, now);
        const scoredParsed =
          parsed && parsed.teamIdsMatched !== false && allowBowlScore ? parsed : null;
        const nextStatus = nextLockAndScoreStatus(game.status, parsed, scoredParsed);
        const locked = gameEffectivelyLocked(
          weekForLock,
          { id: game.id, kickoff: game.kickoff, status: nextStatus },
          now
        );
        const freeze = lockedSpreadPatch(game, locked);
        const graded: SlateGameDoc = { ...game, status: nextStatus };
        if (freeze?.op === "set") {
          graded.lockedSpread = freeze.lockedSpread;
          graded.lockedSpreadTeamId = freeze.lockedSpreadTeamId;
        } else if (freeze?.op === "clear") {
          graded.lockedSpread = undefined;
          graded.lockedSpreadTeamId = undefined;
        }
        const livePatch = oddsRefreshPatch(
          game,
          event ? liveSpreadFromEvent(event, game.homeTeamId, game.awayTeamId) : null
        );
        if (livePatch) {
          graded.liveSpread = livePatch.liveSpread;
          graded.liveSpreadTeamId = livePatch.liveSpreadTeamId;
        }
        lockPhases[game.id] = canonicalPhase(nextStatus);

        if (!scoredParsed) {
          const spreadPatch: Record<string, unknown> = {};
          if (game.status !== nextStatus) spreadPatch.status = nextStatus;
          if (freeze?.op === "set") {
            spreadPatch.lockedSpread = freeze.lockedSpread;
            spreadPatch.lockedSpreadTeamId = freeze.lockedSpreadTeamId;
          } else if (freeze?.op === "clear") {
            spreadPatch.lockedSpread = FieldValue.delete();
            spreadPatch.lockedSpreadTeamId = FieldValue.delete();
          }
          if (livePatch) {
            spreadPatch.liveSpread = livePatch.liveSpread;
            spreadPatch.liveSpreadTeamId = livePatch.liveSpreadTeamId;
          }
          if (Object.keys(spreadPatch).length > 0) {
            await gameDoc.ref.update(spreadPatch);
          }
          updatedGames.push(graded);
          continue;
        }

        const prevStatus = game.status;
        const patch: Record<string, unknown> = { status: nextStatus };
        if (scoredParsed.homeScore != null) patch.homeScore = scoredParsed.homeScore;
        if (scoredParsed.awayScore != null) patch.awayScore = scoredParsed.awayScore;
        if (scoredParsed.homeLineScores && scoredParsed.homeLineScores.length > 0) {
          patch.homeLineScores = scoredParsed.homeLineScores;
        }
        if (scoredParsed.awayLineScores && scoredParsed.awayLineScores.length > 0) {
          patch.awayLineScores = scoredParsed.awayLineScores;
        }
        if (
          nextStatus === "final" &&
          scoredParsed.homeScore != null &&
          scoredParsed.awayScore != null
        ) {
          const line = gradingLine(graded);
          patch.winnerTeamId = coveredTeamId(
            { ...graded, spread: line.spread, spreadTeamId: line.spreadTeamId },
            scoredParsed.homeScore,
            scoredParsed.awayScore,
            pickMode
          );
        }
        if (freeze?.op === "set") {
          patch.lockedSpread = freeze.lockedSpread;
          patch.lockedSpreadTeamId = freeze.lockedSpreadTeamId;
        } else if (freeze?.op === "clear") {
          patch.lockedSpread = FieldValue.delete();
          patch.lockedSpreadTeamId = FieldValue.delete();
        }
        if (livePatch) {
          patch.liveSpread = livePatch.liveSpread;
          patch.liveSpreadTeamId = livePatch.liveSpreadTeamId;
        }
        const spreadWrite = freeze != null || livePatch != null;
        const scoreChanged = slateGameNeedsWrite(game, nextStatus, scoredParsed);
        if (scoreChanged || spreadWrite) {
          const transitioningToFinal = prevStatus !== "final" && nextStatus === "final";
          let notifyFinal = false;
          if (transitioningToFinal) {
            notifyFinal = await db.runTransaction(async (tx) => {
              const fresh = await tx.get(gameDoc.ref);
              const claim = shouldNotifyGameFinal({
                prevStatus: fresh.get("status") ?? prevStatus,
                nextStatus,
                finalNotifiedAt: fresh.get("finalNotifiedAt"),
              });
              const update: Record<string, unknown> = { ...patch };
              if (claim) update.finalNotifiedAt = FieldValue.serverTimestamp();
              tx.update(gameDoc.ref, update);
              return claim;
            });
          } else {
            await gameDoc.ref.update(patch);
          }
          if (scoreChanged) scoreChangedGameIds.add(game.id);
          changedGameIds.add(game.id);
          if (transitioningToFinal) anyFinalizedThisPass = true;
          if (notifyFinal) {
            if (scoredParsed.homeScore != null) graded.homeScore = scoredParsed.homeScore;
            if (scoredParsed.awayScore != null) graded.awayScore = scoredParsed.awayScore;
            const line = gradingLine(graded);
            const finalGame = { ...graded, spread: line.spread, spreadTeamId: line.spreadTeamId };
            await notifyGameFinal(groupId, weekId, finalGame, pickMode, week, now, leagueName);
            if (gameEffectivelyLocked(weekForLock, graded, now)) {
              noPickGames.push(
                noPickGameFromSlate({
                  id: finalGame.id,
                  locked: true,
                  awayTeamAbbreviation: finalGame.awayTeamAbbreviation,
                  homeTeamAbbreviation: finalGame.homeTeamAbbreviation,
                  awayTeamName: finalGame.awayTeamName,
                  homeTeamName: finalGame.homeTeamName,
                  awayScore: finalGame.awayScore,
                  homeScore: finalGame.homeScore,
                  spread: line.spread,
                  spreadTeamId: line.spreadTeamId,
                  homeTeamId: finalGame.homeTeamId,
                  awayTeamId: finalGame.awayTeamId,
                })
              );
            }
          }
        }
        if (scoredParsed.homeScore != null) graded.homeScore = scoredParsed.homeScore;
        if (scoredParsed.awayScore != null) graded.awayScore = scoredParsed.awayScore;
        if (typeof patch.winnerTeamId === "string") graded.winnerTeamId = patch.winnerTeamId;
        updatedGames.push(graded);
      }

      if (Object.keys(lockPhases).length > 0) {
        const liveIds = phaseLockedGameIds(updatedGames);
        if (catalogGameLockMirrorChanged(gameLockExisting, lockKickoffs, lockPhases, liveIds)) {
          await weekDoc.ref.collection("gameLock").doc("current").set(
            {
              kickoffs: lockKickoffs,
              phases: lockPhases,
              // Non-pregame ids. Rules `hasAny` this list instead of walking `phases`.
              liveIds,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
        }
      }

      if (noPickGames.length > 0) {
        await notifyMissedPicks(groupId, weekId, week.status, memberIds, noPickGames, leagueName, pickMode);
      }

      const allFinal = allSlateGamesFinal(updatedGames);
      const anyGameFinal = updatedGames.some((g) => g.status === "final");
      if ((week.status === "locked" || week.status === "picking") && allFinal) {
        await scoreWeek(groupId, weekId, week.weekNumber as number, updatedGames, memberIds, pickMode);
        week.status = "scored";
        patchCachedBowlWeek(bowlWeeksForPush, groupId, weekId, { status: "scored" });
      } else if (anyGameFinal) {
        // Rolling weeks stay `picking` until the last kickoff; refresh on those finals too,
        // and self-heal a standings doc still pointing at last week.
        let standingsWeekNumber: unknown = undefined;
        if (!anyFinalizedThisPass) {
          const standingsSnap = await groupDoc.ref.collection("standings").doc("current").get();
          standingsWeekNumber = standingsSnap.data()?.weekNumber;
        }
        const refresh = shouldRefreshLiveStandings({
          weekStatus: week.status,
          weekNumber: week.weekNumber,
          anyFinalizedThisPass,
          anyGameFinal,
          standingsWeekNumber,
        });
        if (refresh) {
          // A self-heal rewrite (no game finalized this pass) still updates the
          // board, but an empty changed set cannot take anyone into the lead.
          await refreshLiveStandings(
            groupId,
            weekId,
            week.weekNumber as number,
            updatedGames,
            pickMode,
            anyFinalizedThisPass ? changedGameIds : new Set<string>(),
            now
          );
        }
      }

      const cachedBowlWeek = bowlWeeksForPush.get(`${groupId}\0${weekId}`);
      if (cachedBowlWeek) {
        refreshActiveBowlWeekGames(cachedBowlWeek, updatedGames);
      }

      if (scoreChangedGameIds.size > 0 || allFinal) {
        const rules = (groupDoc.data()?.rules ?? {}) as {
          allowLatePicks?: unknown;
          latePickPenaltyWins?: unknown;
        };
        const penalty = rules.latePickPenaltyWins;
        try {
          await pushLiveActivityUpdates({
            groupId,
            weekId,
            games: updatedGames,
            changedGameIds: scoreChangedGameIds,
            pickMode,
            dismiss: allFinal,
            nowMs: now,
            memberIds,
            applyLatePenalty: !rolling && rules.allowLatePicks === true,
            latePickPenaltyWins: typeof penalty === "number" && Number.isFinite(penalty) ? penalty : 0,
            deadline: week.pickDeadline,
          });
        } catch (err) {
          const code =
            err && typeof err === "object" && "code" in err
              ? String((err as { code?: unknown }).code ?? "")
              : "";
          logger.error("live activity update failed", { groupId, weekId, code });
        }
      }
    }
  }

  const pushMarkerWeeks = bowlPushWeeksForStatuses(bowlWeeksForPush.values(), ["picking", "locked"]);
  const pushPickingWeeks = bowlPushWeeksForStatuses(bowlWeeksForPush.values(), ["picking"]);
  const playoffPreload =
    pushMarkerWeeks.length > 0 || pushPickingWeeks.length > 0
      ? { markerWeeks: pushMarkerWeeks, pickingWeeks: pushPickingWeeks }
      : undefined;

  try {
    await processPlayoffPickablePendingNotifications(db, now, [...playoffPickableGameIds], playoffPreload);
  } catch (err) {
    logger.error("playoff pickable notify failed", { error: String(err) });
  }
});

async function notifyGameFinal(
  groupId: string,
  weekId: string,
  game: SlateGameDoc,
  pickMode: PickMode,
  week: {
    pickLockMode?: unknown;
    remainingLockAt?: unknown;
    pickDeadline?: unknown;
    gameKickoffs?: Record<string, unknown>;
  },
  nowMs: number,
  leagueName: string
): Promise<void> {
  if (!gameIsLocked(week, game.id, game.kickoff, nowMs)) {
    logger.info("game_final", { groupId, weekId, gameId: game.id, decision: "skip_unlocked" });
    return;
  }

  const picksSnap = await db
    .collection("groups")
    .doc(groupId)
    .collection("weeks")
    .doc(weekId)
    .collection("picks")
    .get();

  const covered = game.winnerTeamId;
  const periods = periodInputFromGame(game);

  for (const pickDoc of picksSnap.docs) {
    const pick = pickDoc.data() as PickDoc;
    const chosen = pick.picks?.[game.id];
    if (!chosen) continue;
    const userId = pick.userId || pickDoc.id;
    let result = "push";
    if (covered && covered === chosen) result = "covered";
    else if (covered) result = "missed";

    try {
      const [userSnap, memberSnap] = await Promise.all([
        db.collection("users").doc(userId).get(),
        db.collection("groups").doc(groupId).collection("members").doc(userId).get(),
      ]);
      const userData = userSnap.data();
      const memberData = memberSnap.data();
      if (!shouldSendDeadlinePush(userData, "game_final", memberData)) continue;

      const spicy = resolveSpicyAlerts(userData, memberData);
      const copyInput = {
        userId,
        gameId: game.id,
        groupId,
        pickMode,
        spicyAlerts: spicy,
        pickedTeamId: chosen,
        homeTeamId: game.homeTeamId,
        awayTeamId: game.awayTeamId,
        homeTeamName: game.homeTeamName,
        awayTeamName: game.awayTeamName,
        homeTeamAbbreviation: game.homeTeamAbbreviation,
        awayTeamAbbreviation: game.awayTeamAbbreviation,
        homeScore: game.homeScore,
        awayScore: game.awayScore,
        spread: game.spread,
        spreadTeamId: game.spreadTeamId,
        winnerTeamId: covered,
        previous: readLastSpicyGameFinal(userData),
        ...periods,
      };
      const copy = gameFinalPushCopy(copyInput);
      const alert = buildGameFinalPush({
        leagueName,
        groupId,
        weekId,
        gameId: game.id,
        pickMode,
        matchup: matchupFromGame(game),
      });
      // Always state this user's pick (and their line) so a loss cannot read as a win.
      const pickSubtitle = gameFinalPickSubtitle(leagueName, copyInput);
      if (pickSubtitle) alert.subtitle = pickSubtitle;
      logger.info("game_final", {
        groupId,
        weekId,
        gameId: game.id,
        userId,
        result,
        spicy,
        scenario: classifyGameFinal(copyInput).scenario,
        subtitle: alert.subtitle,
      });
      await sendToUser(
        userId,
        copy.title,
        copy.body,
        "game_final",
        { ...alert.data, result },
        undefined,
        alert
      );
      if (!spicy || !userSnap.exists) continue;
      await db.collection("users").doc(userId).set(
        {
          lastSpicyGameFinalKey: spicyGameFinalKey(groupId, game.id),
          lastSpicyGameFinalTitle: copy.title,
          lastSpicyGameFinalBody: copy.body,
        },
        { merge: true }
      );
    } catch (err) {
      logger.error("game_final push failed", {
        groupId,
        weekId,
        gameId: game.id,
        userId,
        error: String(err),
      });
    }
  }
}

/**
 * One combined push per member who left a locked, just-final game blank.
 * Claim `noPickAlerts/{userId}` before send so a retry cannot double-fire.
 * A member with game results off is not claimed; they simply miss this push.
 */
async function notifyMissedPicks(
  groupId: string,
  weekId: string,
  weekStatus: unknown,
  memberIds: string[],
  games: NoPickGame[],
  leagueName: string,
  pickMode: PickMode
): Promise<void> {
  const groupRef = db.collection("groups").doc(groupId);
  const weekRef = groupRef.collection("weeks").doc(weekId);
  const [membersSnap, picksSnap] = await Promise.all([
    groupRef.collection("members").get(),
    weekRef.collection("picks").get(),
  ]);
  const members = membersOnRoster(
    membersSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() } as MemberDoc)),
    memberIds
  );
  const picksByDocId = new Map<string, Record<string, string>>();
  const picksByUserField = new Map<string, Record<string, string>>();
  for (const doc of picksSnap.docs) {
    const data = doc.data() as PickDoc;
    const picks = data.picks ?? {};
    picksByDocId.set(doc.id, picks);
    if (typeof data.userId === "string" && data.userId) picksByUserField.set(data.userId, picks);
  }

  for (const member of members) {
    const userId = member.id;
    if (!userId) continue;
    try {
      const [userSnap, memberSnap] = await Promise.all([
        db.collection("users").doc(userId).get(),
        groupRef.collection("members").doc(userId).get(),
      ]);
      const userData = userSnap.data();
      const memberData = memberSnap.data();
      const wantsGameFinals = shouldSendDeadlinePush(userData, "game_final", memberData);
      const spicyAlerts = resolveSpicyAlerts(userData, memberData);
      const picks = picksByDocId.get(userId) ?? picksByUserField.get(userId) ?? {};
      const base = {
        weekStatus,
        games,
        userId,
        picks,
        wantsGameFinals,
        spicyAlerts,
      };
      if (!wantsGameFinals) {
        if (planNoPickPush({ ...base, wantsGameFinals: true, alreadyNotifiedGameIds: [] })) {
          logger.info("no_pick", { groupId, weekId, userId, decision: "pref_off" });
        }
        continue;
      }
      if (!planNoPickPush({ ...base, alreadyNotifiedGameIds: [] })) continue;

      const alertRef = weekRef.collection("noPickAlerts").doc(userId);
      const plan = await db.runTransaction(async (tx) => {
        const snap = await tx.get(alertRef);
        const prior = notifiedNoPickGameIds(snap.data());
        const fresh = planNoPickPush({ ...base, alreadyNotifiedGameIds: prior });
        if (!fresh) return null;
        const gameIds = [...new Set([...prior, ...fresh.gameIds])].sort();
        tx.set(
          alertRef,
          { gameIds, updatedAt: FieldValue.serverTimestamp() },
          { merge: true }
        );
        return fresh;
      });
      if (!plan) {
        logger.info("no_pick", { groupId, weekId, userId, decision: "already_sent" });
        continue;
      }
      const alert = buildNoPickPush({
        leagueName,
        groupId,
        weekId,
        pickMode,
        games: plan.gameIds.map((id) => {
          const game = games.find((candidate) => candidate.id === id);
          return {
            id,
            away: game?.away ?? "AWAY",
            home: game?.home ?? "HOME",
            awayScore: game?.awayScore,
            homeScore: game?.homeScore,
            spreadLabel: game?.spreadLabel,
          };
        }),
      });
      logger.info("no_pick", {
        groupId,
        weekId,
        userId,
        decision: "send",
        gameIds: plan.gameIds,
        spicy: spicyAlerts,
        subtitle: alert.subtitle,
      });
      await sendToUser(
        userId,
        plan.title,
        plan.body,
        "game_final",
        {
          ...alert.data,
          gameIds: plan.gameIds.join(","),
          result: "no_pick",
          gameCount: String(plan.gameIds.length),
        },
        undefined,
        alert
      );
    } catch (err) {
      logger.error("no_pick push failed", { groupId, weekId, userId, error: String(err) });
    }
  }
}

async function refreshLiveStandings(
  groupId: string,
  weekId: string,
  weekNumber: number,
  games: SlateGameDoc[],
  pickMode: PickMode = "ats",
  changedGameIds: ReadonlySet<string> = new Set(),
  nowMs: number = Date.now()
): Promise<void> {
  const [membersSnap, picksSnap, standingsSnap, groupSnap, weekSnap] = await Promise.all([
    db.collection("groups").doc(groupId).collection("members").get(),
    db.collection("groups").doc(groupId).collection("weeks").doc(weekId).collection("picks").get(),
    db.collection("groups").doc(groupId).collection("standings").doc("current").get(),
    db.collection("groups").doc(groupId).get(),
    db.collection("groups").doc(groupId).collection("weeks").doc(weekId).get(),
  ]);

  const standingsData = standingsSnap.data();
  const storedEntries = standingsData?.entries;
  const previous = standingsData
    ? {
        weekNumber: standingsData.weekNumber as unknown,
        entries: Array.isArray(storedEntries)
          ? (storedEntries as Array<{ id: string; weeklyWins: number }>)
          : [],
      }
    : undefined;

  const members = membersOnRoster(
    membersSnap.docs.map((d) => ({ id: d.id, ...d.data() } as MemberDoc)),
    groupSnap.data()?.memberIds as string[] | undefined
  );
  const picks = picksSnap.docs.map((d) => ({ ...(d.data() as PickDoc), userId: d.id }));
  const rules = (groupSnap.data()?.rules ?? {}) as {
    allowLatePicks?: boolean;
    latePickPenaltyWins?: number;
    pickMode?: unknown;
  };
    const deadline = weekSnap.data()?.pickDeadline;
  const mode = resolveWeekPickMode(weekSnap.data()?.pickMode ?? pickMode, rules.pickMode);

  const liveMemberScores = memberScoresOnSlate(members, picks, games, {
    allowLatePicks: !isRollingLock(weekSnap.data()?.pickLockMode) && rules.allowLatePicks === true,
    latePickPenaltyWins: rules.latePickPenaltyWins,
    deadline,
    pickMode: mode,
  });

  const entries = members.map((member) => {
    const scored = liveMemberScores.get(member.id) ?? { wins: 0, losses: 0 };
    return {
      id: member.id,
      displayName: member.displayName,
      avatarColorHex: member.avatarColorHex ?? "#DC2626",
      weeklyWins: scored.wins,
      weeklyLosses: scored.losses,
      seasonWins: member.seasonWins ?? 0,
      seasonLosses: member.seasonLosses ?? 0,
    };
  });

  const ranked = rankEntries(entries);
  const standingsRef = db.collection("groups").doc(groupId).collection("standings").doc("current");
  await standingsRef.set({
    groupId,
    weekNumber,
    entries: ranked,
    updatedAt: FieldValue.serverTimestamp(),
  });

  const refreshWeekData = weekSnap.data() ?? {};
  if (
    isBowlWeekId(weekId) ||
    (refreshWeekData.seasonType as number | undefined) === BOWL_SEASON_TYPE
  ) {
    const weeksSnap = await db.collection("groups").doc(groupId).collection("weeks").get();
    const groupWeeks = weeksSnap.docs.map((d) => ({ id: d.id, data: d.data() }));
    const bowlTotals = await bowlLeaderboardTotalsForRefresh(
      db,
      groupId,
      groupWeeks,
      members,
      rules,
      mode,
      weekId,
      refreshWeekData.status,
      liveMemberScores
    );
    const batch = db.batch();
    const membersCol = db.collection("groups").doc(groupId).collection("members");
    let wroteBowlMemberTotals = false;
    for (const member of members) {
      const bowl = bowlTotals.get(member.id) ?? { wins: 0, losses: 0 };
      const priorWins = member.bowlWins ?? 0;
      const priorLosses = member.bowlLosses ?? 0;
      if (priorWins === bowl.wins && priorLosses === bowl.losses) continue;
      wroteBowlMemberTotals = true;
      batch.update(membersCol.doc(member.id), {
        bowlWins: bowl.wins,
        bowlLosses: bowl.losses,
      });
    }
    if (wroteBowlMemberTotals) await batch.commit();
  }

  const weekData = weekSnap.data() ?? {};
  const recipients = tookTheLeadRecipients({
    weekNumber,
    week: weekData,
    current: ranked.map((entry) => ({ id: entry.id, weeklyWins: entry.weeklyWins })),
    previous,
    games,
    changedGameIds,
    // Doc id is the roster id, matching the board built above.
    pickedUserIds: userIdsWithPicks(picks),
    nowMs,
  });

  for (const userId of recipients) {
    const weeklyWins = ranked.find((entry) => entry.id === userId)?.weeklyWins ?? 0;
    const alertRef = db
      .collection("groups")
      .doc(groupId)
      .collection("weeks")
      .doc(weekId)
      .collection("leadAlerts")
      .doc(userId);
    const decision = await db.runTransaction(async (tx) => {
      const snap = await tx.get(alertRef);
      const existing = snap.exists ? snap.data() : undefined;
      if (!shouldClaimLeadAlert(existing, weeklyWins, nowMs)) return "skip" as const;
      const priorCount = existing && typeof existing.count === "number" ? existing.count : 0;
      tx.set(alertRef, {
        lastWins: weeklyWins,
        lastSentAt: FieldValue.serverTimestamp(),
        count: priorCount + 1,
      });
      return "send" as const;
    });
    logger.info("took_the_lead", { groupId, weekId, userId, weeklyWins, decision });
    if (decision !== "send") continue;
    const alert = buildLeadPush({
      leagueName: leagueDisplayName(groupSnap.data()?.name),
      groupId,
      weekId,
      weekNumber,
    });
    await sendToUser(
      userId,
      "You took the lead",
      "You're #1 on the live board.",
      "took_the_lead",
      alert.data,
      undefined,
      alert
    );
  }
}

async function scoreWeek(
  groupId: string,
  weekId: string,
  weekNumber: number,
  games: SlateGameDoc[],
  memberIds: string[],
  pickMode: PickMode = "ats"
): Promise<void> {
  const groupRef = db.collection("groups").doc(groupId);
  const weekRef = groupRef.collection("weeks").doc(weekId);
  const membersCol = groupRef.collection("members");
  const picksCol = weekRef.collection("picks");
  const standingsRef = groupRef.collection("standings").doc("current");

  let awards: ReturnType<typeof computeWeekAwards> = {};
  let skipped = false;

  await db.runTransaction(async (tx) => {
    const weekSnap = await tx.get(weekRef);
    const week = weekSnap.data();
    const status = week?.status as string | undefined;
    if (status === "scored" || week?.scoredAt != null) {
      skipped = true;
      return;
    }
    if (status !== "locked" && status !== "picking") {
      skipped = true;
      return;
    }

    const [groupSnap, membersSnap, picksSnap, weeksSnap] = await Promise.all([
      tx.get(groupRef),
      tx.get(membersCol),
      tx.get(picksCol),
      tx.get(groupRef.collection("weeks")),
    ]);
    const groupWeeks = weeksSnap.docs.map((d) => ({ id: d.id, data: d.data() }));
    const rules = (groupSnap.data()?.rules ?? {}) as {
      allowLatePicks?: boolean;
      latePickPenaltyWins?: number;
      pickMode?: unknown;
      bowlSeason?: { countsTowardSeasonStandings?: boolean };
    };
    const isBowl = isBowlWeekId(weekId) || (week?.seasonType as number | undefined) === BOWL_SEASON_TYPE;
    const bowlTowardSeason =
      isBowl &&
      countsTowardSeasonStandingsAtScoreForNewlyScoredWeek(rules, weekId, week, groupWeeks);
    const deadline = week?.pickDeadline;
    const mode = resolveWeekPickMode(week?.pickMode ?? pickMode, rules.pickMode);

    const members = membersOnRoster(
      membersSnap.docs.map((d) => ({ id: d.id, ...d.data() } as MemberDoc)),
      (groupSnap.data()?.memberIds as string[] | undefined) ?? memberIds
    );
    const picks = picksSnap.docs.map((d) => ({ ...(d.data() as PickDoc), userId: d.id }));
    awards = computeWeekAwards(picks, games, mode);

    const scoringWeekScores = memberScoresOnSlate(members, picks, games, {
      allowLatePicks: !isRollingLock(week?.pickLockMode) && rules.allowLatePicks === true,
      latePickPenaltyWins: rules.latePickPenaltyWins,
      deadline,
      pickMode: mode,
    });

    const bowlTotalsByMember = isBowl
      ? await bowlLeaderboardTotalsInTransaction(
          tx,
          groupRef,
          groupWeeks,
          members,
          rules,
          mode,
          weekId,
          scoringWeekScores
        )
      : null;

    const weeklyEntries = [];
    for (const member of members) {
      const scored = scoringWeekScores.get(member.id) ?? { wins: 0, losses: 0 };
      let seasonWins = member.seasonWins ?? 0;
      let seasonLosses = member.seasonLosses ?? 0;
      let bowlWins = member.bowlWins ?? 0;
      let bowlLosses = member.bowlLosses ?? 0;
      if (isBowl) {
        const bowl = bowlTotalsByMember?.get(member.id) ?? { wins: 0, losses: 0 };
        bowlWins = bowl.wins;
        bowlLosses = bowl.losses;
        if (bowlTowardSeason) {
          seasonWins += scored.wins;
          seasonLosses += scored.losses;
        }
      } else {
        seasonWins += scored.wins;
        seasonLosses += scored.losses;
      }
      tx.update(membersCol.doc(member.id), { seasonWins, seasonLosses, bowlWins, bowlLosses });
      weeklyEntries.push({
        id: member.id,
        displayName: member.displayName,
        avatarColorHex: member.avatarColorHex ?? "#DC2626",
        weeklyWins: scored.wins,
        weeklyLosses: scored.losses,
        seasonWins,
        seasonLosses,
      });
    }

    const ranked = rankEntries(weeklyEntries);
    tx.set(standingsRef, {
      groupId,
      weekNumber,
      entries: ranked,
      updatedAt: FieldValue.serverTimestamp(),
    });
    const weekUpdate: Record<string, unknown> = {
      status: "scored",
      awards,
      scoredAt: FieldValue.serverTimestamp(),
    };
    if (isBowl) {
      weekUpdate[COUNTS_TOWARD_SEASON_AT_SCORE] = countsTowardSeasonStandingsAtScoreForNewlyScoredWeek(
        rules,
        weekId,
        week,
        groupWeeks
      );
    }
    tx.update(weekRef, weekUpdate);
  });

  if (skipped) {
    logger.info(`Skipped scoring week ${weekId} for group ${groupId} — already scored or not active`);
    return;
  }
  logger.info(`Scored week ${weekId} for group ${groupId}`, awards);
}

/** Auto-close seasons after the CFP championship — daily noon ET in February (idempotent). */
export const autoCloseSeasons = onSchedule(
  { schedule: AUTO_CLOSE_SEASONS_SCHEDULE, timeZone: "America/New_York" },
  async () => {
  const now = new Date();
  if (!isAutoCloseSeasonsRunMonth(now)) return;
  const year = seasonYearToArchive(now);
  const groups = await db.collection("groups").get();
  for (const groupDoc of groups.docs) {
    const weeksSnap = await groupDoc.ref.collection("weeks").get();
  if (
    groupShouldSkipAutoClose(
      weeksSnap.docs.map((d) => ({ id: d.id, data: d.data() as Record<string, unknown> }))
    )
  ) {
    logger.info(`Skipping autoCloseSeasons for group ${groupDoc.id} — bowl week still open`);
    continue;
  }
    const existing = await groupDoc.ref.collection("seasons").doc(String(year)).get();
    if (existing.exists) continue;

    const membersSnap = await groupDoc.ref.collection("members").get();
    const members = membersSnap.docs.map((d) => ({ id: d.id, ...d.data() } as MemberDoc));
    if (members.length === 0) continue;

    // Champion / archive rank is most season wins, then earlier join, then name — not batting average.
    const sorted = [...members].sort((a, b) => {
      if ((b.seasonWins ?? 0) !== (a.seasonWins ?? 0)) {
        return (b.seasonWins ?? 0) - (a.seasonWins ?? 0);
      }
      const aJoin = toMillis(a.joinedAt) ?? Number.POSITIVE_INFINITY;
      const bJoin = toMillis(b.joinedAt) ?? Number.POSITIVE_INFINITY;
      if (aJoin !== bJoin) return aJoin - bJoin;
      return (a.displayName ?? "").localeCompare(b.displayName ?? "");
    });
    const champion = sorted[0];
    const finalStandings = sorted.map((m, index) => ({
      id: m.id,
      displayName: m.displayName,
      avatarColorHex: m.avatarColorHex ?? "#DC2626",
      seasonWins: m.seasonWins ?? 0,
      seasonLosses: m.seasonLosses ?? 0,
      rank: index + 1,
    }));

    const weeks = await groupDoc.ref.collection("weeks").where("seasonYear", "==", year).get();
    const batch = db.batch();
    batch.set(groupDoc.ref.collection("seasons").doc(String(year)), {
      id: String(year),
      seasonYear: year,
      groupId: groupDoc.id,
      championUserId: champion?.id ?? null,
      championDisplayName: champion?.displayName ?? null,
      finalStandings,
      weekCount: weeks.size,
      closedAt: FieldValue.serverTimestamp(),
    });

    for (const member of members) {
      const finish = finalStandings.find((s) => s.id === member.id)?.rank ?? finalStandings.length;
      const wonTitle = champion?.id === member.id;
      const careerRef = groupDoc.ref.collection("career").doc(member.id);
      const careerSnap = await careerRef.get();
      const career = careerSnap.data() ?? {};
      batch.set(careerRef, {
        id: member.id,
        displayName: member.displayName,
        avatarColorHex: member.avatarColorHex ?? "#DC2626",
        titles: (career.titles ?? 0) + (wonTitle ? 1 : 0),
        seasonWins: (career.seasonWins ?? 0) + (member.seasonWins ?? 0),
        seasonLosses: (career.seasonLosses ?? 0) + (member.seasonLosses ?? 0),
        seasonsPlayed: (career.seasonsPlayed ?? 0) + 1,
        bestFinish:
          career.bestFinish == null ? finish : Math.min(career.bestFinish as number, finish),
        updatedAt: FieldValue.serverTimestamp(),
      });
      batch.update(groupDoc.ref.collection("members").doc(member.id), {
        seasonWins: 0,
        seasonLosses: 0,
      });
    }

    await batch.commit();
    const memberIds = (groupDoc.data().memberIds as string[]) ?? [];
    await sendToUsers(
      memberIds,
      `${year} season closed`,
      champion
        ? `${champion.displayName} is your ${year} champion.`
        : `Season ${year} is archived.`,
      "season_closed",
      { groupId: groupDoc.id, seasonYear: String(year) }
    );
  }
  }
);

/** Keep public league index in sync when isPublic flips. */
export const syncPublicLeagueIndex = onDocumentUpdated("groups/{groupId}", async (event) => {
  const change = event.data;
  if (!change) return;
  const before = change.before.data();
  const after = change.after.data();
  if (!before || !after) return;
  const groupId = event.params.groupId;
  await revertBowlStandingsToggleIfLocked(db, groupId, before, after, change.after.ref);
  const beforePickMode = (before.rules as { pickMode?: unknown } | undefined)?.pickMode;
  const afterPickMode = (after.rules as { pickMode?: unknown } | undefined)?.pickMode;
  // Old iOS clients replace the whole `rules` map and would drop pickMode.
  if (
    (beforePickMode === "straightUp" || beforePickMode === "ats") &&
    afterPickMode == null
  ) {
    await change.after.ref.update({ "rules.pickMode": beforePickMode });
  }
  const indexRef = db.collection("publicLeagues").doc(groupId);
  if (after.isPublic === true) {
    await indexRef.set({
      groupId,
      name: after.name,
      inviteCode: after.inviteCode,
      memberCount: (after.memberIds as string[] | undefined)?.length ?? 0,
      updatedAt: FieldValue.serverTimestamp(),
    });
  } else if (before.isPublic === true && after.isPublic !== true) {
    await indexRef.delete();
  }
});

export const onPublicLeagueCreated = onDocumentCreated("groups/{groupId}", async (event) => {
  const data = event.data?.data();
  if (!data?.isPublic) return;
  await db
    .collection("publicLeagues")
    .doc(event.params.groupId)
    .set({
      groupId: event.params.groupId,
      name: data.name,
      inviteCode: data.inviteCode,
      memberCount: (data.memberIds as string[] | undefined)?.length ?? 0,
      updatedAt: FieldValue.serverTimestamp(),
    });
});
