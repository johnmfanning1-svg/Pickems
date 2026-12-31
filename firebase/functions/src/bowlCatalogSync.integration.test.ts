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
          batchUpdate(ref, payload);
          gameUpdate(ref, payload);
        },
      };
      await fn(txn);
    },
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

function espnTeamEvent(
  id: string,
  home: { id: string; name: string },
  away: { id: string; name: string },
  odds?: { spread: number; favorite: "home" | "away" }
): EspnEvent {
  const competition: NonNullable<EspnEvent["competitions"]>[number] = {
    competitors: [
      { id: "1", homeAway: "home", team: { id: home.id, displayName: home.name, abbreviation: "H" } },
      { id: "2", homeAway: "away", team: { id: away.id, displayName: away.name, abbreviation: "A" } },
    ],
  };
  if (odds) {
    competition.odds = [
      {
        spread: odds.favorite === "home" ? -odds.spread : odds.spread,
        homeTeamOdds: { favorite: odds.favorite === "home" },
        awayTeamOdds: { favorite: odds.favorite === "away" },
      },
    ];
  }
  return {
    id,
    date: "2027-01-01T20:00:00.000Z",
    competitions: [competition],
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

  it("fills unset spread when TBD teams resolve to real teams", async () => {
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "-2",
          homeTeamName: "TBD",
          awayTeamId: "2390",
          awayTeamName: "Utah",
          kickoff: { toMillis: () => Date.parse("2027-01-01T20:00:00.000Z") },
          status: "scheduled",
          spread: 0,
          spreadTeamId: "-1",
          teamsPending: true,
        },
      },
    ];

    const catalog = [
      espnTeamEvent("g1", { id: "254", name: "Miami" }, { id: "2390", name: "Utah" }, {
        spread: 1.5,
        favorite: "home",
      }),
    ];

    await syncBowlCatalogSlate(mockWeekRef as never, "2026-BOWL", weekData, catalog);

    const patch = batchUpdate.mock.calls.find(([ref]) => ref.id === "g1")?.[1] as Record<string, unknown>;
    expect(patch?.spread).toBe(1.5);
    expect(patch?.spreadTeamId).toBe("254");
  });

  it("refreshes teams and unset locked spread on a locked week before kickoff", async () => {
    const future = Date.parse("2027-01-01T20:00:00.000Z");
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "-2",
          homeTeamName: "TBD",
          awayTeamId: "-1",
          awayTeamName: "TBD",
          kickoff: { toMillis: () => future },
          status: "scheduled",
          spread: 0,
          spreadTeamId: "-1",
          lockedSpread: 0,
          lockedSpreadTeamId: "-1",
          teamsPending: true,
        },
      },
    ];

    const lockedWeek = { ...weekData, status: "locked", weekLockAt: { toMillis: () => Date.now() - 1000 } };

    const catalog = [
      espnTeamEvent("g1", { id: "87", name: "Notre Dame" }, { id: "2294", name: "Iowa" }, {
        spread: 9.5,
        favorite: "home",
      }),
    ];

    const nowSpy = vi.spyOn(Date, "now").mockReturnValue(future - 60_000);
    try {
      await syncBowlCatalogSlate(mockWeekRef as never, "2026-BOWL", lockedWeek, catalog);
    } finally {
      nowSpy.mockRestore();
    }

    const patch = batchUpdate.mock.calls.find(([ref]) => ref.id === "g1")?.[1] as Record<string, unknown>;
    expect(patch?.awayTeamId).toBe("2294");
    expect(patch?.teamsPending).toBe(false);
    expect(patch?.spread).toBe(9.5);
    expect(patch?.lockedSpread).toBe(9.5);
    expect(patch?.lockedSpreadTeamId).toBe("87");
  });

  it("leaves in-progress games on a locked week unchanged", async () => {
    const pastKick = Date.parse("2027-01-01T18:00:00.000Z");
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "-2",
          homeTeamName: "TBD",
          awayTeamId: "87",
          awayTeamName: "Notre Dame",
          kickoff: { toMillis: () => pastKick },
          status: "inProgress",
          homeScore: 7,
          awayScore: 0,
          spread: 0,
          spreadTeamId: "-1",
          lockedSpread: 0,
          lockedSpreadTeamId: "-1",
          teamsPending: true,
        },
      },
    ];

    const lockedWeek = { ...weekData, status: "locked", weekLockAt: { toMillis: () => pastKick - 1000 } };
    const catalog = [
      espnTeamEvent("g1", { id: "87", name: "Notre Dame" }, { id: "2294", name: "Iowa" }, {
        spread: 9.5,
        favorite: "home",
      }),
    ];

    await syncBowlCatalogSlate(mockWeekRef as never, "2026-BOWL", lockedWeek, catalog);

    const teamPatches = batchUpdate.mock.calls.filter(
      ([ref, payload]) => ref.id === "g1" && ("homeTeamId" in payload || "spread" in payload)
    );
    expect(teamPatches).toHaveLength(0);
  });

  it("does not refresh teams on a locked week when ESPN swaps real teams", async () => {
    const future = Date.parse("2027-01-01T20:00:00.000Z");
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "ohio",
          homeTeamName: "Ohio State",
          awayTeamId: "texas",
          awayTeamName: "Texas",
          kickoff: { toMillis: () => future },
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
    const lockedWeek = { ...weekData, status: "locked" };
    const catalog = [
      espnTeamEvent("g1", { id: "miami", name: "Miami" }, { id: "texas", name: "Texas" }),
    ];
  const nowSpy = vi.spyOn(Date, "now").mockReturnValue(future - 60_000);
    try {
      await syncBowlCatalogSlate(mockWeekRef as never, "2026-BOWL", lockedWeek, catalog);
    } finally {
      nowSpy.mockRestore();
    }
    const teamPatches = batchUpdate.mock.calls.filter(
      ([ref, payload]) => ref.id === "g1" && "homeTeamId" in payload
    );
    expect(teamPatches).toHaveLength(0);
    const pickDeletes = batchUpdate.mock.calls.filter(([ref]) => ref.id === "pick-u1");
    expect(pickDeletes).toHaveLength(0);
  });

  it("skips writes when the game has kicked off by transaction time", async () => {
    const kickoff = Date.parse("2027-01-01T20:00:00.000Z");
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "-2",
          homeTeamName: "TBD",
          awayTeamId: "87",
          awayTeamName: "Notre Dame",
          kickoff: { toMillis: () => kickoff },
          status: "scheduled",
          spread: 0,
          spreadTeamId: "-1",
          teamsPending: true,
        },
      },
    ];
    const catalog = [
      espnTeamEvent("g1", { id: "87", name: "Notre Dame" }, { id: "2294", name: "Iowa" }, {
        spread: 9.5,
        favorite: "home",
      }),
    ];
    const syncStartSpy = vi.spyOn(Date, "now").mockReturnValue(kickoff - 60_000);
    const txnSpy = vi.spyOn(Date, "now").mockReturnValue(kickoff + 60_000);
    mockWeekRef.firestore.runTransaction = async (fn) => {
      txnSpy.mockRestore();
      const innerNow = vi.spyOn(Date, "now").mockReturnValue(kickoff + 60_000);
      const txn = {
        get: async (ref: { id: string }) => {
          const row = existingGames.find((e) => e.id === ref.id);
          if (!row) return { exists: false, data: () => ({}) };
          return { exists: true, data: () => ({ ...row.data }) };
        },
        update: (ref: { id: string }, payload: Record<string, unknown>) => {
          const row = existingGames.find((e) => e.id === ref.id);
          if (row) Object.assign(row.data, payload);
          batchUpdate(ref, payload);
        },
      };
      try {
        await fn(txn);
      } finally {
        innerNow.mockRestore();
      }
    };
    try {
      await syncBowlCatalogSlate(mockWeekRef as never, "2026-BOWL", weekData, catalog);
    } finally {
      syncStartSpy.mockRestore();
    }
    const gamePatches = batchUpdate.mock.calls.filter(
      ([ref, payload]) => ref.id === "g1" && ("homeTeamId" in payload || "spread" in payload)
    );
    expect(gamePatches).toHaveLength(0);
  });

  it("txn re-read preserves a commissioner spread set after the outer games query", async () => {
    const kickoff = Date.parse("2027-01-01T20:00:00.000Z");
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "254",
          homeTeamName: "Miami",
          awayTeamId: "2390",
          awayTeamName: "Utah",
          kickoff: { toMillis: () => kickoff },
          status: "scheduled",
          spread: 0,
          spreadTeamId: "-1",
          teamsPending: false,
        },
      },
    ];
    const catalog = [
      espnTeamEvent("g1", { id: "254", name: "Miami" }, { id: "2390", name: "Utah" }, {
        spread: 1.5,
        favorite: "home",
      }),
    ];
    const originalRunTransaction = mockWeekRef.firestore.runTransaction;
    mockWeekRef.firestore.runTransaction = async (fn) => {
      const txn = {
        get: async (ref: { id: string }) => {
          const row = existingGames.find((e) => e.id === ref.id);
          if (!row) return { exists: false, data: () => ({}) };
          return {
            exists: true,
            data: () => ({ ...row.data, spread: 3, spreadTeamId: "2390" }),
          };
        },
        update: (ref: { id: string }, payload: Record<string, unknown>) => {
          const row = existingGames.find((e) => e.id === ref.id);
          if (row) Object.assign(row.data, payload);
          batchUpdate(ref, payload);
          gameUpdate(ref, payload);
        },
      };
      await fn(txn);
    };
    try {
      await syncBowlCatalogSlate(mockWeekRef as never, "2026-BOWL", weekData, catalog);
    } finally {
      mockWeekRef.firestore.runTransaction = originalRunTransaction;
    }
    const spreadPatches = batchUpdate.mock.calls.filter(
      ([ref, payload]) => ref.id === "g1" && ("spread" in payload || "spreadTeamId" in payload)
    );
    expect(spreadPatches).toHaveLength(0);
  });

  it("scopes game writes to the passed weekRef path (leagues isolated by ref)", async () => {
    const updatedPaths: string[] = [];
    const customWeekRef = {
      ...mockWeekRef,
      collection: (name: string) => {
        if (name === "games") {
          return {
            doc: (gameId: string) => ({
              id: gameId,
              path: `groups/league-a/weeks/2026-BOWL/games/${gameId}`,
              set: gameSet,
              update: gameUpdate,
            }),
            get: async () => ({
              docs: existingGames.map((g) => ({
                id: g.id,
                ref: { id: g.id, path: `groups/league-a/weeks/2026-BOWL/games/${g.id}` },
                data: () => g.data,
              })),
              size: existingGames.length,
            }),
          };
        }
        return mockWeekRef.collection(name);
      },
    };
    customWeekRef.firestore.runTransaction = async (fn) => {
      const txn = {
        get: async (ref: { id: string; path?: string }) => {
          const row = existingGames.find((e) => e.id === ref.id);
          if (!row) return { exists: false, data: () => ({}) };
          return { exists: true, data: () => ({ ...row.data }) };
        },
        update: (ref: { id: string; path?: string }, payload: Record<string, unknown>) => {
          updatedPaths.push(ref.path ?? ref.id);
          const row = existingGames.find((e) => e.id === ref.id);
          if (row) Object.assign(row.data, payload);
          batchUpdate(ref, payload);
        },
      };
      await fn(txn);
    };
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "254",
          homeTeamName: "Miami",
          awayTeamId: "2390",
          awayTeamName: "Utah",
          kickoff: { toMillis: () => Date.parse("2027-01-01T20:00:00.000Z") },
          status: "scheduled",
          spread: 0,
          spreadTeamId: "-1",
          teamsPending: false,
        },
      },
    ];
    const catalog = [
      espnTeamEvent("g1", { id: "254", name: "Miami" }, { id: "2390", name: "Utah" }, {
        spread: 1.5,
        favorite: "home",
      }),
    ];
    await syncBowlCatalogSlate(customWeekRef as never, "2026-BOWL", weekData, catalog);
    expect(updatedPaths).toEqual(["groups/league-a/weeks/2026-BOWL/games/g1"]);
  });

  it("second catalog sync pass is idempotent for spread fill", async () => {
    existingGames = [
      {
        id: "g1",
        data: {
          homeTeamId: "254",
          homeTeamName: "Miami",
          awayTeamId: "2390",
          awayTeamName: "Utah",
          kickoff: { toMillis: () => Date.parse("2027-01-01T20:00:00.000Z") },
          status: "scheduled",
          spread: 0,
          spreadTeamId: "-1",
          teamsPending: false,
        },
      },
    ];
    const catalog = [
      espnTeamEvent("g1", { id: "254", name: "Miami" }, { id: "2390", name: "Utah" }, {
        spread: 1.5,
        favorite: "home",
      }),
    ];
    await syncBowlCatalogSlate(mockWeekRef as never, "2026-BOWL", weekData, catalog);
    batchUpdate.mockClear();
    await syncBowlCatalogSlate(mockWeekRef as never, "2026-BOWL", weekData, catalog);
    const spreadPatches = batchUpdate.mock.calls.filter(
      ([ref, payload]) => ref.id === "g1" && ("spread" in payload || "lockedSpread" in payload)
    );
    expect(spreadPatches).toHaveLength(0);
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