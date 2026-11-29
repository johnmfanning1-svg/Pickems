import { describe, expect, it } from "vitest";
import type { EspnEvent } from "./espn";
import { competitionEventNote } from "./espn";
import {
  ESPN_BOWL2_POSTSEASON_WEEK,
  eventInBowlPool,
  playoffEventIdsFromCatalog,
  playoffInfo,
  resolveBowlPool,
} from "./bowlWeek";
import {
  bowlGameAllowsEspnScoreUpdate,
  filterCatalogForPool,
  slatePayloadFromEspn,
} from "./bowlCatalogSync";
import { lockSnapshotFromGames } from "./pickLock";
import { assertPickTeamsValid } from "./bowlMemberPickLogic";

function espnEvent(overrides: {
  id: string;
  headline?: string;
  homeId?: string;
  homeName?: string;
  awayId?: string;
  awayName?: string;
  date?: string;
}): EspnEvent {
  return {
    id: overrides.id,
    date: overrides.date ?? "2026-12-20T17:00:00.000Z",
    competitions: [
      {
        notes: overrides.headline ? [{ type: "event", headline: overrides.headline }] : [],
        competitors: [
          {
            id: "1",
            homeAway: "home",
            team: {
              id: overrides.homeId ?? "h1",
              displayName: overrides.homeName ?? "Home",
              abbreviation: "HOM",
            },
          },
          {
            id: "2",
            homeAway: "away",
            team: {
              id: overrides.awayId ?? "a1",
              displayName: overrides.awayName ?? "Away",
              abbreviation: "AWY",
            },
          },
        ],
      },
    ],
  };
}

describe("bowl pool matrix", () => {
  const nonPlayoff = espnEvent({ id: "boca", headline: "Boca Raton Bowl" });
  const playoff = espnEvent({
    id: "cfp-sf",
    headline: "College Football Playoff Semifinal at the Allstate Sugar Bowl",
  });

  it("resolveBowlPool returns null without pool rules", () => {
    expect(resolveBowlPool({ bowlSeason: { mode: "modeB", isEnabled: true } })).toBeNull();
  });

  it("eventInBowlPool respects non-playoff ids and playoff toggle", () => {
    const pool = {
      nonPlayoffEventIds: ["boca"],
      playoffInclusion: "all" as const,
    };
    const bocaInfo = playoffInfo(nonPlayoff);
    const cfpInfo = playoffInfo(playoff);
    expect(eventInBowlPool(nonPlayoff, pool, bocaInfo)).toBe(true);
    expect(eventInBowlPool(playoff, pool, cfpInfo)).toBe(true);
    expect(eventInBowlPool(espnEvent({ id: "other", headline: "Frisco Classic" }), pool, playoffInfo(espnEvent({ id: "other" })))).toBe(false);
    const nonePool = { ...pool, playoffInclusion: "none" as const };
    expect(eventInBowlPool(playoff, nonePool, cfpInfo)).toBe(false);
  });

  it("filterCatalogForPool applies commissioner selections", () => {
    const catalog = [nonPlayoff, playoff];
    const filtered = filterCatalogForPool(catalog, {
      groupRules: {
        bowlSeason: {
          bowlPoolEnabled: true,
          pool: { nonPlayoffEventIds: ["boca"], playoffInclusion: "all" },
        },
      },
    });
    expect(filtered.map((e) => e.id)).toEqual(["boca", "cfp-sf"]);
  });
});

