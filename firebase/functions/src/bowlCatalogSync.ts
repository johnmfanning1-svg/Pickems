/** Merge ESPN postseason catalog into a Mode B week — late CFP games included. */

import { Timestamp, type DocumentReference } from "firebase-admin/firestore";
import type { EspnEvent } from "./espn";
import { liveSpreadFromEvent, resolveSpreadTeamId } from "./espn";
import {
  BOWL_CATALOG_SLATE_SOURCE,
  eventInBowlPool,
  isBowlFullSlateWeek,
  playoffInfo,
  resolveBowlPool,
  type BowlPoolConfig,
  type BowlSeasonRules,
  type PlayoffInfo,
} from "./bowlWeek";
import { kickoffMillis, lockSnapshotFromGames } from "./pickLock";
import { kickoffsMillisByEspnEventId } from "./selectionCatalog";
import { gameEffectivelyLocked } from "./spreadLock";

export function isPlaceholderTeamId(teamId: string): boolean {
  const trimmed = teamId.trim();
  return trimmed.length === 0 || trimmed === "-1" || trimmed === "-2";
}

export function isNamedTeam(id: string, name: string | undefined): boolean {
  if (isPlaceholderTeamId(id)) return false;
  const trimmed = (name ?? "").trim();
  if (!trimmed) return false;
  return trimmed.toUpperCase() !== "TBD";
}

export function teamsPendingFromSides(
  homeTeamId: string,
  homeTeamName: string | undefined,
  awayTeamId: string,
  awayTeamName: string | undefined
): boolean {
  return !isNamedTeam(homeTeamId, homeTeamName) || !isNamedTeam(awayTeamId, awayTeamName);
}

export type BowlCatalogSyncOptions = {
  groupRules?: { bowlSeason?: BowlSeasonRules | null };
  playoffEventIds?: ReadonlySet<string>;
};

export function filterCatalogForPool(
  catalogEvents: EspnEvent[],
  options?: BowlCatalogSyncOptions
): EspnEvent[] {
  const pool = resolveBowlPool(options?.groupRules);
  if (pool == null) return catalogEvents;
  return catalogEvents.filter((event) => {
    const info = playoffInfo(event, { playoffEventIds: options?.playoffEventIds });
    return eventInBowlPool(event, pool, info);
  });
}

export function slatePayloadFromEspn(
  event: EspnEvent,
  info: PlayoffInfo
): Record<string, unknown> | null {
  const competition = event.competitions?.[0];
  const competitors = competition?.competitors ?? [];
  if (competitors.length < 2) return null;
  const home = competitors.find((c) => c.homeAway === "home");
  const away = competitors.find((c) => c.homeAway === "away");
  if (!home?.team?.id || !away?.team?.id) return null;
  if (!event.date) return null;
  const kickoffMs = Date.parse(event.date);
  if (!Number.isFinite(kickoffMs)) return null;

  const teamsPending = teamsPendingFromSides(
    home.team.id,
    home.team.displayName,
    away.team.id,
    away.team.displayName
  );

  const odds = competition?.odds?.[0];
  const spread =
    typeof odds?.spread === "number" && Number.isFinite(odds.spread) ? Math.abs(odds.spread) : 0;
  const spreadTeamId = resolveSpreadTeamId({
    homeTeamId: home.team.id,
    awayTeamId: away.team.id,
    spread: odds?.spread,
    homeFavorite: odds?.homeTeamOdds?.favorite,
    awayFavorite: odds?.awayTeamOdds?.favorite,
  });
  const live = teamsPending ? null : liveSpreadFromEvent(event, home.team.id, away.team.id);

  return {
    id: event.id,
    espnEventId: event.id,
    homeTeamId: home.team.id,
    homeTeamName: home.team.displayName,
    homeTeamAbbreviation: home.team.abbreviation,
    homeTeamLogoURL: home.team.logo ?? null,
    awayTeamId: away.team.id,
    awayTeamName: away.team.displayName,
    awayTeamAbbreviation: away.team.abbreviation,
    awayTeamLogoURL: away.team.logo ?? null,
    spread,
    spreadTeamId,
    liveSpread: live?.liveSpread ?? null,
    liveSpreadTeamId: live?.liveSpreadTeamId ?? null,
    kickoff: Timestamp.fromMillis(kickoffMs),
    status: "scheduled",
    homeScore: null,
    awayScore: null,
    winnerTeamId: null,
    isPlayoff: info.isPlayoff,
    playoffRound: info.playoffRound,
    eventNote: info.eventNote,
    teamsPending,
  };
}

