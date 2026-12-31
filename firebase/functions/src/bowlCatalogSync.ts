/** Merge ESPN postseason catalog into a Mode B week — late CFP games included. */

import {
  FieldValue,
  Timestamp,
  type DocumentReference,
  type Firestore,
  type QuerySnapshot,
  type WriteBatch,
} from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import type { EspnEvent } from "./espn";
import { gameHasRecordedScores, liveSpreadFromEvent, resolveSpreadTeamId } from "./espn";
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
import { isPlayoffSlateGame, playoffMatchupBecamePickableFromStored } from "./playoffMatchupPickable";
import { playoffNotifyPendingPatch } from "./bowlPushNotify";
import { kickoffsMillisByEspnEventId } from "./selectionCatalog";
import { gameEffectivelyLocked, isPregameStatus, spreadTeamMatchesSlate, weekLevelLocked } from "./spreadLock";

/** Stay under Firestore's 500-op batch cap with headroom for mixed pick clears. */
export const FIRESTORE_BATCH_CHUNK_SIZE = 450;

class FirestoreChunkedBatch {
  private batch;
  private writeCount = 0;

  constructor(private readonly db: Firestore) {
    this.batch = db.batch();
  }

  async add(op: (batch: WriteBatch) => void): Promise<void> {
    if (this.writeCount >= FIRESTORE_BATCH_CHUNK_SIZE) {
      await this.commit();
    }
    op(this.batch);
    this.writeCount += 1;
  }

  async commit(): Promise<void> {
    if (this.writeCount === 0) return;
    await this.batch.commit();
    this.batch = this.db.batch();
    this.writeCount = 0;
  }
}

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
  /** When the scoring loop publishes `gameLock/current`, skip the catalog pre-phase mirror. */
  skipGameLockMirror?: boolean;
};

/** In-memory slate row returned to `lockAndScoreWeeks` (avoids a second games collection read). */
export type BowlSlateGameDoc = {
  id: string;
  ref: DocumentReference;
  data: () => Record<string, unknown>;
};

function timestampMillis(value: unknown): number | null {
  if (value == null) return null;
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (typeof value === "object" && value !== null && "toMillis" in value) {
    const ms = (value as { toMillis: () => number }).toMillis();
    return Number.isFinite(ms) ? ms : null;
  }
  return null;
}

function isPlainRecord(value: unknown): value is Record<string, unknown> {
  if (value == null || typeof value !== "object") return false;
  if (Array.isArray(value)) return false;
  if (timestampMillis(value) != null) return false;
  return true;
}

function fieldValueEqual(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  const aMs = timestampMillis(a);
  const bMs = timestampMillis(b);
  if (aMs != null && bMs != null) return aMs === bMs;
  if (Array.isArray(a) && Array.isArray(b)) {
    return a.length === b.length && a.every((item, i) => fieldValueEqual(item, b[i]));
  }
  if (isPlainRecord(a) && isPlainRecord(b)) {
    const aKeys = Object.keys(a).sort();
    const bKeys = Object.keys(b).sort();
    if (aKeys.length !== bKeys.length) return false;
    return aKeys.every((key, i) => key === bKeys[i] && fieldValueEqual(a[key], b[key]));
  }
  return false;
}

function isFieldValueDelete(value: unknown): boolean {
  return (
    value != null &&
    typeof value === "object" &&
    ("__delete" in (value as object) || (value as { _methodName?: string })._methodName === "FieldValue.delete")
  );
}

function isFieldValueServerTimestamp(value: unknown): boolean {
  return (
    value != null &&
    typeof value === "object" &&
    ("__serverTimestamp" in (value as object) ||
      (value as { _methodName?: string })._methodName === "FieldValue.serverTimestamp")
  );
}

/** Apply a Firestore update patch to an in-memory doc (no FieldValue sentinels). */
export function materializeFirestorePatch(
  stored: Record<string, unknown>,
  patch: Record<string, unknown>,
  nowMs: number
): Record<string, unknown> {
  const out = { ...stored };
  for (const [key, value] of Object.entries(patch)) {
    if (isFieldValueDelete(value)) {
      delete out[key];
    } else if (isFieldValueServerTimestamp(value)) {
      out[key] = Timestamp.fromMillis(nowMs);
    } else {
      out[key] = value;
    }
  }
  return out;
}

