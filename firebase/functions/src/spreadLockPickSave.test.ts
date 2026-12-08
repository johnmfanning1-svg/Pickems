import { describe, expect, it } from "vitest";
import { carryLockedPicksFromBefore, rejectedPickIds } from "./spreadLock";

const NOW = Date.parse("2026-10-10T16:00:00Z");
const PAST = NOW - 60_000;
const FUTURE = NOW + 60 * 60 * 1000;

function rollingWeek() {
  return {
    status: "picking",
    pickLockMode: "rolling",
    pickDeadline: PAST,
    weekLockAt: FUTURE,
  };
}

describe("Mode B rolling lock pick save (callable merge)", () => {
  const games = [
    { id: "thu", kickoff: PAST, status: "inProgress" as const },
    { id: "sun", kickoff: FUTURE, status: "scheduled" as const },
  ];
  const week = rollingWeek();
  const before = { thu: "home", sun: "away" };

  it("would drop a locked pick if the callable wrote the client map verbatim (merge replaces picks)", () => {
    const clientAfter = { sun: "home" };
    const buggyFirestoreMerge = { ...clientAfter };
    expect(buggyFirestoreMerge.thu).toBeUndefined();
  });

  it("carries locked picks from the stored doc when the client omits them", () => {
    const clientAfter = { sun: "home" };
    expect(
      carryLockedPicksFromBefore({
        week,
        games,
        before,
        after: clientAfter,
        now: NOW,
      })
    ).toEqual({ thu: "home", sun: "home" });
  });

  it("rejects team changes on locked games in the request", () => {
    expect(
      rejectedPickIds({
        week,
        games,
        before,
        after: { thu: "away", sun: "away" },
        now: NOW,
      })
    ).toEqual(["thu"]);
  });

  it("lets admin override a locked game when the request includes an explicit change", () => {
    const adminAfter = { thu: "away", sun: "home" };
    expect(
      carryLockedPicksFromBefore({
        week,
        games,
        before,
        after: adminAfter,
        now: NOW,
      })
    ).toEqual(adminAfter);
  });

  it("does not invent picks for locked games that had no prior pick", () => {
    expect(
      carryLockedPicksFromBefore({
        week,
        games,
        before: { sun: "away" },
        after: { sun: "home" },
        now: NOW,
      })
    ).toEqual({ sun: "home" });
  });

  it("still drops unlocked omissions so members can clear not-yet-locked games", () => {
    expect(
      carryLockedPicksFromBefore({
        week,
        games,
        before: { thu: "home", sun: "away" },
        after: { thu: "home" },
        now: NOW,
      })
    ).toEqual({ thu: "home" });
  });
});