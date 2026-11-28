import { EspnEvent } from "./espn";

export function isPlaceholderTeamId(teamId: string): boolean {
  const trimmed = teamId.trim();
  return trimmed === "" || trimmed === "-1" || trimmed === "-2";
}

export function isNamedTeam(id: string, name: string): boolean {
  if (isPlaceholderTeamId(id)) return false;
  const trimmed = name.trim();
  if (!trimmed) return false;
  return trimmed.toUpperCase() !== "TBD";
}

export function bothTeamsNamedFromCompetitors(
  home: { id?: string; displayName?: string } | undefined,
  away: { id?: string; displayName?: string } | undefined
): boolean {
  if (!home || !away) return false;
  const homeId = typeof home.id === "string" ? home.id : "";
  const awayId = typeof away.id === "string" ? away.id : "";
  const homeName = typeof home.displayName === "string" ? home.displayName : "";
  const awayName = typeof away.displayName === "string" ? away.displayName : "";
  return isNamedTeam(homeId, homeName) && isNamedTeam(awayId, awayName);
}

export function isEligibleEspnSelectionEvent(event: EspnEvent, nowMs: number): boolean {
  const competition = event.competitions?.[0];
  const competitors = competition?.competitors;
  if (!competitors || competitors.length < 2) return false;
  const home = competitors.find((c) => c.homeAway === "home");
  const away = competitors.find((c) => c.homeAway === "away");
  if (!bothTeamsNamedFromCompetitors(home?.team, away?.team)) return false;
  const kickoff =
    typeof event.date === "string" && event.date.trim()
      ? Date.parse(event.date)
      : Number.NaN;
  if (!Number.isFinite(kickoff) || kickoff <= nowMs) return false;
  const state = competition?.status?.type?.state;
  if (state != null && state !== "pre") return false;
  return true;
}

export function eligibleGameCountFromEspnEvents(events: readonly EspnEvent[], nowMs: number): number {
  let count = 0;
  for (const event of events) {
    if (isEligibleEspnSelectionEvent(event, nowMs)) count += 1;
  }
  return count;
}

export function cappedSlateSize(configured: number, eligibleGameCount: number | null | undefined): number {
  const base = Math.max(Number(configured) || 1, 1);
  if (eligibleGameCount == null || !Number.isFinite(eligibleGameCount) || eligibleGameCount <= 0) {
    return base;
  }
  return Math.min(base, Math.trunc(eligibleGameCount));
}

/** True when the ESPN board caps an otherwise larger configured slate (short-slate weeks). */
export function isShortSlateCapActive(
  configuredSlate: unknown,
  eligibleGameCount: number | null | undefined
): boolean {
  const configured = Math.max(Number(configuredSlate) || 1, 1);
  if (eligibleGameCount == null || !Number.isFinite(eligibleGameCount) || eligibleGameCount <= 0) {
    return false;
  }
  return cappedSlateSize(configured, eligibleGameCount) < configured;
}

export function scaledSelectionsPerMember(
  selectionsPerMember: number,
  cappedSlate: number,
  memberCount: number
): number {
  const per = Math.max(Number(selectionsPerMember) || 1, 1);
  const members = Math.max(Number(memberCount) || 1, 1);
  const slate = Math.max(Number(cappedSlate) || 1, 1);
  const ceiling = Math.max(1, Math.floor(slate / members));
  return Math.min(per, ceiling);
}