/** Week merge patch for catalog sync — omits keys that already match stored week data. */
export function bowlCatalogWeekMergePatch(
  weekData: Record<string, unknown>,
  weekPatch: Record<string, unknown>
): Record<string, unknown> | null {
  const changed: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(weekPatch)) {
    if (!fieldValueEqual(weekData[key], value)) changed[key] = value;
  }
  return Object.keys(changed).length > 0 ? changed : null;
}

function liveSpreadUnchanged(
  stored: Record<string, unknown>,
  payload: Record<string, unknown>
): boolean {
  const spread = payload.liveSpread;
  const teamId = payload.liveSpreadTeamId;
  if (typeof spread !== "number" || !Number.isFinite(spread)) return true;
  const liveSpread = Math.abs(spread);
  const liveSpreadTeamId = typeof teamId === "string" ? teamId : "";
  return stored.liveSpread === liveSpread && stored.liveSpreadTeamId === liveSpreadTeamId;
}

export function catalogGameLockMirrorChanged(
  existing: Record<string, unknown> | undefined,
  kickoffs: Record<string, Timestamp>,
  phases: Record<string, string>,
  liveIds: readonly string[]
): boolean {
  const prevKickoffs = (existing?.kickoffs ?? {}) as Record<string, unknown>;
  const prevPhases = (existing?.phases ?? {}) as Record<string, string>;
  const prevLive = (existing?.liveIds ?? []) as string[];
  const ids = new Set([...Object.keys(kickoffs), ...Object.keys(prevKickoffs)]);
  for (const id of ids) {
    const a = timestampMillis(kickoffs[id]);
    const b = timestampMillis(prevKickoffs[id]);
    if (a !== b) return true;
    if ((phases[id] ?? "pre") !== (prevPhases[id] ?? "pre")) return true;
  }
  const nextLive = [...liveIds].sort();
  const oldLive = [...prevLive].sort();
  if (nextLive.length !== oldLive.length) return true;
  return nextLive.some((id, i) => id !== oldLive[i]);
}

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
  catalogEvents: EspnEvent[],
  existingGameLock?: Record<string, unknown>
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
  if (!catalogGameLockMirrorChanged(existingGameLock, kickoffs, phases, [])) return;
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
  playoffPickableGameIds: string[];
  slateSize: number;
  /** Slate after this pass; caller should score from this instead of re-reading games. */
  gamesDocs: BowlSlateGameDoc[];
};

const TEAM_ORIENTATION_KEYS = [
  "homeTeamId",
  "homeTeamName",
  "homeTeamAbbreviation",
  "homeTeamLogoURL",
  "awayTeamId",
  "awayTeamName",
  "awayTeamAbbreviation",
  "awayTeamLogoURL",
] as const;

export function teamFieldsRefreshPatch(
  stored: Record<string, unknown>,
  payload: Record<string, unknown>,
  openForTeamUpdate: boolean
): Record<string, unknown> | null {
  if (!openForTeamUpdate) return null;
  const patch: Record<string, unknown> = {};
  const keys = [
    ...TEAM_ORIENTATION_KEYS,
    "teamsPending",
    "isPlayoff",
    "playoffRound",
    "eventNote",
  ] as const;
  const lockOrientation = gameHasRecordedScores(stored);
  let changed = false;
  for (const key of keys) {
    if (lockOrientation && (TEAM_ORIENTATION_KEYS as readonly string[]).includes(key)) {
      continue;
    }
    if (stored[key] !== payload[key]) {
      patch[key] = payload[key];
      changed = true;
    }
  }
  return changed ? patch : null;
}

/** Refresh teams on locked weeks for pre-kickoff games; open weeks use the pick-lock gate. */
export function openForCatalogTeamRefresh(
  weekData: Record<string, unknown>,
  data: Record<string, unknown>,
  gameId: string,
  now: number
): boolean {
  if (data.status === "final" || gameHasRecordedScores(data)) return false;
  const gameLock = { id: gameId, kickoff: data.kickoff, status: data.status };
  if (!gameEffectivelyLocked(weekData, gameLock, now)) return true;
  if (!weekLevelLocked(weekData, now)) return false;
  if (!isPregameStatus(data.status)) return false;
  const kick = kickoffMillis(data.kickoff);
  return kick != null && now < kick;
}

