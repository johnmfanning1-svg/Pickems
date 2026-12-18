/**
 * Bowl Bonanza leaderboard reads `groups/{gid}/members/{uid}.bowlWins` / `bowlLosses`.
 * Those fields were only stamped when a bowl week fully scored, while This Week
 * refreshes live partial W–L in `standings/current`. Recompute bowl totals from
 * scored bowl weeks plus an optional in-progress bowl week.
 */

import type { DocumentData, DocumentReference, Firestore, Transaction } from "firebase-admin/firestore";
import { isBowlWeekId } from "./bowlWeek";
import { isRollingLock } from "./rollingLock";
import {
  applyLatePickPenalty,
  resolveWeekPickMode,
  scorePicks,
  type MemberDoc,
  type PickDoc,
  type PickMode,
  type SlateGameDoc,
} from "./scoring";
import { accumulateMemberTotals, type MemberScore } from "./memberSeasonTotals";

export type BowlWeekScoreBundle = {
  weekId: string;
  status: unknown;
  memberScores: Map<string, MemberScore>;
};

export function memberScoresOnSlate(
  members: MemberDoc[],
  picks: PickDoc[],
  games: SlateGameDoc[],
  options: {
    allowLatePicks: boolean;
    latePickPenaltyWins?: number;
    deadline: unknown;
    pickMode: PickMode;
  }
): Map<string, MemberScore> {
  const out = new Map<string, MemberScore>();
  for (const member of members) {
    const pick = picks.find((p) => p.userId === member.id);
    const scored = applyLatePickPenalty(
      scorePicks(pick?.picks ?? {}, games, pick?.confidenceGameId, { pickMode: options.pickMode }),
      {
        allowLatePicks: options.allowLatePicks,
        latePickPenaltyWins: options.latePickPenaltyWins,
        submittedAt: pick?.submittedAt,
        deadline: options.deadline,
      }
    );
    out.set(member.id, { wins: scored.wins, losses: scored.losses });
  }
  return out;
}

/** Pure merge: scored bowl weeks + optional live in-progress week scores. */
export function mergeBowlLeaderboardTotals(bundles: BowlWeekScoreBundle[]): Map<string, MemberScore> {
  const scoreByWeek = new Map<string, Map<string, MemberScore>>();
  const weekInputs: { weekId: string }[] = [];
  for (const bundle of bundles) {
    if (!isBowlWeekId(bundle.weekId)) continue;
  // Include scored weeks and in-progress weeks that supplied live scores.
    const scored = bundle.status === "scored";
    const inProgress = bundle.status === "picking" || bundle.status === "locked";
    if (!scored && !inProgress) continue;
    scoreByWeek.set(bundle.weekId, bundle.memberScores);
    weekInputs.push({ weekId: bundle.weekId });
  }
  const { bowl } = accumulateMemberTotals({ bowlSeason: {} }, weekInputs, scoreByWeek);
  return bowl;
}

type WeekDoc = { id: string; data: DocumentData };

type RulesForLatePick = {
  allowLatePicks?: boolean;
  latePickPenaltyWins?: number;
  pickMode?: unknown;
};

async function scoredBowlBundlesFromDb(
  loadWeek: (weekId: string) => Promise<{
    games: SlateGameDoc[];
    picks: PickDoc[];
    weekData: DocumentData;
  }>,
  groupWeeks: WeekDoc[],
  members: MemberDoc[],
  rules: RulesForLatePick,
  defaultPickMode: PickMode,
  opts: {
    liveWeekId: string;
    liveWeekStatus: unknown;
    liveMemberScores: Map<string, MemberScore>;
    /** When scoring, treat this week as scored even before the status write lands. */
    treatWeekAsScoredId?: string;
  }
): Promise<BowlWeekScoreBundle[]> {
  const bundles: BowlWeekScoreBundle[] = [];
  for (const week of groupWeeks) {
    if (!isBowlWeekId(week.id)) continue;
    if (week.id === opts.treatWeekAsScoredId) {
      bundles.push({
        weekId: week.id,
        status: "scored",
        memberScores: opts.liveMemberScores,
      });
      continue;
    }
    const status = week.data.status as unknown;
    if (week.id === opts.liveWeekId && status !== "scored") {
      bundles.push({
        weekId: week.id,
        status: opts.liveWeekStatus,
        memberScores: opts.liveMemberScores,
      });
      continue;
    }
    if (status !== "scored") continue;
    const loaded = await loadWeek(week.id);
    const pickMode = resolveWeekPickMode(loaded.weekData.pickMode, rules.pickMode ?? defaultPickMode);
    const memberScores = memberScoresOnSlate(members, loaded.picks, loaded.games, {
      allowLatePicks: !isRollingLock(loaded.weekData.pickLockMode) && rules.allowLatePicks === true,
      latePickPenaltyWins: rules.latePickPenaltyWins,
      deadline: loaded.weekData.pickDeadline,
      pickMode,
    });
    bundles.push({ weekId: week.id, status: "scored", memberScores });
  }
  return bundles;
}

export async function bowlLeaderboardTotalsForRefresh(
  db: Firestore,
  groupId: string,
  groupWeeks: WeekDoc[],
  members: MemberDoc[],
  rules: RulesForLatePick,
  defaultPickMode: PickMode,
  liveWeekId: string,
  liveWeekStatus: unknown,
  liveMemberScores: Map<string, MemberScore>
): Promise<Map<string, MemberScore>> {
  const groupRef = db.collection("groups").doc(groupId);
  const bundles = await scoredBowlBundlesFromDb(
    async (weekId) => {
      const weekRef = groupRef.collection("weeks").doc(weekId);
      const [gamesSnap, picksSnap, weekSnap] = await Promise.all([
        weekRef.collection("games").get(),
        weekRef.collection("picks").get(),
        weekRef.get(),
      ]);
      return {
        games: gamesSnap.docs.map((d) => d.data() as SlateGameDoc),
        picks: picksSnap.docs.map((d) => ({ ...(d.data() as PickDoc), userId: d.id })),
        weekData: weekSnap.data() ?? {},
      };
    },
    groupWeeks,
    members,
    rules,
    defaultPickMode,
    { liveWeekId, liveWeekStatus, liveMemberScores }
  );
  return mergeBowlLeaderboardTotals(bundles);
}

export async function bowlLeaderboardTotalsInTransaction(
  tx: Transaction,
  groupRef: DocumentReference,
  groupWeeks: WeekDoc[],
  members: MemberDoc[],
  rules: RulesForLatePick,
  defaultPickMode: PickMode,
  scoringWeekId: string,
  scoringWeekScores: Map<string, MemberScore>
): Promise<Map<string, MemberScore>> {
  const bundles = await scoredBowlBundlesFromDb(
    async (weekId) => {
      const weekRef = groupRef.collection("weeks").doc(weekId);
      const [gamesSnap, picksSnap, weekSnap] = await Promise.all([
        tx.get(weekRef.collection("games")),
        tx.get(weekRef.collection("picks")),
        tx.get(weekRef),
      ]);
      return {
        games: gamesSnap.docs.map((d) => d.data() as SlateGameDoc),
        picks: picksSnap.docs.map((d) => ({ ...(d.data() as PickDoc), userId: d.id })),
        weekData: weekSnap.data() ?? {},
      };
    },
    groupWeeks,
    members,
    rules,
    defaultPickMode,
    {
      liveWeekId: scoringWeekId,
      liveWeekStatus: "scored",
      liveMemberScores: scoringWeekScores,
      treatWeekAsScoredId: scoringWeekId,
    }
  );
  return mergeBowlLeaderboardTotals(bundles);
}