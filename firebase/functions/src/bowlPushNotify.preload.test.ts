import { describe, expect, it, vi } from "vitest";
import type { Firestore } from "firebase-admin/firestore";
import {
  bowlPushWeeksForStatuses,
  collectPendingPlayoffGameIds,
  patchCachedBowlWeek,
  ensurePicksLoaded,
  processPlayoffPickablePendingNotifications,
  type ActiveBowlWeek,
} from "./bowlPushNotify";

function bowlWeek(status: string, pending: boolean): ActiveBowlWeek {
  return {
    groupId: "g",
    weekId: "2026-BOWL",
    weekRef: {} as never,
    week: { status },
    leagueName: "L",
    memberIds: [],
    games: [{ id: "espn-1", playoffPickableNotifyPending: pending }],
    picksByUserId: new Map(),
    picksLoaded: false,
  };
}

describe("bowlPushWeeksForStatuses", () => {
  it("filters cached bowl weeks by week status", () => {
    const weeks = [bowlWeek("picking", false), bowlWeek("locked", true), bowlWeek("selection", true)];
    expect(bowlPushWeeksForStatuses(weeks, ["picking"]).map((w) => w.week.status)).toEqual([
      "picking",
    ]);
    expect(collectPendingPlayoffGameIds(bowlPushWeeksForStatuses(weeks, ["picking", "locked"]))).toEqual([
      "espn-1",
    ]);
  });
});

describe("patchCachedBowlWeek", () => {
  it("drops a week from picking preload after lock in the same run", () => {
    const cache = new Map<string, ActiveBowlWeek>();
    const row = bowlWeek("picking", true);
    cache.set(`g\0${"2026-BOWL"}`, row);
    patchCachedBowlWeek(cache, "g", "2026-BOWL", { status: "locked" });
    expect(bowlPushWeeksForStatuses(cache.values(), ["picking"])).toHaveLength(0);
    expect(bowlPushWeeksForStatuses(cache.values(), ["picking", "locked"])).toHaveLength(1);
    expect(collectPendingPlayoffGameIds(bowlPushWeeksForStatuses(cache.values(), ["picking", "locked"]))).toEqual([
      "espn-1",
    ]);
  });

  it("drops a week from marker preload after score in the same run", () => {
    const cache = new Map<string, ActiveBowlWeek>();
    const row = bowlWeek("locked", true);
    cache.set(`g\0${"2026-BOWL"}`, row);
    patchCachedBowlWeek(cache, "g", "2026-BOWL", { status: "scored" });
    expect(bowlPushWeeksForStatuses(cache.values(), ["picking", "locked"])).toHaveLength(0);
    expect(collectPendingPlayoffGameIds(bowlPushWeeksForStatuses(cache.values(), ["picking", "locked"]))).toEqual(
      []
    );
  });
});

describe("processPlayoffPickablePendingNotifications preload", () => {
  it("does not load picks when no pending markers or extra ids", async () => {
    const loadPicks = vi.fn();
    const db = {} as Firestore;
    const picking = bowlWeek("picking", false);
    await processPlayoffPickablePendingNotifications(db, Date.now(), [], {
      markerWeeks: [picking],
      pickingWeeks: [picking],
    });
    expect(loadPicks).not.toHaveBeenCalled();
  });

  it("ensurePicksLoaded fetches picks once per cached week", async () => {
    let pickGets = 0;
    const picking = bowlWeek("picking", false);
    picking.weekRef = {
      collection: (name: string) => {
        expect(name).toBe("picks");
        return {
          get: async () => {
            pickGets += 1;
            return { docs: [], empty: true };
          },
        };
      },
    } as never;
  await ensurePicksLoaded([picking]);
  expect(pickGets).toBe(1);
  expect(picking.picksLoaded).toBe(true);
  });
});