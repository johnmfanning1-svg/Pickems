import { beforeEach, describe, expect, it, vi } from "vitest";
import type { EspnEvent } from "./espn";

const batchUpdate = vi.fn();
const batchSet = vi.fn();
const batchDelete = vi.fn();
const batchCommit = vi.fn().mockResolvedValue(undefined);
const gameUpdate = vi.fn();
const gameSet = vi.fn();
const picksDocs: Array<{ id: string; ref: { id: string }; data: () => Record<string, unknown> }> =
  [];
let existingGames: Array<{ id: string; data: Record<string, unknown> }> = [];

function makeMockRef(id: string) {
  return { id, path: `games/${id}` };
}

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

const mockWeekRef = {
  id: "2026-BOWL",
  firestore: {
    batch: () => ({
      set: batchSet,
      update: (ref: { id: string }, payload: Record<string, unknown>) => {
        batchUpdate(ref, payload);
        if (ref.id.startsWith("pick-")) gameUpdate(ref, payload);
      },
      delete: batchDelete,
      commit: batchCommit,
    }),
  },
  collection: (name: string) => {
    if (name === "games") {
      return {
        doc: (gameId: string) => ({
          id: gameId,
          ...makeMockRef(gameId),
          set: gameSet,
          update: gameUpdate,
        }),
        get: async () => ({
          docs: existingGames.map((g) => ({
            id: g.id,
            ref: makeMockRef(g.id),
            data: () => g.data,
          })),
          size: existingGames.length,
        }),
      };
    }
    if (name === "picks") {
      return {
        get: async () => ({
          docs: picksDocs,
          empty: picksDocs.length === 0,
        }),
      };
    }
    if (name === "gameLock") {
      return {
        doc: () => ({
          set: vi.fn().mockResolvedValue(undefined),
        }),
      };
    }
    return {};
  },
  set: vi.fn().mockResolvedValue(undefined),
};

import { syncBowlCatalogSlate } from "./bowlCatalogSync";

function espnTeamEvent(
  id: string,
  home: { id: string; name: string },
  away: { id: string; name: string }
): EspnEvent {
  return {
    id,
    date: "2027-01-01T20:00:00.000Z",
    competitions: [
      {
        competitors: [
          { id: "1", homeAway: "home", team: { id: home.id, displayName: home.name, abbreviation: "H" } },
          { id: "2", homeAway: "away", team: { id: away.id, displayName: away.name, abbreviation: "A" } },
        ],
      },
    ],
  };
}