/** Catalog sync only: placeholder favorite id means no league line was set yet. */
export function catalogLeagueSpreadUnset(game: { spreadTeamId?: unknown }): boolean {
  const id = typeof game.spreadTeamId === "string" ? game.spreadTeamId : "";
  return isPlaceholderTeamId(id);
}

/** Catalog sync only: unset when there is no finite snapshot, or the favourite id is still a placeholder. */
export function catalogLockedSpreadUnset(game: {
  lockedSpread?: unknown;
  lockedSpreadTeamId?: unknown;
}): boolean {
  const spread = game.lockedSpread;
  if (typeof spread === "number" && Number.isFinite(spread)) {
    const id = typeof game.lockedSpreadTeamId === "string" ? game.lockedSpreadTeamId : "";
    // Finite magnitude without a real team id is still a captured line (legacy rows).
    if (id === "" || game.lockedSpreadTeamId == null) return false;
    return isPlaceholderTeamId(id);
  }
  const id = typeof game.lockedSpreadTeamId === "string" ? game.lockedSpreadTeamId : "";
  return isPlaceholderTeamId(id);
}

function storedLeagueSpreadLine(
  stored: Record<string, unknown>
): { spread: number; spreadTeamId: string } | null {
  if (catalogLeagueSpreadUnset(stored)) return null;
  const spread =
    typeof stored.spread === "number" && Number.isFinite(stored.spread) ? Math.abs(stored.spread) : 0;
  const spreadTeamId = typeof stored.spreadTeamId === "string" ? stored.spreadTeamId : "";
  if (spreadTeamId === "") return null;
  return { spread, spreadTeamId };
}

function espnCatalogLineFromPayload(
  payload: Record<string, unknown>
): { spread: number; spreadTeamId: string } | null {
  if (payload.teamsPending === true) return null;
  const spread = payload.spread;
  const spreadTeamId = payload.spreadTeamId;
  if (typeof spread !== "number" || !Number.isFinite(spread) || Math.abs(spread) === 0) return null;
  if (typeof spreadTeamId !== "string" || isPlaceholderTeamId(spreadTeamId)) return null;
  const homeTeamId = payload.homeTeamId;
  const awayTeamId = payload.awayTeamId;
  if (typeof homeTeamId !== "string" || typeof awayTeamId !== "string") return null;
  if (!spreadTeamMatchesSlate(spreadTeamId, homeTeamId, awayTeamId)) return null;
  return { spread: Math.abs(spread), spreadTeamId };
}

/** Fill placeholder league (and optionally locked) lines; never overwrite commissioner pick'em `0`. */
export function catalogSpreadSyncPatch(
  stored: Record<string, unknown>,
  payload: Record<string, unknown>,
  options: { fillLockedSpread: boolean }
): Record<string, unknown> | null {
  const espnLine = espnCatalogLineFromPayload(payload);
  const patch: Record<string, unknown> = {};
  let changed = false;
  if (catalogLeagueSpreadUnset(stored) && espnLine) {
    patch.spread = espnLine.spread;
    patch.spreadTeamId = espnLine.spreadTeamId;
    changed = true;
  }
  if (options.fillLockedSpread && catalogLockedSpreadUnset(stored)) {
    const leagueLine = storedLeagueSpreadLine(stored);
    const lockLine = leagueLine ?? espnLine;
    if (lockLine) {
      patch.lockedSpread = lockLine.spread;
      patch.lockedSpreadTeamId = lockLine.spreadTeamId;
      changed = true;
    }
  }
  return changed ? patch : null;
}

export type CatalogGameSyncPlan = {
  patch: Record<string, unknown>;
  placeholderRefresh: boolean;
  playoffBecamePickable: boolean;
  /** Real-team swap pick clears are skipped on locked weeks (picks are frozen at lock). */
  pickClearRemovedTeamIds: Set<string>;
  /** Post-transaction game fields (transaction-time read + patch, sentinels materialized). */
  writtenData?: Record<string, unknown>;
};

