/** ESPN scoreboard fetch planning for `lockAndScoreWeeks`. */

import { fetchEspnEventSummary, type EspnEvent } from "./espn";
import { espnScoreboardWeek } from "./cfbWeekCalendar";
import {
  BOWL_SEASON_TYPE,
  ESPN_BOWL2_POSTSEASON_WEEK,
  ESPN_POSTSEASON_WEEK,
  isBowlWeekId,
  parseBowlWeekId,
} from "./bowlWeek";
export { bowlWeekCatalogEvents } from "./bowlCatalogPartition";

export type ScoreboardFetchTarget = { week?: number; seasonType: number };

export function postseasonEspnWeeksForWeekDocs(
  weekDocs: Array<{ id: string; data: Record<string, unknown> }>
): Set<number> {
  const weeks = new Set<number>();
  for (const doc of weekDocs) {
    const bowl =
      isBowlWeekId(doc.id) ||
      (doc.data.seasonType as number | undefined) === BOWL_SEASON_TYPE;
    if (!bowl) continue;
    const parsed = parseBowlWeekId(doc.id);
    if (parsed?.slot === "BOWL2" || parsed?.slot === "BOWL") {
      weeks.add(ESPN_POSTSEASON_WEEK);
      weeks.add(ESPN_BOWL2_POSTSEASON_WEEK);
    } else {
      weeks.add(ESPN_POSTSEASON_WEEK);
    }
  }
  return weeks;
}

export function buildScoreboardFetchTargets(
  weekNumbers: Iterable<number>,
  postseasonEspnWeeks: Iterable<number>
): ScoreboardFetchTarget[] {
  const weeks = [...new Set([...weekNumbers].map((n) => espnScoreboardWeek(n)))]
    .filter((n) => Number.isFinite(n) && n > 0);
  const targets: ScoreboardFetchTarget[] =
    weeks.length === 0 ? [{ seasonType: 2 }] : weeks.map((week) => ({ week, seasonType: 2 }));
  for (const week of [...new Set(postseasonEspnWeeks)].filter((n) => Number.isFinite(n) && n > 0)) {
    targets.push({ week, seasonType: BOWL_SEASON_TYPE });
  }
  return targets;
}

export type SummaryFallbackLog = {
  info?: (message: string, data?: Record<string, unknown>) => void;
  warn?: (message: string, data?: Record<string, unknown>) => void;
};

const DEFAULT_SUMMARY_CONCURRENCY = 4;
const DEFAULT_SUMMARY_TIMEOUT_MS = 8_000;

/**
 * Fetches ESPN per-game summaries for slate event ids missing from the scoreboard
 * map. Failures are logged and ignored so the scoring pass can continue.
 */
export async function fillMissingEspnEventsFromSummaries(
  requiredIds: Iterable<string>,
  byId: Map<string, EspnEvent>,
  options?: {
    concurrency?: number;
    timeoutMs?: number;
    fetchSummary?: (eventId: string, timeoutMs: number) => Promise<EspnEvent | null>;
    log?: SummaryFallbackLog;
  }
): Promise<{ attempted: number; filled: number; failed: number }> {
  const missing: string[] = [];
  for (const raw of requiredIds) {
    const id = typeof raw === "string" ? raw.trim() : "";
    if (!id || byId.has(id)) continue;
    if (!missing.includes(id)) missing.push(id);
  }
  if (missing.length === 0) return { attempted: 0, filled: 0, failed: 0 };

  const concurrency = Math.max(1, options?.concurrency ?? DEFAULT_SUMMARY_CONCURRENCY);
  const timeoutMs = options?.timeoutMs ?? DEFAULT_SUMMARY_TIMEOUT_MS;
  const fetchSummary =
    options?.fetchSummary ??
    ((eventId: string, ms: number) => fetchEspnEventSummary(eventId, { timeoutMs: ms }));

  let filled = 0;
  let failed = 0;
  for (let i = 0; i < missing.length; i += concurrency) {
    const batch = missing.slice(i, i + concurrency);
    const results = await Promise.all(
      batch.map(async (eventId) => {
        try {
          return { eventId, event: await fetchSummary(eventId, timeoutMs) };
        } catch {
          return { eventId, event: null as EspnEvent | null };
        }
      })
    );
    for (const { eventId, event } of results) {
      if (event?.competitions?.length) {
        byId.set(eventId, event.id ? event : { ...event, id: eventId });
        filled += 1;
      } else {
        failed += 1;
        options?.log?.warn?.("espn_summary_fallback_miss", { espnEventId: eventId });
      }
    }
  }
  options?.log?.info?.("espn_summary_fallback", {
    attempted: missing.length,
    filled,
    failed,
  });
  return { attempted: missing.length, filled, failed };
}

type WeekGamesRef = {
  collection: (name: string) => {
    get: () => Promise<{ docs: Array<{ data: () => Record<string, unknown> }> }>;
  };
};

/** ESPN event ids on active scoring-week slates (for summary backfill). */
export async function collectSlateEspnEventIds(scoringWeekRefs: WeekGamesRef[]): Promise<Set<string>> {
  const ids = new Set<string>();
  await Promise.all(
    scoringWeekRefs.map(async (weekRef) => {
      const gamesSnap = await weekRef.collection("games").get();
      for (const doc of gamesSnap.docs) {
        const espnEventId = doc.data().espnEventId;
        if (typeof espnEventId === "string" && espnEventId.trim().length > 0) {
          ids.add(espnEventId.trim());
        }
      }
    })
  );
  return ids;
}
