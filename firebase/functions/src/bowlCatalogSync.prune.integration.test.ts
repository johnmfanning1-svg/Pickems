import { beforeEach, describe, expect, it, vi } from "vitest";
import type { EspnEvent } from "./espn";
import { logger } from "firebase-functions";

const batchDelete = vi.fn();
const batchCommit = vi.fn().mockImplementation(async () => {
  for (const ref of pendingDeletes) {
    deletedGameIds.add(ref.id);
  }
  pendingDeletes.length = 0;
});
const pendingDeletes: Array<{ id: string }> = [];
const deletedGameIds = new Set<string>();

const batchSet = vi.fn();
const batchUpdate = vi.fn();

let existingGames: Array<{ id: string; data: Record<string, unknown> }> = [];
let picksDocs: Array<{ id: string; ref: { id: string }; data: () => Record<string, unknown> }> = [];

vi.mock("firebase-functions", () => ({
  logger: { warn: vi.fn(), info: vi.fn(), error: vi.fn() },
}));

vi.mock("firebase-admin/firestore", async (importOriginal) => {
  const actual = await importOriginal<typeof import("firebase-admin/firestore")>();
  return {
    ...actual,
    FieldValue: {
      delete: () => ({ __delete: true }),
      serverTimestamp: () => ({ __serverTimestamp: true }),
    },
    Timestamp: {
      fromMillis: (ms: number) => ({ toMillis: () => ms, _ms: ms }),
      now: () => ({ toMillis: () => Date.now() }),
    },
  };
});

function gameRef(id: string) {
  return { id, path: `games/${id}` };
}

const mockWeekRef = {
  id: "2026-BOWL",
  firestore: {
    runTransaction: async (fn: (txn: {
      get: (ref: { id: string }) => Promise<{ exists: boolean; data: () => Record<string, unknown> }>;
      update: (ref: { id: string }, payload: Record<string, unknown>) => void;
    }) => Promise<void>) => {
      const txn = {
        get: async (ref: { id: string }) => {
          const row = existingGames.find((e) => e.id === ref.id);
          if (!row || deletedGameIds.has(ref.id)) return { exists: false, data: () => ({}) };
          return { exists: true, data: () => ({ ...row.data }) };
        },
        update: (ref: { id: string }, payload: Record<string, unknown>) => {
          const row = existingGames.find((e) => e.id === ref.id);
          if (row) Object.assign(row.data, payload);
          batchUpdate(ref, payload);
        },
      };
      await fn(txn);
    },
    batch: () => ({
      set: batchSet,
      update: batchUpdate,
      delete: (ref: { id: string }) => {
        pendingDeletes.push(ref);
        batchDelete(ref);
      },
      commit: batchCommit,
    }),
  },
  collection: (name: string) => {
    if (name === "games") {
      return {
        doc: (gameId: string) => ({
          id: gameId,
          ...gameRef(gameId),
        }),
        get: async () => ({
          docs: existingGames
            .filter((g) => !deletedGameIds.has(g.id))
            .map((g) => ({
              id: g.id,
              ref: gameRef(g.id),
              data: () => g.data,
            })),
        }),
      };
    }
    if (name === "picks") {
      return {
        get: async () => ({ docs: picksDocs, empty: picksDocs.length === 0 }),
      };
    }
    if (name === "gameLock") {
      return {
        doc: () => ({
          get: async () => ({ exists: false, data: () => ({}) }),
          set: vi.fn().mockResolvedValue(undefined),
        }),
      };
    }
    return {};
  },
  set: vi.fn().mockResolvedValue(undefined),
};

import { syncBowlCatalogSlate } from "./bowlCatalogSync";

function espnBowl(
  id: string,
  headline: string,
  home = { id: "h1", name: "Home" },
  away = { id: "a1", name: "Away" }
): EspnEvent {
  return {
    id,
    date: "2027-01-15T20:00:00.000Z",
    competitions: [
      {
        notes: [{ type: "event", headline }],
        competitors: [
          { id: "1", homeAway: "home", team: { id: home.id, displayName: home.name, abbreviation: "H" } },
          { id: "2", homeAway: "away", team: { id: away.id, displayName: away.name, abbreviation: "A" } },
        ],
      },
    ],
  };
}

