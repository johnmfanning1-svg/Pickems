import { describe, expect, it } from "vitest";
import { mergeBowlLeaderboardTotals } from "./bowlLeaderboardTotals";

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