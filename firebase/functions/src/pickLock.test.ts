import { describe, it, expect } from "vitest";
import { Timestamp } from "firebase-admin/firestore";
import {
  resolvedPickLockMode,
  isRollingLock,
  kickoffMillis,
  lockSnapshotFromGames,
  effectiveWeekLockMillis,
  gameIsLocked,
  lastKickoffMillis,
  revealedPicksForGame,
  selectionWeekReadyToOpen,
  firstKickoffMillis,
  pickemsOpenSkipReason,
} from "./pickLock";

describe("pickLock helpers", () => {
  it("treats missing and custom as firstKickoff", () => {
    expect(resolvedPickLockMode(undefined)).toBe("firstKickoff");
    expect(resolvedPickLockMode("custom")).toBe("firstKickoff");
    expect(resolvedPickLockMode("rolling")).toBe("rolling");
    expect(isRollingLock("rolling")).toBe(true);
    expect(isRollingLock("firstKickoff")).toBe(false);
  });

  it("snapshots first kickoff as both deadlines in firstKickoff mode", () => {
    const first = new Date("2026-09-05T19:00:00Z");
    const last = new Date("2026-09-07T19:00:00Z");
    const snap = lockSnapshotFromGames(
      [
        { id: "thu", kickoff: first },
        { id: "sun", kickoff: last },
      ],
      "firstKickoff"
    );
    expect(snap.pickLockMode).toBe("firstKickoff");
    expect((snap.pickDeadline as Timestamp).toMillis()).toBe(first.getTime());
    expect((snap.weekLockAt as Timestamp).toMillis()).toBe(first.getTime());
    expect(snap.gameIds).toEqual(["thu", "sun"]);
  });

  it("bowl full slate keeps 20 gameIds but weekLockAt spans entire catalog", () => {
    const base = Date.parse("2026-12-13T17:00:00Z");
    const games = Array.from({ length: 25 }, (_, index) => ({
      id: `g${index}`,
      kickoff: new Date(base + index * 86_400_000),
    }));
    const snap = lockSnapshotFromGames(games, "firstKickoff", { bowlFullSlate: true });
    expect(snap.bowlFullSlate).toBe(true);
    expect(snap.slateSource).toBe("bowlCatalog");
    expect((snap.gameIds as string[]).length).toBe(20);
    const weekLock = (snap.weekLockAt as Timestamp).toMillis();
    const lastGame = games[games.length - 1].kickoff as Date;
    expect(weekLock).toBe(lastGame.getTime());
  });

  it("snapshots last kickoff as weekLockAt in rolling mode", () => {
    const first = new Date("2026-09-05T19:00:00Z");
    const last = new Date("2026-09-07T19:00:00Z");
    const snap = lockSnapshotFromGames(
      [
        { id: "thu", kickoff: first },
        { id: "sun", kickoff: last },
      ],
      "rolling"
    );
    expect(snap.pickLockMode).toBe("rolling");
    expect((snap.pickDeadline as Timestamp).toMillis()).toBe(first.getTime());
    expect((snap.weekLockAt as Timestamp).toMillis()).toBe(last.getTime());
  });

  it("uses remainingLockAt to pull the week lock forward", () => {
    expect(
      effectiveWeekLockMillis({
        pickLockMode: "rolling",
        weekLockAt: 2_000,
        remainingLockAt: 1_500,
      })
    ).toBe(1_500);
  });

  it("locks on the UTC instant, so an Eastern offset and Zulu for the same moment agree", () => {
    const zulu = Date.parse("2026-11-01T05:30:00Z");
    const eastern = Date.parse("2026-11-01T01:30:00-04:00");
    expect(eastern).toBe(zulu);
    const week = { pickLockMode: "rolling" as const, gameKickoffs: { g: zulu } };
    expect(gameIsLocked(week, "g", eastern, zulu)).toBe(true);
    expect(gameIsLocked(week, "g", eastern, zulu - 1)).toBe(false);
  });

  it("ignores an ISO string kickoff instead of treating it as now", () => {
    expect(kickoffMillis("2026-09-05T19:00:00Z")).toBeNull();
    const week = { pickLockMode: "rolling" as const, gameKickoffs: {} };
    expect(
      gameIsLocked(week, "g", "2026-09-05T19:00:00Z", Date.parse("2026-09-06T00:00:00Z"))
    ).toBe(false);
  });

  it("locks rolling games at kickoff and firstKickoff games at pickDeadline", () => {
    const week = {
      pickLockMode: "rolling",
      gameKickoffs: { thu: 1_000, sun: 3_000 },
    };
    expect(gameIsLocked(week, "thu", 1_000, 1_000)).toBe(true);
    expect(gameIsLocked(week, "sun", 3_000, 1_000)).toBe(false);

    const slate = { pickLockMode: "firstKickoff", pickDeadline: 1_000 };
    expect(gameIsLocked(slate, "sun", 3_000, 1_500)).toBe(true);
    expect(gameIsLocked(slate, "sun", 3_000, 500)).toBe(false);
  });

  it("returns the latest kickoff among games", () => {
    expect(
      lastKickoffMillis([{ kickoff: 1_000 }, { kickoff: 4_000 }, { kickoff: 2_000 }])
    ).toBe(4_000);
  });

  it("copies only the locked game's picks into the public projection", () => {
    const payload = revealedPicksForGame("thu", [
      { id: "alice", picks: { thu: "home", sun: "away" }, confidenceGameId: "thu" },
      { id: "bob", picks: { thu: "away", sun: "home" } },
      { id: "carol", picks: { sun: "home" } },
    ]);
    expect(payload.picks).toEqual({ alice: "home", bob: "away" });
    expect(payload.confidenceUserIds).toEqual(["alice"]);
  });

  it("does not lock a firstKickoff week at the last kickoff", () => {
    expect(
      effectiveWeekLockMillis({
        pickLockMode: "firstKickoff",
        pickDeadline: 1_000,
        weekLockAt: 1_000,
      })
    ).toBe(1_000);
    expect(
      effectiveWeekLockMillis({
        pickLockMode: "rolling",
        weekLockAt: 4_000,
      })
    ).toBe(4_000);
  });

  it("opens pickems after the selection deadline when a game has a kickoff", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 2_000,
        selectionDeadlineMs: 1_000,
        selectionMode: "member",
        memberIds: ["a", "b"],
        nominationCounts: { a: 1 },
        selectionsPerMember: 1,
        gameCount: 1,
        slateSize: 2,
      })
    ).toBe(true);
  });

  it("opens pickems when every selection is in before the deadline", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 1_000,
        selectionDeadlineMs: 5_000,
        selectionMode: "member",
        memberIds: ["a", "b"],
        nominationCounts: { a: 1, b: 1 },
        selectionsPerMember: 1,
        gameCount: 2,
        slateSize: 2,
      })
    ).toBe(true);
  });

  it("does not treat a passed selection deadline as ready when no game has a kickoff", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 2_000,
        selectionDeadlineMs: 1_000,
        selectionMode: "member",
        memberIds: ["a"],
        nominationCounts: { a: 1 },
        selectionsPerMember: 1,
        gameCount: 0,
        slateSize: 1,
      })
    ).toBe(false);
  });

  it("keeps pickems closed while selections are still open", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 1_000,
        selectionDeadlineMs: 5_000,
        selectionMode: "member",
        memberIds: ["a", "b"],
        nominationCounts: { a: 1 },
        selectionsPerMember: 1,
        gameCount: 1,
        slateSize: 2,
      })
    ).toBe(false);
  });

  it("opens commissioner week when capped eligible games are filled", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 1_000,
        selectionDeadlineMs: 5_000,
        selectionMode: "commissioner",
        memberIds: [],
        nominationCounts: {},
        selectionsPerMember: 1,
        gameCount: 10,
        slateSize: 20,
        eligibleGameCount: 10,
      })
    ).toBe(true);
    expect(
      selectionWeekReadyToOpen({
        nowMs: 1_000,
        selectionDeadlineMs: 5_000,
        selectionMode: "commissioner",
        memberIds: [],
        nominationCounts: {},
        selectionsPerMember: 1,
        gameCount: 9,
        slateSize: 20,
        eligibleGameCount: 10,
      })
    ).toBe(false);
  });

  it("opens pick-all week when eligible games are materialized", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 1_000,
        selectionDeadlineMs: null,
        selectionMode: "member",
        memberIds: ["a", "b"],
        nominationCounts: {},
        selectionsPerMember: 3,
        gameCount: 10,
        slateSize: 20,
        eligibleGameCount: 10,
        pickAllEligibleSlate: true,
      })
    ).toBe(true);
  });

  it("opens member week when every scaled nomination is in on a 10-game slate", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 1_000,
        selectionDeadlineMs: 5_000,
        selectionMode: "member",
        memberIds: ["a", "b", "c", "d"],
        nominationCounts: { a: 2, b: 2, c: 2, d: 2 },
        selectionsPerMember: 3,
        gameCount: 8,
        slateSize: 20,
        eligibleGameCount: 10,
      })
    ).toBe(true);
  });

  it("does not open member week from low eligible count when cap is not in effect (normal week)", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 1_000,
        selectionDeadlineMs: 5_000,
        selectionMode: "member",
        memberIds: ["a", "b"],
        nominationCounts: { a: 1, b: 1 },
        selectionsPerMember: 3,
        gameCount: 8,
        slateSize: 20,
        eligibleGameCount: null,
      })
    ).toBe(false);
  });

  it("does not open member week from slate fill alone when short-slate cap is inactive", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 1_000,
        selectionDeadlineMs: 5_000,
        selectionMode: "member",
        memberIds: ["a", "b"],
        nominationCounts: { a: 1, b: 1 },
        selectionsPerMember: 3,
        gameCount: 15,
        slateSize: 20,
        eligibleGameCount: 20,
      })
    ).toBe(false);
  });

  it("opens member short-slate week when capped slate is full", () => {
    expect(
      selectionWeekReadyToOpen({
        nowMs: 1_000,
        selectionDeadlineMs: 5_000,
        selectionMode: "member",
        memberIds: ["a", "b"],
        nominationCounts: { a: 1, b: 1 },
        selectionsPerMember: 3,
        gameCount: 10,
        slateSize: 20,
        eligibleGameCount: 10,
      })
    ).toBe(true);
  });
});

