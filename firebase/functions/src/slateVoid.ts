import { HttpsError } from "firebase-functions/v2/https";
import {
  espnDisruptionLabel,
  fetchScoreboard,
  espnCompetitionCanceled,
  espnCompetitionPostponed,
  parseCompetitorScore,
  type EspnEvent,
} from "./espn";
import { buildScoreboardFetchTargets, postseasonEspnWeeksForWeekDocs } from "./scoreboardLoad";
import { isVoidedSlateGame } from "./scoring";

export type VoidSlateGameDenyCode =
  | "game_final"
  | "week_scored"
  | "in_progress_no_disruption"
  | "not_voided";

/** Postponed / suspended / canceled — not mere weather delay. */
export function espnOperatorVoidDisruptionAllowed(
  name?: string,
  shortDetail?: string,
  detail?: string
): boolean {
  const label = espnDisruptionLabel(name, shortDetail, detail);
  return label === "Postponed" || label === "Suspended" || label === "Canceled";
}

export function espnCompetitionOperatorVoidAllowed(
  competition: NonNullable<EspnEvent["competitions"]>[0] | undefined
): boolean {
  if (!competition) return false;
  const type = competition.status?.type;
  return espnOperatorVoidDisruptionAllowed(type?.name, type?.shortDetail, type?.detail);
}

/** ESPN `in` / `post` without postpone/suspend/cancel — blocks operator void before sync catches up. */
export function espnCompetitionLiveOrPostWithoutOperatorVoid(
  competition: NonNullable<EspnEvent["competitions"]>[0] | undefined
): boolean {
  if (!competition) return false;
  const state = competition.status?.type?.state;
  if (state !== "in" && state !== "post") return false;
  return !espnCompetitionOperatorVoidAllowed(competition);
}

export function denyVoidSlateGame(input: {
  callerIsSuperAdmin: boolean;
  weekStatus: unknown;
  gameStatus: unknown;
  espnOperatorVoidAllowed: boolean;
  espnLiveOrPostWithoutDisruption?: boolean;
}): VoidSlateGameDenyCode | null {
  const weekStatus = typeof input.weekStatus === "string" ? input.weekStatus : "";
  const gameStatus = typeof input.gameStatus === "string" ? input.gameStatus : "";
  if (weekStatus === "scored") return "week_scored";
  if (gameStatus === "final") return "game_final";
  if (
    !input.callerIsSuperAdmin &&
    !input.espnOperatorVoidAllowed &&
    (gameStatus === "inProgress" || input.espnLiveOrPostWithoutDisruption === true)
  ) {
    return "in_progress_no_disruption";
  }
  return null;
}

export function voidSlateGameHttpsError(code: VoidSlateGameDenyCode): HttpsError {
  const messages: Record<VoidSlateGameDenyCode, string> = {
    game_final: "Cannot void a game that is already final.",
    week_scored: "Cannot void a game on a week that has already been scored.",
    in_progress_no_disruption:
      "Cannot void while the game is live or final on ESPN unless ESPN reports it postponed, suspended, or canceled.",
    not_voided: "This game is not voided.",
  };
  return new HttpsError("failed-precondition", messages[code]);
}

export function competitionHasNonzeroEspnScores(
  competition: NonNullable<EspnEvent["competitions"]>[0]
): boolean {
  for (const comp of competition.competitors ?? []) {
    const value = parseCompetitorScore(comp.score);
    if (value != null && value !== 0) return true;
  }
  return false;
}

/** Permanent auto-void when ESPN reports a credible cancel or postpone stub. */
export function espnShouldAutoVoidCompetition(
  competition: NonNullable<EspnEvent["competitions"]>[0]
): boolean {
  const type = competition.status?.type;
  if (type?.state === "in") return false;
  const canceled = espnCompetitionCanceled(competition);
  const postponed = espnCompetitionPostponed(competition);
  if (!canceled && !postponed) return false;
  if (type?.completed === true && competitionHasNonzeroEspnScores(competition)) return false;
  return true;
}

export async function fetchEspnEventForWeek(
  weekId: string,
  weekData: Record<string, unknown>,
  espnEventId: string
): Promise<EspnEvent | null> {
  const weekNumber = weekData.weekNumber;
  const weekNumbers = typeof weekNumber === "number" ? [weekNumber] : [];
  const targets = buildScoreboardFetchTargets(
    weekNumbers,
    postseasonEspnWeeksForWeekDocs([{ id: weekId, data: weekData }])
  );
  for (const target of targets) {
    const events = await fetchScoreboard(target);
    const hit = events.find((e) => e.id === espnEventId);
    if (hit) return hit;
  }
  return null;
}

export function voidedFromStatus(gameStatus: unknown): "scheduled" | "inProgress" | "final" {
  if (gameStatus === "inProgress") return "inProgress";
  if (gameStatus === "final") return "final";
  return "scheduled";
}

export function denyUnvoidSlateGame(game: { status?: unknown; voided?: unknown }): VoidSlateGameDenyCode | null {
  if (!isVoidedSlateGame({ status: game.status as string | undefined, voided: game.voided as boolean | undefined })) {
    return "not_voided";
  }
  return null;
}