import { describe, expect, it } from "vitest";
import { carryLockedPicksFromBefore, rejectedPickIds } from "./spreadLock";
import {
  assertConfidenceChangeAllowed,
  assertLockTransitionAllowed,
  assertPickTeamsValid,
  validateConfidenceGameId,
} from "./bowlMemberPickLogic";

describe("bowlMemberPickLogic", () => {
  const slate = new Set(["g1", "g2"]);

  it("rejects empty and off-slate confidence ids", () => {
    expect(() => validateConfidenceGameId("", slate, true)).toThrow(/cannot be empty/);
    expect(() => validateConfidenceGameId("  ", slate, true)).toThrow(/cannot be empty/);
    expect(() => validateConfidenceGameId("nope", slate, true)).toThrow(/not on the bowl slate/);
    expect(validateConfidenceGameId("g1", slate, true)).toBe("g1");
    expect(validateConfidenceGameId(null, slate, true)).toBeNull();
  });

  it("blocks moving confidence off a kicked-off game", () => {
    const past = Date.now() - 60_000;
    expect(() =>
      assertConfidenceChangeAllowed({
        beforeConfidence: "g1",
        afterConfidence: "g2",
        games: [{ id: "g1", kickoff: past, status: "scheduled" }],
        week: { pickLockMode: "rolling", gameKickoffs: { g1: past } },
        now: Date.now(),
      })
    ).toThrow(/Cannot change confidence off/);
  });

  it("rejects placeholder pick team ids", () => {
    const games = new Map([
      ["g1", { id: "g1", homeTeamId: "h", awayTeamId: "a", homeTeamName: "H", awayTeamName: "A" }],
    ]);
    expect(() => assertPickTeamsValid({ g1: "-2" }, games)).toThrow(/placeholder/);
  });

  it("rejects picks while teamsPending", () => {
    const games = new Map([
      [
        "g1",
        {
          id: "g1",
          homeTeamId: "-2",
          awayTeamId: "a",
          homeTeamName: "TBD",
          awayTeamName: "Away",
          teamsPending: true,
        },
      ],
    ]);
    expect(() => assertPickTeamsValid({ g1: "a" }, games)).toThrow(/until both teams are set/);
  });

  it("rejects picks for a team not on the game", () => {
    const games = new Map([
      ["g1", { id: "g1", homeTeamId: "h", awayTeamId: "a", homeTeamName: "Home", awayTeamName: "Away" }],
    ]);
    expect(() => assertPickTeamsValid({ g1: "wrong" }, games)).toThrow(/must be one of the teams/);
  });

  it("preserves submitted lock when client requests unlock (ceremonial submit)", () => {
    expect(assertLockTransitionAllowed(true, false)).toBe(true);
    expect(assertLockTransitionAllowed(true, true)).toBe(true);
    expect(assertLockTransitionAllowed(false, false)).toBe(false);
    expect(assertLockTransitionAllowed(false, true)).toBe(true);
    expect(assertLockTransitionAllowed(false, undefined)).toBe(false);
    expect(assertLockTransitionAllowed(true, undefined)).toBe(true);
  });

  it("allows unstarted pick changes on a submitted sheet; locked games stay fixed", () => {
    const now = Date.parse("2026-12-20T20:00:00Z");
    const past = now - 60_000;
    const future = now + 60 * 60 * 1000;
    const week = {
      status: "picking",
      pickLockMode: "rolling",
      pickDeadline: past,
      weekLockAt: future,
    };
    const games = [
      { id: "started", kickoff: past, status: "inProgress" as const },
      { id: "future", kickoff: future, status: "scheduled" as const },
    ];
    const before = { started: "homeA", future: "awayB" };
    const clientAfter = { future: "homeB" };

    expect(assertLockTransitionAllowed(true, false)).toBe(true);

    expect(
      rejectedPickIds({
        week,
        games,
        before,
        after: { ...clientAfter, started: "awayA" },
        now,
      })
    ).toEqual(["started"]);

    expect(
      carryLockedPicksFromBefore({
        week,
        games,
        before,
        after: clientAfter,
        now,
      })
    ).toEqual({ started: "homeA", future: "homeB" });
  });
});