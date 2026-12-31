import { beforeEach, describe, expect, it, vi } from "vitest";
import type { EspnEvent } from "./espn";

const batchUpdate = vi.fn();
const batchSet = vi.fn();
const batchDelete = vi.fn();
const batchCommit = vi.fn().mockResolvedValue(undefined);
const writeOrder: string[] = [];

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

let existingGames: Array<{ id: string; data: Record<string, unknown> }> = [];
let picksDocs: Array<{ id: string; ref: { id: string }; data: () => Record<string, unknown> }> = [];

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
          if (!row) return { exists: false, data: () => ({}) };
          return { exists: true, data: () => ({ ...row.data }) };
        },
        update: (ref: { id: string }, payload: Record<string, unknown>) => {
          const row = existingGames.find((e) => e.id === ref.id);
          if (row) Object.assign(row.data, payload);
          writeOrder.push("game-update");
          batchUpdate(ref, payload);
        },
      };
      await fn(txn);
    },
    batch: () => ({
      set: (...args: unknown[]) => {
        writeOrder.push("game-set");
        batchSet(...args);
      },
      update: (ref: { id: string }, payload: Record<string, unknown>) => {
        writeOrder.push(ref.id.startsWith("pick-") ? "pick-delete" : "game-update");
        batchUpdate(ref, payload);
      },
      delete: batchDelete,
      commit: batchCommit,
    }),
  },
  collection: (name: string) => {
    if (name === "games") {
      return {
        doc: (gameId: string) => ({ id: gameId, path: gameId }),
        get: async () => ({
          docs: existingGames.map((g) => ({
            id: g.id,
            ref: { id: g.id },
            data: () => g.data,
          })),
        }),
      };
    }
    if (name === "picks") {
      return { get: async () => ({ docs: picksDocs, empty: picksDocs.length === 0 }) };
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

describe("syncBowlCatalogSlate batch ordering", () => {
  const weekData = {
    bowlFullSlate: true,
    slateSource: "bowlCatalog",
    status: "picking",
    pickLockMode: "rolling",
  };

  beforeEach(() => {
    writeOrder.length = 0;
    batchUpdate.mockClear();
    batchSet.mockClear();
    batchCommit.mockClear();
    picksDocs = [];
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "ohio",
          homeTeamName: "Ohio State",
          awayTeamId: "texas",
          awayTeamName: "Texas",
          kickoff: { toMillis: () => Date.parse("2027-01-01T20:00:00.000Z") },
          status: "scheduled",
          teamsPending: false,
        },
      },
    ];
    picksDocs.push({
      id: "u1",
      ref: { id: "pick-u1" },
      data: () => ({ picks: { g1: "ohio" } }),
    });
  });

  it("applies transactional game refresh before pick deletes", async () => {
    const catalog: EspnEvent[] = [
      {
        id: "g1",
        date: "2027-01-01T20:00:00.000Z",
        competitions: [
          {
            competitors: [
              {
                id: "1",
                homeAway: "home",
                team: { id: "miami", displayName: "Miami", abbreviation: "MIA" },
              },
              {
                id: "2",
                homeAway: "away",
                team: { id: "texas", displayName: "Texas", abbreviation: "TEX" },
              },
            ],
          },
        ],
      },
    ];

    await syncBowlCatalogSlate(mockWeekRef as never, "2026-BOWL", weekData, catalog);

    const pickIdx = writeOrder.indexOf("pick-delete");
    const gameIdx = writeOrder.indexOf("game-update");
    expect(pickIdx).toBeGreaterThanOrEqual(0);
    expect(gameIdx).toBeGreaterThanOrEqual(0);
    expect(gameIdx).toBeLessThan(pickIdx);
    expect(batchCommit.mock.calls.length).toBeGreaterThanOrEqual(1);
  });
});