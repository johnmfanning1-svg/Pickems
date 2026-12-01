import { describe, it, expect, vi, beforeEach } from "vitest";
import type { EspnEvent } from "./espn";

const weekSet = vi.fn();
const weekGet = vi.fn();
const gameSet = vi.fn();
const gameGet = vi.fn();

vi.mock("firebase-admin/firestore", () => ({
  getFirestore: () => ({
    collection: () => ({
      doc: () => ({
        collection: () => ({
          doc: () => ({
            collection: () => ({
              get: gameGet,
              doc: () => ({ set: gameSet }),
            }),
            get: weekGet,
            set: weekSet,
          }),
        }),
      }),
    }),
  }),
  Timestamp: {
    fromMillis: (ms: number) => ({ toMillis: () => ms }),
  },
}));

import { materializePickAllEligibleGames } from "./pickAllEligible";

describe("materializePickAllEligibleGames", () => {
  const now = Date.parse("2026-12-04T00:00:00.000Z");

  beforeEach(() => {
    weekSet.mockReset();
    gameSet.mockReset();
    weekGet.mockReset();
    gameGet.mockReset();
    weekGet.mockResolvedValue({ data: () => ({}) });
    gameGet.mockResolvedValue({ docs: [], size: 0, map: () => [], empty: true });
  });

  const sampleEvent = (id: string, offsetMs: number): EspnEvent => ({
    id,
    date: new Date(now + offsetMs).toISOString(),
    competitions: [
      {
        competitors: [
          {
            id: "1",
            homeAway: "home",
            team: { id: "1", displayName: "Army", abbreviation: "ARMY" },
          },
          {
            id: "2",
            homeAway: "away",
            team: { id: "2", displayName: "Navy", abbreviation: "NAVY" },
          },
        ],
        status: { type: { state: "pre" } },
        odds: [{ spread: 0, homeTeamOdds: { favorite: true } }],
      },
    ],
  });

  it("skips week flag writes when pick-all was explicitly disabled", async () => {
    weekGet.mockResolvedValue({ data: () => ({ pickAllEligibleSlate: false }) });
    const written = await materializePickAllEligibleGames("g", "2026-W15", [sampleEvent("g1", 3_600_000)], now);
    expect(written).toBe(0);
    expect(weekSet).not.toHaveBeenCalled();
    expect(gameSet).not.toHaveBeenCalled();
  });

  it("writes full game doc shape and spread-0 fallback", async () => {
    await materializePickAllEligibleGames("g", "2026-W15", [sampleEvent("g1", 3_600_000)], now);
    expect(gameSet).toHaveBeenCalledTimes(1);
    const payload = gameSet.mock.calls[0][0] as Record<string, unknown>;
    expect(payload.id).toBe("g1");
    expect(payload.espnEventId).toBe("g1");
    expect(payload.spread).toBe(0);
    expect(payload.homeScore).toBeNull();
    expect(weekSet).toHaveBeenCalled();
  });

  it("writes ESPN team logo URLs when present", async () => {
    const withLogos: EspnEvent = {
      ...sampleEvent("g2", 3_600_000),
      competitions: [
        {
          competitors: [
            {
              id: "1",
              homeAway: "home",
              team: {
                id: "1",
                displayName: "Army",
                abbreviation: "ARMY",
                logo: "https://cdn.example/army.png",
              },
            },
            {
              id: "2",
              homeAway: "away",
              team: {
                id: "2",
                displayName: "Navy",
                abbreviation: "NAVY",
                logo: "https://cdn.example/navy.png",
              },
            },
          ],
          status: { type: { state: "pre" } },
          odds: [{ spread: 0, homeTeamOdds: { favorite: true } }],
        },
      ],
    };
    await materializePickAllEligibleGames("g", "2026-W15", [withLogos], now);
    const payload = gameSet.mock.calls[0][0] as Record<string, unknown>;
    expect(payload.homeTeamLogoURL).toBe("https://cdn.example/army.png");
    expect(payload.awayTeamLogoURL).toBe("https://cdn.example/navy.png");
  });

  it("falls back to ESPN NCAA CDN when logo missing", async () => {
    await materializePickAllEligibleGames("g", "2026-W15", [sampleEvent("g3", 3_600_000)], now);
    const payload = gameSet.mock.calls[0][0] as Record<string, unknown>;
    expect(payload.homeTeamLogoURL).toBe("https://a.espncdn.com/i/teamlogos/ncaa/500/1.png");
    expect(payload.awayTeamLogoURL).toBe("https://a.espncdn.com/i/teamlogos/ncaa/500/2.png");
  });
});