/** Pure patch planner for one stored game + ESPN payload (re-run inside transactions). */
export function buildCatalogGameSyncPatch(
  weekData: Record<string, unknown>,
  data: Record<string, unknown>,
  payload: Record<string, unknown>,
  gameId: string,
  now: number
): CatalogGameSyncPlan {
  const patch: Record<string, unknown> = {};
  const newKickoffMs = kickoffMillis(payload.kickoff);
  const oldKickoffMs = kickoffMillis(data.kickoff);
  const openForKickoffUpdate = !gameEffectivelyLocked(
    weekData,
    { id: gameId, kickoff: data.kickoff, status: data.status },
    now
  );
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
  const openForTeamUpdate = openForCatalogTeamRefresh(weekData, data, gameId, now);
  const weekLocked = weekLevelLocked(weekData, now);
  let placeholderRefresh = false;
  let playoffBecamePickable = false;
  const pickClearRemovedTeamIds = new Set<string>();
  const removedReal = removedRealTeamIds(data, payload);
  if (weekLocked && removedReal.size > 0) {
    logger.warn("bowlCatalogSync: locked week real-team swap held for commissioner review", {
      gameId,
      removedTeamIds: [...removedReal],
    });
  }
  const teamPatch =
    weekLocked && removedReal.size > 0
      ? null
      : teamFieldsRefreshPatch(data, payload, openForTeamUpdate);
  if (teamPatch) {
    Object.assign(patch, teamPatch);
    const wasPending = data.teamsPending === true;
    const nowPending = teamPatch.teamsPending === true;
    if (wasPending && !nowPending) {
      placeholderRefresh = true;
      const merged = { ...data, ...teamPatch };
      if (
        isPlayoffSlateGame(merged) &&
        playoffMatchupBecamePickableFromStored(data, teamPatch)
      ) {
        playoffBecamePickable = true;
      }
    }
    if (removedReal.size > 0 && !weekLocked) {
      for (const teamId of removedReal) pickClearRemovedTeamIds.add(teamId);
    }
  }
  if (openForTeamUpdate) {
    const spreadPatch = catalogSpreadSyncPatch(data, payload, {
      fillLockedSpread: weekLocked && openForTeamUpdate,
    });
    if (spreadPatch) {
      Object.assign(patch, spreadPatch);
    }
  }
  if (data.status !== "final" && data.status !== "inProgress") {
    if (typeof payload.liveSpread === "number" && !liveSpreadUnchanged(data, payload)) {
      patch.liveSpread = Math.abs(payload.liveSpread);
      patch.liveSpreadTeamId = payload.liveSpreadTeamId;
    }
  }
  return { patch, placeholderRefresh, playoffBecamePickable, pickClearRemovedTeamIds };
}

async function applyCatalogGameSyncTransaction(
  db: Firestore,
  weekData: Record<string, unknown>,
  gameRef: DocumentReference,
  payload: Record<string, unknown>,
  gameId: string
): Promise<CatalogGameSyncPlan | null> {
  let plan: CatalogGameSyncPlan | null = null;
  await db.runTransaction(async (txn) => {
    const txnNow = Date.now();
    const snap = await txn.get(gameRef);
    if (!snap.exists) return;
    const data = snap.data() ?? {};
    const next = buildCatalogGameSyncPatch(weekData, data, payload, gameId, txnNow);
    if (next.playoffBecamePickable) {
      Object.assign(next.patch, playoffNotifyPendingPatch());
    }
    if (Object.keys(next.patch).length === 0) return;
    txn.update(gameRef, next.patch);
    plan = {
      ...next,
      writtenData: materializeFirestorePatch(data, next.patch, txnNow),
    };
  });
  return plan;
}

/** Real team id on a stored game replaced by a different real team (not placeholder refresh). */
export function removedRealTeamIds(
  stored: Record<string, unknown>,
  payload: Record<string, unknown>
): Set<string> {
  const removed = new Set<string>();
  const sides: Array<{
    oldId: unknown;
    newId: unknown;
    oldName: unknown;
    newName: unknown;
  }> = [
    { oldId: stored.homeTeamId, newId: payload.homeTeamId, oldName: stored.homeTeamName, newName: payload.homeTeamName },
    { oldId: stored.awayTeamId, newId: payload.awayTeamId, oldName: stored.awayTeamName, newName: payload.awayTeamName },
  ];
  for (const { oldId, newId, oldName, newName } of sides) {
    const oldStr = typeof oldId === "string" ? oldId : "";
    const newStr = typeof newId === "string" ? newId : "";
    const oldNameStr = typeof oldName === "string" ? oldName : undefined;
    const newNameStr = typeof newName === "string" ? newName : undefined;
    if (!isNamedTeam(oldStr, oldNameStr)) continue;
    if (!isNamedTeam(newStr, newNameStr)) continue;
    if (oldStr === newStr) continue;
    removed.add(oldStr);
  }
  return removed;
}