/**
 * Full-catalog kickoffs + `liveIds` for Mode B rolling locks (pool-filtered events only).
 * Written by `syncBowlCatalogSlate` and `publishSelectionKickoffCatalog` (lockAndScoreWeeks).
 */
export async function publishBowlGameLockMirror(
  weekRef: DocumentReference,
  catalogEvents: EspnEvent[]
): Promise<void> {
  const millisById = kickoffsMillisByEspnEventId(catalogEvents);
  const ids = Object.keys(millisById);
  if (ids.length === 0) return;
  const kickoffs: Record<string, Timestamp> = {};
  const phases: Record<string, string> = {};
  for (const id of ids) {
    kickoffs[id] = Timestamp.fromMillis(millisById[id]);
    phases[id] = "pre";
  }
  await weekRef.collection("gameLock").doc("current").set(
    { kickoffs, phases, liveIds: [], updatedAt: Timestamp.now() },
    { merge: true }
  );
}

/** Never accept ESPN finals for the championship before kickoff or while teams are TBD. */
export function bowlGameAllowsEspnScoreUpdate(
  game: { playoffRound?: unknown; kickoff?: unknown; teamsPending?: unknown; status?: string },
  now: number
): boolean {
  if (game.teamsPending === true) return false;
  if (game.playoffRound === "championship") {
    const ms = kickoffMillis(game.kickoff);
    if (ms != null && ms > now && game.status !== "inProgress") return false;
  }
  return true;
}

export type BowlCatalogSyncResult = {
  created: number;
  updated: number;
  pruned: number;
  placeholderRefresh: number;
  slateSize: number;
};

function teamFieldsRefreshPatch(
  stored: Record<string, unknown>,
  payload: Record<string, unknown>,
  openForTeamUpdate: boolean
): Record<string, unknown> | null {
  if (!openForTeamUpdate) return null;
  const patch: Record<string, unknown> = {};
  const keys = [
    "homeTeamId",
    "homeTeamName",
    "homeTeamAbbreviation",
    "homeTeamLogoURL",
    "awayTeamId",
    "awayTeamName",
    "awayTeamAbbreviation",
    "awayTeamLogoURL",
    "teamsPending",
    "isPlayoff",
    "playoffRound",
    "eventNote",
  ] as const;
  let changed = false;
  for (const key of keys) {
    if (stored[key] !== payload[key]) {
      patch[key] = payload[key];
      changed = true;
    }
  }
  return changed ? patch : null;
}

async function clearPicksForRemovedTeam(
  weekRef: DocumentReference,
  gameId: string,
  removedTeamIds: Set<string>
): Promise<void> {
  if (removedTeamIds.size === 0) return;
  const picksSnap = await weekRef.collection("picks").get();
  const batch = weekRef.firestore.batch();
  let writes = 0;
  for (const doc of picksSnap.docs) {
    const picks = (doc.data().picks as Record<string, string> | undefined) ?? {};
    const picked = picks[gameId];
    if (!picked || !removedTeamIds.has(picked)) continue;
    const next = { ...picks };
    delete next[gameId];
    batch.set(doc.ref, { picks: next }, { merge: true });
    writes += 1;
  }
  if (writes > 0) await batch.commit();
}

async function pruneOutOfPoolGames(
  weekRef: DocumentReference,
  weekData: Record<string, unknown>,
  pool: BowlPoolConfig | null,
  allowedIds: Set<string>,
  now: number
): Promise<number> {
  if (pool == null) return 0;
  const gamesRef = weekRef.collection("games");
  const existing = await gamesRef.get();
  const batch = weekRef.firestore.batch();
  let pruned = 0;
  for (const doc of existing.docs) {
    if (allowedIds.has(doc.id)) continue;
    const data = doc.data();
  const locked = gameEffectivelyLocked(weekData, { id: doc.id, kickoff: data.kickoff, status: data.status }, now);
    if (locked || data.status === "final" || data.status === "inProgress") continue;
    batch.delete(doc.ref);
    pruned += 1;
  }
  if (pruned > 0) await batch.commit();
  return pruned;
}

