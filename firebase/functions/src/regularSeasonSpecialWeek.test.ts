import { describe, it, expect } from "vitest";
import {
  specialUserFacingWeekName,
  defaultsToPickAllEligibleSlate,
  offersPickAllEligibleSlate,
  userFacingWeekLabelWithSpecials,
} from "./regularSeasonSpecialWeek";

describe("regularSeasonSpecialWeek", () => {
  it("derives display names from week number", () => {
    expect(specialUserFacingWeekName(14, 2)).toBe("Conference Championships");
    expect(specialUserFacingWeekName(15, 2)).toBe("Army vs Navy");
    expect(specialUserFacingWeekName(7, 2)).toBeNull();
    expect(userFacingWeekLabelWithSpecials("2026-W14", 14, 2)).toBe("Conference Championships");
    expect(userFacingWeekLabelWithSpecials("2026-W15", 15, 2)).toBe("Army vs Navy");
  });

  it("flags pick-all eligible weeks", () => {
    const w14 = { weekNumber: 14, seasonType: 2 };
    const w15 = { weekNumber: 15, seasonType: 2 };
  const w7 = { weekNumber: 7, seasonType: 2 };
    expect(offersPickAllEligibleSlate("2026-W14", w14)).toBe(true);
    expect(offersPickAllEligibleSlate("2026-W15", w15)).toBe(true);
    expect(offersPickAllEligibleSlate("2026-W7", w7)).toBe(false);
    expect(defaultsToPickAllEligibleSlate("2026-W15", w15)).toBe(true);
    expect(defaultsToPickAllEligibleSlate("2026-W14", w14)).toBe(false);
  });
});