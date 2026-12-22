import { describe, expect, it } from "vitest";
import {
  MS_PER_HOUR,
  buildBowlDayBeforePlans,
  gameDayKeyEastern,
  gamePickableForDayBefore,
  groupGamesByEasternDay,
  in24hWindowBeforeFirstKickoff,
  memberNeedsDayBeforeReminder,
} from "./bowlDayBeforeReminder";
import { Timestamp } from "firebase-admin/firestore";

describe("bowl day-before window", () => {
  const kickoff = Date.UTC(2026, 0, 1, 0, 30, 0); // Jan 1 2026 00:30 UTC

  it("groups games by Eastern calendar day", () => {
    const kickoffEasternEvening = Date.UTC(2026, 0, 1, 3, 30, 0);
    expect(gameDayKeyEastern(kickoffEasternEvening)).toBe("2025-12-31");
    const key = gameDayKeyEastern(kickoff);
    expect(key).toMatch(/^\d{4}-\d{2}-\d{2}$/);
  });

  it("detects the 24h window before first kickoff", () => {
    const now = kickoff - 24 * MS_PER_HOUR;
    expect(in24hWindowBeforeFirstKickoff(kickoff, now)).toBe(true);
    expect(in24hWindowBeforeFirstKickoff(kickoff, kickoff - 22 * MS_PER_HOUR)).toBe(false);
    expect(in24hWindowBeforeFirstKickoff(kickoff, kickoff - 26 * MS_PER_HOUR)).toBe(false);
  });
});

describe("pickable games for day-before reminders", () => {
  const week = { pickLockMode: "rolling", pickDeadline: Timestamp.fromMillis(Date.now() + 48 * 3600_000) };
  const now = Date.now();

  it("excludes voided, pending, and locked games", () => {
    const futureKick = Timestamp.fromMillis(now + 36 * 3600_000);
    expect(
      gamePickableForDayBefore(
        { id: "g1", kickoff: futureKick, teamsPending: false, status: "scheduled" },
        week,
        now
      )
    ).toBe(true);
    expect(
      gamePickableForDayBefore(
        { id: "g2", kickoff: futureKick, teamsPending: true },
        week,
        now
      )
    ).toBe(false);
    expect(
      gamePickableForDayBefore(
        { id: "g3", kickoff: futureKick, voided: true, status: "voided" },
        week,
        now
      )
    ).toBe(false);
    const lockedWeek = {
      pickLockMode: "firstKickoff",
      pickDeadline: Timestamp.fromMillis(now - 60_000),
    };
    expect(
      gamePickableForDayBefore(
        { id: "g4", kickoff: futureKick, teamsPending: false, status: "scheduled" },
        lockedWeek,
        now
      )
    ).toBe(false);
  });

  it("skips members who already picked any game that day in the league", () => {
    const picks = new Map([["u1", { g1: "tid" }], ["u2", {}]]);
    expect(memberNeedsDayBeforeReminder("u1", ["g1", "g2"], picks)).toBe(false);
    expect(memberNeedsDayBeforeReminder("u2", ["g1", "g2"], picks)).toBe(true);
  });

  it("rolls leagues into one push body per user", () => {
    const byUser = new Map([
      [
        "u1",
        [
          { groupId: "g1", weekId: "w1", leagueName: "Alpha" },
          { groupId: "g2", weekId: "w1", leagueName: "Beta" },
        ],
      ],
    ]);
    const plans = buildBowlDayBeforePlans({ dayKey: "2026-01-01", byUser });
    expect(plans).toHaveLength(1);
    expect(plans[0]?.body).toContain("Alpha");
    expect(plans[0]?.body).toContain("Beta");
    expect(plans[0]?.body).not.toMatch(/tomorrow/i);
  });
});

describe("groupGamesByEasternDay", () => {
  it("only includes pickable future games", () => {
    const now = Date.UTC(2026, 0, 1, 12, 0, 0);
    const games = [
      {
        id: "a",
        kickoff: Timestamp.fromMillis(now + 30 * 3600_000),
        teamsPending: false,
        status: "scheduled",
      },
      {
        id: "b",
        kickoff: Timestamp.fromMillis(now - 3600_000),
        teamsPending: false,
        status: "scheduled",
      },
    ];
    const week = {
      pickLockMode: "firstKickoff",
      pickDeadline: Timestamp.fromMillis(now + 48 * 3600_000),
    };
    const grouped = groupGamesByEasternDay(games, week, now);
    let count = 0;
    for (const bucket of grouped.values()) count += bucket.length;
    expect(count).toBe(1);
  });
});