const weekData = {
  bowlFullSlate: true,
  slateSource: "bowlCatalog",
  status: "picking",
  pickLockMode: "rolling",
};

const poolRules = {
  bowlSeason: {
    bowlPoolEnabled: true,
    pool: { nonPlayoffEventIds: ["boca"], playoffInclusion: "none" as const },
  },
};

describe("syncBowlCatalogSlate prune", () => {
  beforeEach(() => {
    batchDelete.mockClear();
    batchCommit.mockClear();
    batchSet.mockClear();
    vi.mocked(logger.warn).mockClear();
    pendingDeletes.length = 0;
    deletedGameIds.clear();
    existingGames = [];
    picksDocs = [];
  });

  it("deletes pool-excluded games in catalog when there are no picks", async () => {
    existingGames = [
      {
        id: "boca",
        data: {
          kickoff: { toMillis: () => Date.parse("2027-01-15T20:00:00.000Z") },
          status: "scheduled",
        },
      },
      {
        id: "frisco",
        data: {
          kickoff: { toMillis: () => Date.parse("2027-01-15T22:00:00.000Z") },
          status: "scheduled",
        },
      },
    ];
    const catalog = [
      espnBowl("boca", "Boca Raton Bowl"),
      espnBowl("frisco", "Frisco Bowl"),
    ];

    const result = await syncBowlCatalogSlate(
      mockWeekRef as never,
      "2026-BOWL",
      weekData,
      catalog,
      { groupRules: poolRules }
    );

    expect(result?.pruned).toBe(1);
    expect(batchDelete).toHaveBeenCalledWith(expect.objectContaining({ id: "frisco" }));
    expect(deletedGameIds.has("boca")).toBe(false);
  });

  it("keeps pool-excluded games that have member picks", async () => {
    existingGames = [
      {
        id: "frisco",
        data: {
          homeTeamId: "h",
          awayTeamId: "a",
          kickoff: { toMillis: () => Date.parse("2027-01-15T22:00:00.000Z") },
          status: "scheduled",
        },
      },
    ];
    picksDocs.push({
      id: "u1",
      ref: { id: "pick-u1" },
      data: () => ({ picks: { frisco: "h" } }),
    });
    const catalog = [espnBowl("boca", "Boca Raton Bowl"), espnBowl("frisco", "Frisco Bowl")];

    const result = await syncBowlCatalogSlate(
      mockWeekRef as never,
      "2026-BOWL",
      weekData,
      catalog,
      { groupRules: poolRules }
    );

    expect(result?.pruned).toBe(0);
    expect(batchDelete).not.toHaveBeenCalledWith(expect.objectContaining({ id: "frisco" }));
    expect(deletedGameIds.has("frisco")).toBe(false);
  });

  it("keeps slate games missing from ESPN catalog this run", async () => {
    existingGames = [
      {
        id: "stale-feed",
        data: {
          kickoff: { toMillis: () => Date.parse("2027-01-10T20:00:00.000Z") },
          status: "scheduled",
        },
      },
    ];
    const catalog = [espnBowl("boca", "Boca Raton Bowl")];

    const result = await syncBowlCatalogSlate(
      mockWeekRef as never,
      "2026-BOWL",
      weekData,
      catalog,
      { groupRules: poolRules }
    );

    expect(result?.pruned).toBe(0);
    expect(batchDelete).not.toHaveBeenCalled();
    expect(deletedGameIds.has("stale-feed")).toBe(false);
    expect(vi.mocked(logger.warn)).toHaveBeenCalledWith(
      "bowlCatalogSync: slate games missing from ESPN catalog this pass",
      expect.objectContaining({ weekId: "2026-BOWL", count: 1 })
    );
  });
});