describe("syncBowlCatalogSlate pick retention", () => {
  const weekData = {
    bowlFullSlate: true,
    slateSource: "bowlCatalog",
    status: "picking",
    pickLockMode: "rolling",
  };

  beforeEach(() => {
    batchUpdate.mockClear();
    batchSet.mockClear();
    batchDelete.mockClear();
    batchCommit.mockClear();
    gameUpdate.mockClear();
    gameSet.mockClear();
    picksDocs.length = 0;
    existingGames = [];
  });

  it("logo-only refresh does not delete member picks", async () => {
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "ohio",
          homeTeamName: "Ohio State",
          awayTeamId: "texas",
          awayTeamName: "Texas",
          homeTeamLogoURL: "old.png",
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

    const catalog = [
      espnTeamEvent("g1", { id: "ohio", name: "Ohio State" }, { id: "texas", name: "Texas" }),
    ];
    (catalog[0].competitions![0].competitors![0].team as { logo?: string }).logo = "new.png";

    await syncBowlCatalogSlate(
      mockWeekRef as never,
      "2026-BOWL",
      weekData,
      catalog
    );

    const pickDeletes = batchUpdate.mock.calls.filter(
      ([ref, payload]) => ref.id === "pick-u1" && Object.values(payload).some((v) => v && typeof v === "object" && "__delete" in v)
    );
    expect(pickDeletes).toHaveLength(0);
  });

  it("refreshes TBD teams when catalog has teams despite scheduled 0-0 on stored game", async () => {
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "-1",
          homeTeamName: "TBD",
          awayTeamId: "-2",
          awayTeamName: "TBD",
          kickoff: { toMillis: () => Date.parse("2027-01-01T20:00:00.000Z") },
          status: "scheduled",
          homeScore: 0,
          awayScore: 0,
          teamsPending: true,
        },
      },
    ];

    const catalog = [
      espnTeamEvent("g1", { id: "ohio", name: "Ohio State" }, { id: "texas", name: "Texas" }),
    ];

    await syncBowlCatalogSlate(
      mockWeekRef as never,
      "2026-BOWL",
      weekData,
      catalog
    );

    const gamePatches = batchUpdate.mock.calls.filter(([ref]) => ref.id === "g1");
    expect(gamePatches.length).toBeGreaterThan(0);
    const patch = gamePatches[0][1] as Record<string, unknown>;
    expect(patch.homeTeamId).toBe("ohio");
    expect(patch.awayTeamId).toBe("texas");
    expect(patch.teamsPending).toBe(false);
  });

  it("does not overwrite teams for an in-progress game", async () => {
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "ohio",
          homeTeamName: "Ohio State",
          awayTeamId: "texas",
          awayTeamName: "Texas",
          kickoff: { toMillis: () => Date.parse("2027-01-01T20:00:00.000Z") },
          status: "inProgress",
          homeScore: 7,
          awayScore: 3,
          teamsPending: false,
        },
      },
    ];

    const catalog = [
      espnTeamEvent("g1", { id: "miami", name: "Miami" }, { id: "texas", name: "Texas" }),
    ];

    await syncBowlCatalogSlate(
      mockWeekRef as never,
      "2026-BOWL",
      weekData,
      catalog
    );

    const gamePatches = batchUpdate.mock.calls.filter(
      ([ref, payload]) => ref.id === "g1" && "homeTeamId" in payload
    );
    expect(gamePatches).toHaveLength(0);
  });

  it("placeholder-to-real refresh does not delete member picks", async () => {
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "-2",
          homeTeamName: "TBD",
          awayTeamId: "texas",
          awayTeamName: "Texas",
          kickoff: { toMillis: () => Date.parse("2027-01-01T20:00:00.000Z") },
          status: "scheduled",
          teamsPending: true,
        },
      },
    ];
    picksDocs.push({
      id: "u1",
      ref: { id: "pick-u1" },
      data: () => ({ picks: { g1: "texas" } }),
    });

    const catalog = [
      espnTeamEvent("g1", { id: "ohio", name: "Ohio State" }, { id: "texas", name: "Texas" }),
    ];

    await syncBowlCatalogSlate(
      mockWeekRef as never,
      "2026-BOWL",
      weekData,
      catalog
    );

    const pickDeletes = batchUpdate.mock.calls.filter(
      ([ref]) => ref.id === "pick-u1"
    );
    expect(pickDeletes).toHaveLength(0);
  });

  it("deletes picks only for a removed real team via FieldValue.delete", async () => {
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
    picksDocs.push(
      {
        id: "u1",
        ref: { id: "pick-u1" },
        data: () => ({ picks: { g1: "ohio" } }),
      },
      {
        id: "u2",
        ref: { id: "pick-u2" },
        data: () => ({ picks: { g1: "texas" } }),
      }
    );

    const catalog = [
      espnTeamEvent("g1", { id: "miami", name: "Miami" }, { id: "texas", name: "Texas" }),
    ];

    await syncBowlCatalogSlate(
      mockWeekRef as never,
      "2026-BOWL",
      weekData,
      catalog
    );

    const u1Deletes = batchUpdate.mock.calls.filter(([ref]) => ref.id === "pick-u1");
    const u2Deletes = batchUpdate.mock.calls.filter(([ref]) => ref.id === "pick-u2");
    expect(u1Deletes).toHaveLength(1);
    expect(u1Deletes[0][1]).toEqual({ "picks.g1": { __delete: true } });
    expect(u2Deletes).toHaveLength(0);
    expect(batchCommit).toHaveBeenCalled();
  });
});