describe("playoff detection", () => {
  it("reads ESPN competition headlines", () => {
    const event = espnEvent({
      id: "natty",
      headline: "College Football Playoff National Championship Presented by AT&T",
    });
    expect(competitionEventNote(event)).toContain("National Championship");
    const info = playoffInfo(event);
    expect(info.isPlayoff).toBe(true);
    expect(info.playoffRound).toBe("championship");
  });

  it("tags week-1 CFP games using week-999 playoff id set", () => {
    const firstRound = espnEvent({ id: "401874295", headline: "College Football Playoff First Round Game" });
    const week999Ids = playoffEventIdsFromCatalog([
      espnEvent({ id: "401874295", headline: "College Football Playoff First Round Game" }),
      espnEvent({ id: "401874322", headline: "College Football Playoff National Championship Presented by AT&T" }),
    ]);
    const sparseWeek1 = espnEvent({ id: "401874295" });
    expect(playoffInfo(sparseWeek1, { playoffEventIds: week999Ids }).isPlayoff).toBe(true);
    expect(ESPN_BOWL2_POSTSEASON_WEEK).toBe(999);
  });
});

describe("placeholder refresh", () => {
  it("builds pending slate rows for TBD teams", () => {
    const pending = espnEvent({
      id: "boca",
      headline: "Boca Raton Bowl",
      homeId: "-1",
      homeName: "TBD",
      awayId: "-2",
      awayName: "TBD",
    });
    const payload = slatePayloadFromEspn(pending, playoffInfo(pending));
    expect(payload?.teamsPending).toBe(true);
    expect(payload?.homeTeamId).toBe("-1");
  });

  it("counts PPP-style placeholder refresh when teams assign", () => {
    const before = slatePayloadFromEspn(
      espnEvent({
        id: "boca",
        homeId: "-1",
        homeName: "TBD",
        awayId: "-2",
        awayName: "TBD",
      }),
      playoffInfo(espnEvent({ id: "boca" }))
    );
    const after = slatePayloadFromEspn(
      espnEvent({
        id: "boca",
        homeId: "99",
        homeName: "SMU",
        awayId: "100",
        awayName: "Arizona State",
      }),
      playoffInfo(espnEvent({ id: "boca" }))
    );
    expect(before?.teamsPending).toBe(true);
    expect(after?.teamsPending).toBe(false);
  });
});

describe("pickLock bowl full slate", () => {
  it("uncaps gameIds and gameKickoffs for bowlFullSlate", () => {
    const base = Date.parse("2026-12-13T17:00:00Z");
    const games = Array.from({ length: 25 }, (_, index) => ({
      id: `g${index}`,
      kickoff: new Date(base + index * 86_400_000),
    }));
    const snap = lockSnapshotFromGames(games, "firstKickoff", { bowlFullSlate: true });
    expect((snap.gameIds as string[]).length).toBe(25);
    expect(Object.keys(snap.gameKickoffs as object).length).toBe(25);
  });
});

describe("callable validation", () => {
  it("rejects placeholder and off-slate team ids", () => {
    const games = new Map([
      [
        "g1",
        {
          id: "g1",
          homeTeamId: "h",
          awayTeamId: "a",
          homeTeamName: "Home",
          awayTeamName: "Away",
        },
      ],
    ]);
    expect(() => assertPickTeamsValid({ g1: "-1" }, games)).toThrow(/placeholder/);
    expect(() => assertPickTeamsValid({ g1: "wrong" }, games)).toThrow(/must be one of/);
    expect(() =>
      assertPickTeamsValid(
        { g1: "h" },
        new Map([
          [
            "g1",
            {
              id: "g1",
              homeTeamId: "-1",
              awayTeamId: "-2",
              homeTeamName: "TBD",
              awayTeamName: "TBD",
              teamsPending: true,
            },
          ],
        ])
      )
    ).toThrow(/both teams are set/);
  });
});

describe("championship not scored early", () => {
  it("blocks ESPN score apply before kickoff", () => {
    const future = Date.now() + 7 * 86_400_000;
    expect(
      bowlGameAllowsEspnScoreUpdate(
        { playoffRound: "championship", kickoff: future, teamsPending: false, status: "scheduled" },
        Date.now()
      )
    ).toBe(false);
    expect(
      bowlGameAllowsEspnScoreUpdate(
        { playoffRound: "championship", kickoff: Date.now() - 1000, teamsPending: false, status: "inProgress" },
        Date.now()
      )
    ).toBe(true);
  });
});