/** Pure validation for Mode B pick writes — unit-tested. */

import { isNamedTeam, isPlaceholderTeamId, teamsPendingFromSides } from "./bowlCatalogSync";
import type { GameLockInput, WeekLockInput } from "./spreadLock";
import { gameEffectivelyLocked } from "./spreadLock";

export { isPlaceholderTeamId, isNamedTeam, teamsPendingFromSides };

export type BowlPickGame = {
  id: string;
  homeTeamId: string;
  awayTeamId: string;
  homeTeamName?: string;
  awayTeamName?: string;
  teamsPending?: boolean;
};

export function gameTeamsPending(game: BowlPickGame): boolean {
  if (game.teamsPending === true) return true;
  return teamsPendingFromSides(
    game.homeTeamId,
    game.homeTeamName,
    game.awayTeamId,
    game.awayTeamName
  );
}

export function assertPickTeamsValid(
  picks: Record<string, string>,
  gamesById: Map<string, BowlPickGame>
): void {
  for (const [gameId, teamId] of Object.entries(picks)) {
    const game = gamesById.get(gameId);
    if (!game) continue;
    if (isPlaceholderTeamId(teamId)) {
      throw new Error(`Pick for ${gameId} cannot use a placeholder team id.`);
    }
    if (gameTeamsPending(game)) {
      throw new Error(`Pick for ${gameId} is not allowed until both teams are set.`);
    }
    if (teamId !== game.homeTeamId && teamId !== game.awayTeamId) {
      throw new Error(`Pick for ${gameId} must be one of the teams on the game.`);
    }
  }
}

export function validateConfidenceGameId(
  value: unknown,
  slateIds: ReadonlySet<string>,
  explicit: boolean
): string | null {
  if (!explicit) return null;
  if (value === null) return null;
  if (typeof value !== "string") {
    throw new Error("confidenceGameId must be a string or null.");
  }
  const trimmed = value.trim();
  if (trimmed.length === 0) {
    throw new Error("confidenceGameId cannot be empty.");
  }
  if (!slateIds.has(trimmed)) {
    throw new Error(`confidenceGameId ${trimmed} is not on the bowl slate.`);
  }
  return trimmed;
}

export function assertConfidenceChangeAllowed(input: {
  beforeConfidence: unknown;
  afterConfidence: string | null;
  games: Array<GameLockInput & { id: string }>;
  week: WeekLockInput;
  now: number;
}): void {
  const before =
    typeof input.beforeConfidence === "string" && input.beforeConfidence.length > 0
      ? input.beforeConfidence
      : "";
  const after = input.afterConfidence ?? "";
  if (before === after) return;
  if (before.length > 0) {
    const oldGame = input.games.find((g) => g.id === before) ?? { id: before };
    if (gameEffectivelyLocked(input.week, oldGame, input.now)) {
      throw new Error("Cannot change confidence off a game that has started.");
    }
  }
  if (after.length > 0) {
    const newGame = input.games.find((g) => g.id === after) ?? { id: after };
    if (gameEffectivelyLocked(input.week, newGame, input.now)) {
      throw new Error("Cannot set confidence on a game that has started.");
    }
  }
}

/**
 * Resolves `isLocked` for a pick write. Submit is ceremonial: once submitted, the sheet stays
 * locked even if the client sends `isLocked: false` while editing unstarted games.
 */
export function assertLockTransitionAllowed(beforeLocked: boolean, requestedLocked: boolean | undefined): boolean {
  if (beforeLocked && requestedLocked === false) {
    return true;
  }
  return requestedLocked === true || (requestedLocked === undefined && beforeLocked);
}