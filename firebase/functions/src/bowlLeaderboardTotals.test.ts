import { describe, expect, it } from "vitest";
import {
  mergeBowlLeaderboardTotals,
  scoredBowlBundlesFromDb,
  weekCountsForBowlLeaderboard,
} from "./bowlLeaderboardTotals";
import type { MemberDoc } from "./scoring";

describe("weekCountsForBowlLeaderboard", () => {
  it("matches scoreWeek bowl gate (id or seasonType)", () => {
    expect(weekCountsForBowlLeaderboard("2026-BOWL", {})).toBe(true);
    expect(weekCountsForBowlLeaderboard("2026-W15", { seasonType: 3 })).toBe(true);
    expect(weekCountsForBowlLeaderboard("2026-W15", { seasonType: 2 })).toBe(false);
  });
});

describe("mergeBowlLeaderboardTotals", () => {
  it("sums live in-progress Mode B bowl week finals", () => {
    const live = new Map([
      ["u1", { wins: 2, losses: 1 }],
      ["u2", { wins: 0, losses: 3 }],
    ]);
    const totals = mergeBowlLeaderboardTotals([
      { weekId: "2026-BOWL", status: "picking", memberScores: live },
    ]);
    expect(totals.get("u1")).toEqual({ wins: 2, losses: 1 });
    expect(totals.get("u2")).toEqual({ wins: 0, losses: 3 });
  });

  it("adds scored BOWL1 to live BOWL2 for Mode A", () => {
    const bowl1 = new Map([["u1", { wins: 3, losses: 1 }]]);
    const bowl2Live = new Map([["u1", { wins: 1, losses: 0 }]]);
    const totals = mergeBowlLeaderboardTotals([
      { weekId: "2026-BOWL1", status: "scored", memberScores: bowl1 },
      { weekId: "2026-BOWL2", status: "locked", memberScores: bowl2Live },
    ]);
    expect(totals.get("u1")).toEqual({ wins: 4, losses: 1 });
  });

  it("includes legacy bowl slate keyed by seasonType only", () => {
    const totals = mergeBowlLeaderboardTotals([
      {
        weekId: "2026-LEGACY-BOWLS",
        status: "scored",
        seasonType: 3,
        memberScores: new Map([["u1", { wins: 2, losses: 1 }]]),
      },
    ]);
    expect(totals.get("u1")).toEqual({ wins: 2, losses: 1 });
  });

  it("ignores non-bowl week ids", () => {
    const totals = mergeBowlLeaderboardTotals([
      {
        weekId: "2026-W15",
        status: "scored",
        memberScores: new Map([["u1", { wins: 9, losses: 0 }]]),
      },
    ]);
    expect(totals.size).toBe(0);
  });
});

describe("scoredBowlBundlesFromDb", () => {
  const members: MemberDoc[] = [
    {
      id: "u1",
      displayName: "Alex",
      avatarColorHex: "#000",
      seasonWins: 0,
      seasonLosses: 0,
    },
  ];

  it("loads an already-scored live week from storage, not the live map", async () => {
    const loads: string[] = [];
    const bundles = await scoredBowlBundlesFromDb(
      async (weekId) => {
        loads.push(weekId);
        return {
          games: [
            {
              id: "g1",
              espnEventId: "1",
              homeTeamId: "h",
              awayTeamId: "a",
              spread: 0,
              spreadTeamId: "h",
              status: "final",
              homeScore: 10,
              awayScore: 7,
            },
          ],
          picks: [{ userId: "u1", displayName: "Alex", picks: { g1: "h" } }],
          weekData: {},
        };
      },
      [{ id: "2026-BOWL", data: { status: "scored" } }],
      members,
      {},
      "ats",
      {
        liveWeekId: "2026-BOWL",
        liveWeekStatus: "picking",
        liveMemberScores: new Map([["u1", { wins: 99, losses: 0 }]]),
      }
    );
    expect(loads).toEqual(["2026-BOWL"]);
    const totals = mergeBowlLeaderboardTotals(bundles);
    expect(totals.get("u1")).toEqual({ wins: 1, losses: 0 });
  });

  it("uses treatWeekAsScoredId instead of loading during scoreWeek", async () => {
    const bundles = await scoredBowlBundlesFromDb(
      async () => {
        throw new Error("should not load");
      },
      [{ id: "2026-BOWL", data: { status: "locked" } }],
      members,
      {},
      "ats",
      {
        liveWeekId: "2026-BOWL",
        liveWeekStatus: "scored",
        liveMemberScores: new Map([["u1", { wins: 4, losses: 2 }]]),
        treatWeekAsScoredId: "2026-BOWL",
      }
    );
    expect(mergeBowlLeaderboardTotals(bundles).get("u1")).toEqual({ wins: 4, losses: 2 });
  });

  it("counts only scored prior bowl weeks while another bowl week is live", async () => {
    const bundles = await scoredBowlBundlesFromDb(
      async (weekId) => {
        if (weekId !== "2026-BOWL1") throw new Error(`unexpected load ${weekId}`);
        return {
          games: [],
          picks: [],
          weekData: {},
        };
      },
      [
        { id: "2026-BOWL1", data: { status: "locked" } },
        { id: "2026-BOWL2", data: { status: "picking" } },
      ],
      members,
      {},
      "ats",
      {
        liveWeekId: "2026-BOWL2",
        liveWeekStatus: "picking",
        liveMemberScores: new Map([["u1", { wins: 1, losses: 0 }]]),
      }
    );
    expect(bundles.map((b) => b.weekId)).toEqual(["2026-BOWL2"]);
    expect(mergeBowlLeaderboardTotals(bundles).get("u1")).toEqual({ wins: 1, losses: 0 });
  });
});