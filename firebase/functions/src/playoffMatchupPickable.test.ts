import { describe, expect, it } from "vitest";
import {
  buildPlayoffMatchupPlans,
  leagueTargetsWithoutPick,
  playoffMatchupBecamePickable,
  playoffMatchupPushBody,
} from "./playoffMatchupPickable";

describe("playoffMatchupBecamePickable", () => {
  it("fires when a playoff game goes from teams pending to both set", () => {
    expect(
      playoffMatchupBecamePickable(
        { teamsPending: true, playoffRound: "semifinal" },
        { teamsPending: false, playoffRound: "semifinal" }
      )
    ).toBe(true);
  });

  it("no-ops when teams stay pending or were already set", () => {
    expect(
      playoffMatchupBecamePickable(
        { teamsPending: true, isPlayoff: true },
        { teamsPending: true, isPlayoff: true }
      )
    ).toBe(false);
    expect(
      playoffMatchupBecamePickable(
        { teamsPending: false, isPlayoff: true },
        { teamsPending: false, isPlayoff: true }
      )
    ).toBe(false);
  });

  it("no-ops for non-playoff games and voided slates", () => {
    expect(
      playoffMatchupBecamePickable(
        { teamsPending: true },
        { teamsPending: false, playoffRound: null }
      )
    ).toBe(false);
    expect(
      playoffMatchupBecamePickable(
        { teamsPending: true, isPlayoff: true },
        { teamsPending: false, isPlayoff: true, status: "voided" }
      )
    ).toBe(false);
  });
});

describe("playoff matchup rollup", () => {
  const leagues = [
    {
      groupId: "g-a",
      weekId: "w-bowl",
      leagueName: "Friends",
      memberIds: ["u1", "u2"],
      picksByUserId: new Map([
        ["u1", { g1: "team-a" }],
        ["u2", {}],
      ]),
    },
    {
      groupId: "g-b",
      weekId: "w-bowl",
      leagueName: "Work",
      memberIds: ["u1"],
      picksByUserId: new Map([["u1", {}]]),
    },
  ];

  it("dedupes one plan per user and lists multiple leagues", () => {
    const byUser = new Map<string, ReturnType<typeof leagueTargetsWithoutPick>>();
    for (const userId of ["u1", "u2"]) {
      const targets = leagueTargetsWithoutPick({ gameId: "g1", leagues, userId });
      if (targets.length > 0) byUser.set(userId, targets);
    }
    const plans = buildPlayoffMatchupPlans({
      gameId: "g1",
      matchupLabel: "OSU at TEX",
      byUser,
    });
    expect(plans).toHaveLength(2);
    const u1 = plans.find((p) => p.userId === "u1");
    expect(u1?.leagues).toHaveLength(1);
    expect(u1?.body).toContain("Work");
    const u2 = plans.find((p) => p.userId === "u2");
    expect(u2?.leagues).toHaveLength(1);
    expect(u2?.body).toContain("Friends");
  });

  it("uses neutral copy without trademark names", () => {
    const body = playoffMatchupPushBody("OSU at TEX", ["Alpha", "Beta"]);
    expect(body).toContain("Make your pick");
    expect(body).not.toMatch(/espn|cfp|bowl mania/i);
  });
});