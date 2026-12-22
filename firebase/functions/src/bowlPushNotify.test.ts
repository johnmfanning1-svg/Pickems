import { describe, expect, it, vi, beforeEach } from "vitest";
import { shouldSendDeadlinePush } from "./deadlinePushPrefs";
import {
  collectPendingPlayoffGameIds,
  filterLeaguesByPushPref,
  shouldClearPlayoffPickablePending,
} from "./bowlPushNotify";
import { dedupeDocIdBowlDayBefore } from "./bowlDayBeforeReminder";
import { gamePickableForPlayoffPush } from "./playoffMatchupPickable";
import { Timestamp } from "firebase-admin/firestore";
import type { Firestore } from "firebase-admin/firestore";

describe("bowl push pref gates", () => {
  it("honors pickems deadline opt-out for playoff pickable type", () => {
    expect(shouldSendDeadlinePush({ notifyPickemsDeadlines: false }, "pickems_open")).toBe(false);
    expect(shouldSendDeadlinePush({}, "pickems_open")).toBe(true);
  });

  it("honors pickems deadline opt-out for day-before reminder type", () => {
    expect(shouldSendDeadlinePush({ notifyPickemsDeadlines: false }, "deadline_reminder")).toBe(
      false
    );
    expect(shouldSendDeadlinePush({}, "deadline_reminder")).toBe(true);
  });
});

describe("shouldClearPlayoffPickablePending", () => {
  it("clears when delivery settled or the game is no longer pickable", () => {
    expect(shouldClearPlayoffPickablePending(true, true)).toBe(true);
    expect(shouldClearPlayoffPickablePending(false, false)).toBe(true);
    expect(shouldClearPlayoffPickablePending(false, true)).toBe(false);
  });
});

describe("collectPendingPlayoffGameIds", () => {
  it("finds markers on locked weeks", () => {
    const ids = collectPendingPlayoffGameIds([
      {
        groupId: "g1",
        weekId: "w1",
        weekRef: {} as never,
        week: { status: "locked" },
        leagueName: "A",
        memberIds: [],
        games: [{ id: "espn-9", playoffPickableNotifyPending: true }],
        picksByUserId: new Map(),
      },
    ]);
    expect(ids).toEqual(["espn-9"]);
  });
  it("reads durable pending markers on slate games", () => {
    const ids = collectPendingPlayoffGameIds([
      {
        groupId: "g1",
        weekId: "w1",
        weekRef: {} as never,
        week: {},
        leagueName: "A",
        memberIds: [],
        games: [
          { id: "espn-1", playoffPickableNotifyPending: true },
          { id: "espn-2", playoffPickableNotifyPending: false },
        ],
        picksByUserId: new Map(),
      },
    ]);
    expect(ids).toEqual(["espn-1"]);
  });
});

describe("dedupeDocIdBowlDayBefore", () => {
  it("keys per user league and day", () => {
    expect(dedupeDocIdBowlDayBefore("2026-01-03", "group-a")).toBe(
      "bowlDayBefore_2026-01-03_group-a"
    );
  });
});

describe("gamePickableForPlayoffPush", () => {
  const future = Timestamp.fromMillis(Date.now() + 48 * 3600_000);
  const weekPicking = { status: "picking", pickLockMode: "rolling", pickDeadline: future };
  const weekLocked = { status: "locked", pickLockMode: "rolling", pickDeadline: future };

  it("skips locked weeks and locked games", () => {
    const game = {
      id: "g1",
      isPlayoff: true,
      teamsPending: false,
      kickoff: future,
      status: "scheduled",
    };
    const now = Date.now();
    expect(gamePickableForPlayoffPush(game, weekPicking, now)).toBe(true);
    expect(gamePickableForPlayoffPush(game, weekLocked, now)).toBe(false);
    expect(
      gamePickableForPlayoffPush(
        game,
        {
          status: "picking",
          pickLockMode: "firstKickoff",
          pickDeadline: Timestamp.fromMillis(now - 1000),
        },
        now
      )
    ).toBe(false);
  });
});

describe("filterLeaguesByPushPref", () => {
  beforeEach(() => {
    vi.resetAllMocks();
  });

  it("keeps only leagues where the member has not muted pick reminders", async () => {
    const db = {
      collection: (name: string) => {
        if (name !== "groups") throw new Error("unexpected collection");
        return {
          doc: (groupId: string) => ({
            collection: (sub: string) => {
              if (sub !== "members") throw new Error("unexpected subcollection");
              return {
                doc: () => ({
                  get: async () => ({
                    data: () =>
                      groupId === "muted" ? { notifyPickemsDeadlines: false } : {},
                  }),
                }),
              };
            },
          }),
        };
      },
    } as unknown as Firestore;

    const out = await filterLeaguesByPushPref(
      db,
      "member-1",
      [
        { groupId: "open", weekId: "w", leagueName: "Open" },
        { groupId: "muted", weekId: "w", leagueName: "Muted" },
      ],
      {},
      "pickems_open"
    );
    expect(out.map((l) => l.groupId)).toEqual(["open"]);
  });
});