function picksWithRemovedTeams(
  picksSnap: QuerySnapshot,
  gameId: string,
  removedTeamIds: Set<string>
): Array<{ ref: DocumentReference; gameId: string }> {
  const out: Array<{ ref: DocumentReference; gameId: string }> = [];
  if (removedTeamIds.size === 0) return out;
  for (const doc of picksSnap.docs) {
    const picks = (doc.data().picks as Record<string, string> | undefined) ?? {};
    const picked = picks[gameId];
    if (!picked || !removedTeamIds.has(picked)) continue;
    out.push({ ref: doc.ref, gameId });
  }
  return out;
}

function gamesWithPick(picksSnap: QuerySnapshot): Set<string> {
  const ids = new Set<string>();
  for (const doc of picksSnap.docs) {
    const picks = (doc.data().picks as Record<string, string> | undefined) ?? {};
    for (const gameId of Object.keys(picks)) {
      if (picks[gameId]) ids.add(gameId);
    }
  }
  return ids;
}

async function pruneOutOfPoolGames(
  weekRef: DocumentReference,
  weekData: Record<string, unknown>,
  pool: BowlPoolConfig | null,
  catalogIdsThisPass: Set<string>,
  poolAllowedIds: Set<string>,
  picksSnap: QuerySnapshot,
  now: number,
  slateById: Map<string, { ref: DocumentReference; data: Record<string, unknown> }>
): Promise<number> {
  if (pool == null) return 0;
  const gamesWithPicks = gamesWithPick(picksSnap);
  const chunked = new FirestoreChunkedBatch(weekRef.firestore);
  let pruned = 0;
  for (const [gameId, row] of slateById) {
    if (!catalogIdsThisPass.has(gameId)) continue;
    if (poolAllowedIds.has(gameId)) continue;
    const data = row.data;
    if (gamesWithPicks.has(gameId)) continue;
    const locked = gameEffectivelyLocked(
      weekData,
      { id: gameId, kickoff: data.kickoff, status: data.status },
      now
    );
    if (locked || data.status === "final" || data.status === "inProgress") continue;
    await chunked.add((batch) => batch.delete(row.ref));
    slateById.delete(gameId);
    pruned += 1;
  }
  await chunked.commit();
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
  const poolAllowedIds = new Set(filtered.map((e) => e.id));
  const catalogIdsThisPass = new Set(catalogEvents.map((e) => e.id));

  if (options?.playoffEventIds && options.playoffEventIds.size > 0) {
    const missingPlayoffIds = [...options.playoffEventIds].filter((id) => !catalogIdsThisPass.has(id));
    if (missingPlayoffIds.length > 0) {
      logger.warn("bowlCatalogSync: configured playoff ESPN ids missing from catalog fetch", {
        weekId,
        count: missingPlayoffIds.length,
        espnEventIds: missingPlayoffIds.slice(0, 25),
      });
    }
  }

  const gamesRef = weekRef.collection("games");
  const existing = await gamesRef.get();
  const slateById = new Map(
    existing.docs.map((doc) => [
      doc.id,
      { ref: doc.ref, data: { ...doc.data() } as Record<string, unknown> },
    ])
  );
  const existingById = new Map(
    [...slateById.entries()].map(([id, row]) => [
      id,
      { id, ref: row.ref, data: () => row.data },
    ])
  );
  const missingFromFeedIds = [...slateById.keys()].filter((id) => !catalogIdsThisPass.has(id));
  if (missingFromFeedIds.length > 0) {
    logger.warn("bowlCatalogSync: slate games missing from ESPN catalog this pass", {
      weekId,
      count: missingFromFeedIds.length,
      gameIds: missingFromFeedIds.slice(0, 25),
    });
  }

  /** New catalog games only; existing-game updates run in per-game transactions below. */
  const gameWriteOps: Array<(batch: WriteBatch) => void> = [];
  const transactionalGames: Array<{
    gameRef: DocumentReference;
    payload: Record<string, unknown>;
    id: string;
  }> = [];
  let created = 0;
  let updated = 0;
  let placeholderRefresh = 0;
  const playoffPickableGameIds: string[] = [];
  const pickClears: Array<{ gameId: string; removedTeamIds: Set<string> }> = [];

  for (const event of filtered) {
    const info = playoffInfo(event, { playoffEventIds: options?.playoffEventIds });
    const payload = slatePayloadFromEspn(event, info);
    if (!payload) continue;
    const id = event.id;
    const gameRef = gamesRef.doc(id);
    const stored = existingById.get(id);
    if (!stored) {
      gameWriteOps.push((batch) => batch.set(gameRef, payload));
      slateById.set(id, { ref: gameRef, data: { ...payload } });
      created += 1;
    } else {
      const data = stored.data();
      const preview = buildCatalogGameSyncPatch(weekData, data, payload, id, now);
      if (Object.keys(preview.patch).length > 0) {
        transactionalGames.push({ gameRef, payload, id });
      }
    }
  }

  if (gameWriteOps.length > 0) {
    const gameChunked = new FirestoreChunkedBatch(weekRef.firestore);
    for (const op of gameWriteOps) {
      await gameChunked.add(op);
    }
    await gameChunked.commit();
  }

  const db = weekRef.firestore;
  // Game txn commits run before pick clears so the slate reflects ESPN before we drop stale pick ids.
  for (const item of transactionalGames) {
    const applied = await applyCatalogGameSyncTransaction(db, weekData, item.gameRef, item.payload, item.id);
    if (!applied) continue;
    updated += 1;
    if (applied.placeholderRefresh) placeholderRefresh += 1;
    if (applied.playoffBecamePickable) playoffPickableGameIds.push(item.id);
    if (applied.pickClearRemovedTeamIds.size > 0) {
      pickClears.push({ gameId: item.id, removedTeamIds: applied.pickClearRemovedTeamIds });
    }
    const row = slateById.get(item.id);
    if (row && applied.writtenData) {
      row.data = applied.writtenData;
    }
  }

  let pickDeleteWrites = 0;
  let picksSnap: QuerySnapshot | undefined;
  if (pickClears.length > 0 || pool != null) {
    picksSnap = await weekRef.collection("picks").get();
  }
  if (pickClears.length > 0 && picksSnap) {
    const pickChunked = new FirestoreChunkedBatch(weekRef.firestore);
    for (const { gameId, removedTeamIds } of pickClears) {
      for (const target of picksWithRemovedTeams(picksSnap, gameId, removedTeamIds)) {
        await pickChunked.add((batch) =>
          batch.update(target.ref, { [`picks.${target.gameId}`]: FieldValue.delete() })
        );
        pickDeleteWrites += 1;
      }
    }
    await pickChunked.commit();
  }

  const pruned =
    pool != null && picksSnap
      ? await pruneOutOfPoolGames(
          weekRef,
          weekData,
          pool,
          catalogIdsThisPass,
          poolAllowedIds,
          picksSnap,
          now,
          slateById
        )
      : 0;

  let gameLockSnap: Record<string, unknown> | undefined;
  if (!options?.skipGameLockMirror) {
    const lockDoc = await weekRef.collection("gameLock").doc("current").get();
    gameLockSnap = lockDoc.exists ? (lockDoc.data() ?? {}) : undefined;
    await publishBowlGameLockMirror(weekRef, filtered, gameLockSnap);
  }

  const slateSize = slateById.size;
  const lockGames = [...slateById.entries()].map(([id, row]) => ({
    id,
    kickoff: row.data.kickoff,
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

  const weekMerge = bowlCatalogWeekMergePatch(weekData, weekPatch);
  if (weekMerge) {
    await weekRef.set(weekMerge, { merge: true });
    Object.assign(weekData, weekMerge);
  }

  const gamesDocs: BowlSlateGameDoc[] = [...slateById.entries()].map(([id, row]) => ({
    id,
    ref: row.ref,
    data: () => row.data,
  }));

  return { created, updated, pruned, placeholderRefresh, playoffPickableGameIds, slateSize, gamesDocs };
}