/** Idempotently add catalog events (incl. newly scheduled CFP) to the week slate. */
export async function syncBowlCatalogSlate(
  weekRef: DocumentReference,
  weekId: string,
  weekData: Record<string, unknown>,
  catalogEvents: EspnEvent[],
  options?: BowlCatalogSyncOptions
): Promise<BowlCatalogSyncResult | null> {
  if (!isBowlFullSlateWeek(weekData, weekId)) return null;
  const now = Date.now();
  const pool = resolveBowlPool(options?.groupRules);
  const filtered = filterCatalogForPool(catalogEvents, options);
  const allowedIds = new Set(filtered.map((e) => e.id));

  const gamesRef = weekRef.collection("games");
  const existing = await gamesRef.get();
  const existingById = new Map(existing.docs.map((doc) => [doc.id, doc]));
  const batch = weekRef.firestore.batch();
  let created = 0;
  let updated = 0;
  let placeholderRefresh = 0;

  for (const event of filtered) {
    const info = playoffInfo(event, { playoffEventIds: options?.playoffEventIds });
    const payload = slatePayloadFromEspn(event, info);
    if (!payload) continue;
    const id = event.id;
    const gameRef = gamesRef.doc(id);
    const stored = existingById.get(id);
    if (!stored) {
      batch.set(gameRef, payload);
      created += 1;
    } else {
      const data = stored.data();
      const patch: Record<string, unknown> = {};
      const newKickoffMs = kickoffMillis(payload.kickoff);
      const oldKickoffMs = kickoffMillis(data.kickoff);
      const openForKickoffUpdate = !gameEffectivelyLocked(weekData, {
        id,
        kickoff: data.kickoff,
        status: data.status,
      }, now);
      if (
        openForKickoffUpdate &&
        newKickoffMs != null &&
        oldKickoffMs != null &&
        newKickoffMs !== oldKickoffMs
      ) {
        patch.kickoff = payload.kickoff;
      } else if (openForKickoffUpdate && oldKickoffMs == null && newKickoffMs != null) {
        patch.kickoff = payload.kickoff;
      }
      const openForTeamUpdate = openForKickoffUpdate && data.status !== "final";
      const teamPatch = teamFieldsRefreshPatch(data, payload, openForTeamUpdate);
      if (teamPatch) {
        Object.assign(patch, teamPatch);
        const wasPending = data.teamsPending === true;
        const nowPending = teamPatch.teamsPending === true;
        if (wasPending && !nowPending) placeholderRefresh += 1;

        const removed = new Set<string>();
        if (data.homeTeamId !== teamPatch.homeTeamId && typeof data.homeTeamId === "string") {
          removed.add(data.homeTeamId);
        }
        if (data.awayTeamId !== teamPatch.awayTeamId && typeof data.awayTeamId === "string") {
          removed.add(data.awayTeamId);
        }
        if (removed.size > 0) {
          await clearPicksForRemovedTeam(weekRef, id, removed);
        }
      }
      if (data.status !== "final" && data.status !== "inProgress") {
        if (typeof payload.liveSpread === "number") {
          patch.liveSpread = payload.liveSpread;
          patch.liveSpreadTeamId = payload.liveSpreadTeamId;
        }
      }
      if (Object.keys(patch).length > 0) {
        batch.update(gameRef, patch);
        updated += 1;
      }
    }
  }

  if (created + updated > 0) {
    await batch.commit();
  }

  const pruned = await pruneOutOfPoolGames(weekRef, weekData, pool, allowedIds, now);

  await publishBowlGameLockMirror(weekRef, filtered);

  const allGames = await gamesRef.get();
  const slateSize = allGames.size;
  const lockGames = allGames.docs.map((doc) => ({
    id: doc.id,
    kickoff: doc.data().kickoff,
  }));

  const weekPatch: Record<string, unknown> = {
    slateSize,
    slateSource: BOWL_CATALOG_SLATE_SOURCE,
    bowlFullSlate: true,
    ...lockSnapshotFromGames(lockGames, "rolling", { bowlFullSlate: true }),
  };

  if (weekData.status === "selection") {
    const first = lockGames
      .map((g) => kickoffMillis(g.kickoff))
      .filter((ms): ms is number => ms != null);
    const future = first.filter((ms) => ms > Date.now());
    if (future.length > 0) {
      weekPatch.status = "picking";
    }
  }

  await weekRef.set(weekPatch, { merge: true });

  return { created, updated, pruned, placeholderRefresh, slateSize };
}