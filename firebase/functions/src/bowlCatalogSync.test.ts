import { describe, expect, it } from "vitest";
import type { EspnEvent } from "./espn";
import { removedRealTeamIds, teamFieldsRefreshPatch } from "./bowlCatalogSync";
import { isBowlFullSlateWeek } from "./bowlWeek";

describe("bowlCatalogSync guards", () => {
  it("full slate requires 2026-BOWL week id", () => {
    expect(
      isBowlFullSlateWeek({ bowlFullSlate: true, slateSource: "bowlCatalog" }, "2026-BOWL")
    ).toBe(true);
    expect(
      isBowlFullSlateWeek({ bowlFullSlate: true, slateSource: "bowlCatalog" }, "2026-BOWL1")
    ).toBe(false);
  });

  it("removedRealTeamIds ignores placeholder refresh and logo-only fields", () => {
    expect(
      removedRealTeamIds(
        { homeTeamId: "-2", homeTeamName: "TBD", awayTeamId: "a", awayTeamName: "Away" },
        { homeTeamId: "h", homeTeamName: "Home", awayTeamId: "a", awayTeamName: "Away" }
      ).size
    ).toBe(0);
    expect(
      removedRealTeamIds(
        { homeTeamId: "h", homeTeamName: "Home", awayTeamId: "a", awayTeamName: "Away" },
        { homeTeamId: "h", homeTeamName: "Home", awayTeamId: "a", awayTeamName: "Away", homeTeamLogoURL: "x" }
      ).size
    ).toBe(0);
    expect(
      removedRealTeamIds(
        { homeTeamId: "old", homeTeamName: "Old", awayTeamId: "a", awayTeamName: "Away" },
        { homeTeamId: "new", homeTeamName: "New", awayTeamId: "a", awayTeamName: "Away" }
      )
    ).toEqual(new Set(["old"]));
  });

  it("teamFieldsRefreshPatch skips home/away swap when scores are already recorded", () => {
    const stored = {
      homeTeamId: "26",
      homeTeamName: "UCLA",
      awayTeamId: "84",
      awayTeamName: "Indiana",
      homeScore: 24,
      awayScore: 31,
    };
    const payload = {
      homeTeamId: "84",
      homeTeamName: "Indiana",
      homeTeamAbbreviation: "IU",
      homeTeamLogoURL: null,
      awayTeamId: "26",
      awayTeamName: "UCLA",
      awayTeamAbbreviation: "UCLA",
      awayTeamLogoURL: null,
      teamsPending: false,
      isPlayoff: true,
      playoffRound: "championship",
      eventNote: "B1G",
    };
    const patch = teamFieldsRefreshPatch(stored, payload, true);
    expect(patch?.homeTeamId).toBeUndefined();
    expect(patch?.awayTeamId).toBeUndefined();
    expect(patch?.eventNote).toBe("B1G");
  });

  it("teamFieldsRefreshPatch can still update metadata without scores", () => {
    const stored = {
      homeTeamId: "26",
      awayTeamId: "84",
      eventNote: "Old",
    };
    const payload = {
      homeTeamId: "84",
      homeTeamName: "Indiana",
      homeTeamAbbreviation: "IU",
      homeTeamLogoURL: null,
      awayTeamId: "26",
      awayTeamName: "UCLA",
      awayTeamAbbreviation: "UCLA",
      awayTeamLogoURL: null,
      teamsPending: false,
      isPlayoff: true,
      playoffRound: "championship",
      eventNote: "B1G",
    };
    const patch = teamFieldsRefreshPatch(stored, payload, true);
    expect(patch?.eventNote).toBe("B1G");
    expect(patch?.homeTeamId).toBe("84");
  });

  it("espn events carry kickoff for mirror merge", () => {
    const event: EspnEvent = {
      id: "cfp-natty",
      date: "2027-01-25T01:30:00.000Z",
      competitions: [
        {
          competitors: [
            {
              id: "1",
              homeAway: "home",
              team: { id: "h", displayName: "Home", abbreviation: "HOM" },
            },
            {
              id: "2",
              homeAway: "away",
              team: { id: "a", displayName: "Away", abbreviation: "AWY" },
            },
          ],
        },
      ],
    };
    expect(event.date).toBeTruthy();
    expect(event.competitions?.[0]?.competitors?.length).toBe(2);
  });
});