describe("pickemsOpenSkipReason (never open a started slate)", () => {
  const now = Date.parse("2026-09-30T20:37:00Z");
  const hour = 60 * 60 * 1000;

  it("skips a stale week whose kickoffs are all in the past", () => {
    // Shape of the 2026-09-30 incident: Selections all in, no Selection
    // deadline, slate kicked off Sep 2026 weeks earlier.
    const games = [
      { kickoff: Timestamp.fromDate(new Date("2026-09-12T16:00:00Z")) },
      { kickoff: Timestamp.fromDate(new Date("2026-09-12T19:30:00Z")) },
    ];
    expect(
      selectionWeekReadyToOpen({
        nowMs: now,
        selectionDeadlineMs: null,
        selectionMode: "member",
        memberIds: ["a"],
        nominationCounts: { a: 3 },
        selectionsPerMember: 3,
        gameCount: games.length,
        slateSize: 3,
      })
    ).toBe(true);
    expect(pickemsOpenSkipReason(games, now)).toBe("first_kickoff_passed");
  });

  it("skips a week whose first kickoff is exactly now", () => {
    expect(pickemsOpenSkipReason([{ kickoff: now }], now)).toBe("first_kickoff_passed");
  });

  it("opens a future week", () => {
    const games = [
      { kickoff: new Date(now + 2 * hour) },
      { kickoff: Timestamp.fromMillis(now + 50 * hour) },
    ];
    expect(pickemsOpenSkipReason(games, now)).toBeNull();
  });

  it("decides a mixed slate by its first kickoff, so a started slate is skipped", () => {
    const games = [
      { kickoff: new Date(now + 48 * hour) },
      { kickoff: new Date(now - 1 * hour) },
      { kickoff: new Date(now + 3 * hour) },
    ];
    expect(firstKickoffMillis(games)).toBe(now - hour);
    expect(pickemsOpenSkipReason(games, now)).toBe("first_kickoff_passed");
  });

  it("futureKickoffsOnly allows open when upcoming games remain on a mixed slate", () => {
    const games = [
      { kickoff: new Date(now + 48 * hour) },
      { kickoff: new Date(now - 1 * hour) },
      { kickoff: new Date(now + 3 * hour) },
    ];
    expect(pickemsOpenSkipReason(games, now, { futureKickoffsOnly: true })).toBeNull();
  });

  it("skips weeks with no games or no resolvable kickoff", () => {
    expect(pickemsOpenSkipReason([], now)).toBe("no_kickoffs");
    expect(pickemsOpenSkipReason([{ kickoff: undefined }, { kickoff: "soon" }], now)).toBe(
      "no_kickoffs"
    );
  });

  it("ignores unresolvable kickoffs when another game has one", () => {
    expect(
      pickemsOpenSkipReason([{ kickoff: null }, { kickoff: new Date(now + hour) }], now)
    ).toBeNull();
  });
});
