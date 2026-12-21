import { describe, expect, it } from "vitest";
import type { EspnEvent } from "./espn";
import {
  catalogSpreadSyncPatch,
  openForCatalogTeamRefresh,
  removedRealTeamIds,
  teamFieldsRefreshPatch,
} from "./bowlCatalogSync";
import { isUnsetLeagueSpread, isUnsetLockedSpread } from "./spreadLock";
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

  it("teamFieldsRefreshPatch refreshes TBD teams when scheduled game has ESPN placeholder 0-0", () => {
    const stored = {
      homeTeamId: "-1",
      homeTeamName: "TBD",
      awayTeamId: "-2",
      awayTeamName: "TBD",
      homeScore: 0,
      awayScore: 0,
      status: "scheduled",
      teamsPending: true,
    };
    const payload = {
      homeTeamId: "194",
      homeTeamName: "Ohio State",
      homeTeamAbbreviation: "OSU",
      homeTeamLogoURL: "https://example.com/osu.png",
      awayTeamId: "251",
      awayTeamName: "Texas",
      awayTeamAbbreviation: "TEX",
      awayTeamLogoURL: "https://example.com/tex.png",
      teamsPending: false,
      isPlayoff: true,
      playoffRound: "semifinal",
      eventNote: "CFP",
    };
    const patch = teamFieldsRefreshPatch(stored, payload, true);
    expect(patch?.homeTeamId).toBe("194");
    expect(patch?.awayTeamId).toBe("251");
    expect(patch?.teamsPending).toBe(false);
  });

  it("teamFieldsRefreshPatch still locks orientation for in-progress games", () => {
    const stored = {
      homeTeamId: "26",
      homeTeamName: "UCLA",
      awayTeamId: "84",
      awayTeamName: "Indiana",
      homeScore: 0,
      awayScore: 0,
      status: "inProgress",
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
      isPlayoff: false,
      playoffRound: null,
      eventNote: null,
    };
    const patch = teamFieldsRefreshPatch(stored, payload, true);
    expect(patch?.homeTeamId).toBeUndefined();
    expect(patch?.awayTeamId).toBeUndefined();
  });

  it("teamFieldsRefreshPatch still locks orientation for final and non-zero scores", () => {
    const finalStored = {
      homeTeamId: "h",
      homeTeamName: "Home",
      awayTeamId: "a",
      awayTeamName: "Away",
      homeScore: 0,
      awayScore: 0,
      status: "final",
    };
    const scheduledNonZero = {
      homeTeamId: "h",
      homeTeamName: "Home",
      awayTeamId: "a",
      awayTeamName: "Away",
      homeScore: 7,
      awayScore: 0,
      status: "scheduled",
    };
    const swapPayload = {
      homeTeamId: "a",
      homeTeamName: "Away",
      homeTeamAbbreviation: "A",
      homeTeamLogoURL: null,
      awayTeamId: "h",
      awayTeamName: "Home",
      awayTeamAbbreviation: "H",
      awayTeamLogoURL: null,
      teamsPending: false,
      isPlayoff: false,
      playoffRound: null,
      eventNote: null,
    };
    expect(teamFieldsRefreshPatch(finalStored, swapPayload, true)?.homeTeamId).toBeUndefined();
    expect(teamFieldsRefreshPatch(scheduledNonZero, swapPayload, true)?.homeTeamId).toBeUndefined();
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

  it("catalogSpreadSyncPatch fills unset spread from ESPN and preserves commissioner lines", () => {
    const payload = {
      homeTeamId: "2390",
      awayTeamId: "254",
      teamsPending: false,
      spread: 1.5,
      spreadTeamId: "254",
    };
    expect(
      catalogSpreadSyncPatch({ spread: 0, spreadTeamId: "-1" }, payload, { fillLockedSpread: false })
    ).toEqual({ spread: 1.5, spreadTeamId: "254" });
    expect(
      catalogSpreadSyncPatch({ spread: 0, spreadTeamId: "254" }, payload, { fillLockedSpread: false })
    ).toEqual({ spread: 1.5, spreadTeamId: "254" });
    expect(
      catalogSpreadSyncPatch({ spread: 3, spreadTeamId: "home" }, payload, { fillLockedSpread: false })
    ).toBeNull();
    expect(
      catalogSpreadSyncPatch({ spread: 0, spreadTeamId: "-1" }, { ...payload, spread: 0 }, {
        fillLockedSpread: false,
      })
    ).toBeNull();
  });

  it("catalogSpreadSyncPatch fills unset lockedSpread on locked weeks", () => {
    const payload = {
      homeTeamId: "87",
      awayTeamId: "2294",
      teamsPending: false,
      spread: 9.5,
      spreadTeamId: "87",
    };
    expect(
      catalogSpreadSyncPatch(
        { spread: 0, spreadTeamId: "-1", lockedSpread: 0, lockedSpreadTeamId: "-1" },
        payload,
        { fillLockedSpread: true }
      )
    ).toEqual({
      spread: 9.5,
      spreadTeamId: "87",
      lockedSpread: 9.5,
      lockedSpreadTeamId: "87",
    });
    expect(
      catalogSpreadSyncPatch(
        { spread: 4, spreadTeamId: "201", lockedSpread: 4, lockedSpreadTeamId: "201" },
        payload,
        { fillLockedSpread: true }
      )
    ).toBeNull();
  });

  it("openForCatalogTeamRefresh allows locked-week TBD refresh before kickoff", () => {
    const future = Date.now() + 86_400_000;
    const week = { status: "locked" };
    const scheduled = {
      kickoff: { toMillis: () => future },
      status: "scheduled",
      homeScore: 0,
      awayScore: 0,
      teamsPending: true,
    };
    expect(openForCatalogTeamRefresh(week, scheduled, "g1", Date.now())).toBe(true);
    expect(
      openForCatalogTeamRefresh(week, { ...scheduled, status: "inProgress", homeScore: 7 }, "g1", Date.now())
    ).toBe(false);
    expect(
      openForCatalogTeamRefresh(week, { ...scheduled, kickoff: { toMillis: () => Date.now() - 1000 } }, "g1", Date.now())
    ).toBe(false);
  });

  it("isUnsetLeagueSpread and isUnsetLockedSpread treat zero magnitude as placeholder", () => {
    expect(isUnsetLeagueSpread({ spread: 0 })).toBe(true);
    expect(isUnsetLeagueSpread({ spread: 2.5 })).toBe(false);
    expect(isUnsetLockedSpread({ lockedSpread: 0, lockedSpreadTeamId: "-1" })).toBe(true);
    expect(isUnsetLockedSpread({ lockedSpread: 4, lockedSpreadTeamId: "201" })).toBe(false);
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