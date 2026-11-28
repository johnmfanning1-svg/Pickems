/** Keep in sync with iOS `CFBRegularSeasonSpecialWeek`. */

import { parsePickemsWeekId } from "./cfbWeekCalendar";
import { isBowlWeekId } from "./bowlWeek";

export const CONFERENCE_CHAMPIONSHIP_WEEK_NUMBER = 14;
export const ARMY_NAVY_WEEK_NUMBER = 15;
export const PICK_ALL_ELIGIBLE_SLATE_SOURCE = "eligibleScoreboard";

export function specialUserFacingWeekName(
  weekNumber: unknown,
  seasonType: unknown
): string | null {
  const type = typeof seasonType === "number" ? seasonType : 2;
  if (type !== 2) return null;
  const n =
    typeof weekNumber === "number" && Number.isFinite(weekNumber)
      ? Math.trunc(weekNumber)
      : null;
  if (n == null) return null;
  if (n === CONFERENCE_CHAMPIONSHIP_WEEK_NUMBER) return "Conference Championships";
  if (n === ARMY_NAVY_WEEK_NUMBER) return "Army vs Navy";
  return null;
}

export function isRegularSeasonWeekDoc(
  weekId: string,
  week: { seasonType?: unknown }
): boolean {
  if (isBowlWeekId(weekId)) return false;
  const parsed = parsePickemsWeekId(weekId);
  if (!parsed?.weekNumber) return false;
  const seasonType = typeof week.seasonType === "number" ? week.seasonType : 2;
  return seasonType === 2;
}

export function isConferenceChampionshipWeek(
  weekId: string,
  week: { weekNumber?: unknown; seasonType?: unknown }
): boolean {
  if (!isRegularSeasonWeekDoc(weekId, week)) return false;
  const n =
    typeof week.weekNumber === "number" && Number.isFinite(week.weekNumber)
      ? Math.trunc(week.weekNumber)
      : parsePickemsWeekId(weekId)?.weekNumber;
  return n === CONFERENCE_CHAMPIONSHIP_WEEK_NUMBER;
}

export function isArmyNavyWeek(
  weekId: string,
  week: { weekNumber?: unknown; seasonType?: unknown }
): boolean {
  if (!isRegularSeasonWeekDoc(weekId, week)) return false;
  const n =
    typeof week.weekNumber === "number" && Number.isFinite(week.weekNumber)
      ? Math.trunc(week.weekNumber)
      : parsePickemsWeekId(weekId)?.weekNumber;
  return n === ARMY_NAVY_WEEK_NUMBER;
}

export function offersPickAllEligibleSlate(weekId: string, week: { weekNumber?: unknown; seasonType?: unknown }): boolean {
  return isConferenceChampionshipWeek(weekId, week) || isArmyNavyWeek(weekId, week);
}

export function defaultsToPickAllEligibleSlate(weekId: string, week: { weekNumber?: unknown; seasonType?: unknown }): boolean {
  return isArmyNavyWeek(weekId, week);
}

export function userFacingWeekLabelWithSpecials(
  weekId: string | undefined,
  weekNumber: unknown,
  seasonType?: unknown
): string {
  const special = specialUserFacingWeekName(weekNumber, seasonType);
  if (special) return special;
  if (weekId && isBowlWeekId(weekId)) {
    return "Bowl Bonanza";
  }
  const n =
    typeof weekNumber === "number" && Number.isFinite(weekNumber)
      ? Math.trunc(weekNumber)
      : null;
  if (n == null || n <= 0) return "This week";
  return `Week ${n}`;
}