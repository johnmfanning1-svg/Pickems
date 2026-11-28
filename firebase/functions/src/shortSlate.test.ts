import { describe, it, expect } from "vitest";
import {
  cappedSlateSize,
  scaledSelectionsPerMember,
  eligibleGameCountFromEspnEvents,
  isNamedTeam,
  isShortSlateCapActive,
} from "./shortSlate";
import { offersPickAllEligibleSlate } from "./regularSeasonSpecialWeek";
import type { EspnEvent } from "./espn";

describe("shortSlate cap", () => {
  const now = Date.parse("2026-11-28T20:00:00.000Z");

  it("caps configured slate at eligible games", () => {
    expect(cappedSlateSize(20, 10)).toBe(10);
    expect(cappedSlateSize(12, 16)).toBe(12);
    expect(cappedSlateSize(20, null)).toBe(20);
    expect(cappedSlateSize(20, 0)).toBe(20);
  });

  it("detects when the cap is below configured slate", () => {
    expect(isShortSlateCapActive(20, 10)).toBe(true);
    expect(isShortSlateCapActive(20, 20)).toBe(false);
    expect(isShortSlateCapActive(20, null)).toBe(false);
  });

  it("applies eligible count only on scheduler paths for W14/W15", () => {
    expect(offersPickAllEligibleSlate("2026-W14", { weekNumber: 14, seasonType: 2 })).toBe(true);
    expect(offersPickAllEligibleSlate("2026-W5", { weekNumber: 5, seasonType: 2 })).toBe(false);
    const w5Eligible = offersPickAllEligibleSlate("2026-W5", { weekNumber: 5, seasonType: 2 })
      ? eligibleGameCountFromEspnEvents([], 0)
      : null;
    expect(w5Eligible).toBe(null);
    expect(cappedSlateSize(20, w5Eligible)).toBe(20);
    expect(cappedSlateSize(20, 8)).toBe(8);
  });

  it("scales per-member quota on short weeks", () => {
    expect(scaledSelectionsPerMember(3, 10, 4)).toBe(2);
    expect(scaledSelectionsPerMember(3, 20, 4)).toBe(3);
    expect(scaledSelectionsPerMember(3, 1, 4)).toBe(1);
  });

  it("counts only named, upcoming FBS games", () => {
    const events: EspnEvent[] = [
      {
        id: "g1",
        date: new Date(now + 3_600_000).toISOString(),
        competitions: [
          {
            competitors: [
              {
                id: "1",
                homeAway: "home",
                team: { id: "1", displayName: "Alabama", abbreviation: "ALA" },
              },
              {
                id: "2",
                homeAway: "away",
                team: { id: "2", displayName: "Georgia", abbreviation: "UGA" },
              },
            ],
            status: { type: { state: "pre" } },
          },
        ],
      },
      {
        id: "g2",
        date: new Date(now + 7_200_000).toISOString(),
        competitions: [
          {
            competitors: [
              {
                id: "-1",
                homeAway: "home",
                team: { id: "-1", displayName: "TBD", abbreviation: "TBD" },
              },
              {
                id: "3",
                homeAway: "away",
                team: { id: "3", displayName: "Ohio State", abbreviation: "OSU" },
              },
            ],
            status: { type: { state: "pre" } },
          },
        ],
      },
      {
        id: "g3",
        date: new Date(now - 3_600_000).toISOString(),
        competitions: [
          {
            competitors: [
              {
                id: "4",
                homeAway: "home",
                team: { id: "4", displayName: "Army", abbreviation: "ARMY" },
              },
              {
                id: "5",
                homeAway: "away",
                team: { id: "5", displayName: "Navy", abbreviation: "NAVY" },
              },
            ],
            status: { type: { state: "pre" } },
          },
        ],
      },
    ];
    expect(eligibleGameCountFromEspnEvents(events, now)).toBe(1);
    expect(isNamedTeam("-1", "TBD")).toBe(false);
    expect(isNamedTeam("3", "Ohio State")).toBe(true);
  });
});