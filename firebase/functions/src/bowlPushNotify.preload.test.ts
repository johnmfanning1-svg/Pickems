import { describe, expect, it } from "vitest";
import {
  bowlPushWeeksForStatuses,
  collectPendingPlayoffGameIds,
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