import { describe, expect, it, vi } from "vitest";
import type { EspnEvent } from "./espn";
import {
  bowlCatalogWeekMergePatch,
  buildCatalogGameSyncPatch,
  catalogGameLockMirrorChanged,
  materializeFirestorePatch,
  catalogLeagueSpreadUnset,
  catalogLockedSpreadUnset,
  catalogSpreadSyncPatch,
  openForCatalogTeamRefresh,
  removedRealTeamIds,
  teamFieldsRefreshPatch,
} from "./bowlCatalogSync";
import { Timestamp } from "firebase-admin/firestore";
import { gameEffectivelyLocked, hasLockedSpread } from "./spreadLock";
import { isBowlFullSlateWeek } from "./bowlWeek";

const ESPN_LINE = {
  homeTeamId: "2390",
  awayTeamId: "254",
  teamsPending: false,
  spread: 6.5,
  spreadTeamId: "254",
};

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

  it("catalogSpreadSyncPatch fills placeholder spread ids from ESPN only", () => {
    expect(catalogSpreadSyncPatch({ spread: 0, spreadTeamId: "-1" }, ESPN_LINE, { fillLockedSpread: false })).toEqual({
      spread: 6.5,
      spreadTeamId: "254",
    });
    expect(catalogSpreadSyncPatch({ spread: 0, spreadTeamId: "2390" }, ESPN_LINE, { fillLockedSpread: false })).toBeNull();
    expect(catalogSpreadSyncPatch({ spread: 3, spreadTeamId: "2390" }, ESPN_LINE, { fillLockedSpread: false })).toBeNull();
    expect(
      catalogSpreadSyncPatch({ spread: 0, spreadTeamId: "-1" }, { ...ESPN_LINE, spread: 0, spreadTeamId: "-1" }, {
        fillLockedSpread: false,
      })
    ).toBeNull();
  });

  it("catalogLockedSpreadUnset does not treat finite lockedSpread without team id as unset", () => {
    expect(catalogLockedSpreadUnset({ lockedSpread: 4 })).toBe(false);
    expect(catalogLockedSpreadUnset({ lockedSpread: 4, lockedSpreadTeamId: "" })).toBe(false);
    expect(
      catalogSpreadSyncPatch(
        { spread: 3, spreadTeamId: "2390", lockedSpread: 4 },
        {
          homeTeamId: "2390",
          awayTeamId: "254",
          teamsPending: false,
          spread: 6.5,
          spreadTeamId: "254",
        },
        { fillLockedSpread: true }
      )
    ).toBeNull();
  });

  it("catalogSpreadSyncPatch backfills missing lock snapshot from league line, not ESPN", () => {
    expect(
      catalogSpreadSyncPatch(
        { spread: 3, spreadTeamId: "2390" },
        ESPN_LINE,
        { fillLockedSpread: true }
      )
    ).toEqual({ lockedSpread: 3, lockedSpreadTeamId: "2390" });
    expect(
      catalogSpreadSyncPatch(
        { spread: 0, spreadTeamId: "-1", lockedSpread: 0, lockedSpreadTeamId: "-1" },
        { homeTeamId: "87", awayTeamId: "2294", teamsPending: false, spread: 9.5, spreadTeamId: "87" },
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
        ESPN_LINE,
        { fillLockedSpread: true }
      )
    ).toBeNull();
  });

  it("hasLockedSpread still treats locked 0 pick'em as a captured snapshot", () => {
    expect(hasLockedSpread({ lockedSpread: 0, lockedSpreadTeamId: "2390" })).toBe(true);
    expect(catalogLeagueSpreadUnset({ spreadTeamId: "2390" })).toBe(false);
    expect(catalogLockedSpreadUnset({ lockedSpread: 0, lockedSpreadTeamId: "2390" })).toBe(false);
  });

  it("openForCatalogTeamRefresh allows locked-week TBD refresh before kickoff only", () => {
    const future = Date.now() + 86_400_000;
    const kick = future;
    const week = { status: "locked" };
    const scheduled = {
      kickoff: { toMillis: () => kick },
      status: "scheduled",
      homeScore: 0,
      awayScore: 0,
      teamsPending: true,
    };
    expect(openForCatalogTeamRefresh(week, scheduled, "g1", kick - 1)).toBe(true);
    expect(openForCatalogTeamRefresh(week, scheduled, "g1", kick)).toBe(false);
    expect(
      openForCatalogTeamRefresh(week, { ...scheduled, status: "inProgress", homeScore: 7 }, "g1", kick - 1)
    ).toBe(false);
    expect(
      openForCatalogTeamRefresh(week, { ...scheduled, kickoff: { toMillis: () => Date.now() - 1000 } }, "g1", Date.now())
    ).toBe(false);
  });

  it("buildCatalogGameSyncPatch skips team refresh on locked-week real-to-real swaps", () => {
    const future = Date.now() + 86_400_000;
    const week = { status: "locked" };
    const stored = {
      homeTeamId: "194",
      homeTeamName: "Ohio State",
      awayTeamId: "251",
      awayTeamName: "Texas",
      kickoff: { toMillis: () => future },
      status: "scheduled",
      teamsPending: false,
    };
    const payload = {
      homeTeamId: "254",
      homeTeamName: "Miami",
      homeTeamAbbreviation: "MIA",
      homeTeamLogoURL: null,
      awayTeamId: "251",
      awayTeamName: "Texas",
      awayTeamAbbreviation: "TEX",
      awayTeamLogoURL: null,
      teamsPending: false,
      isPlayoff: true,
      playoffRound: "semifinal",
      eventNote: null,
    };
    const plan = buildCatalogGameSyncPatch(week, stored, payload, "g1", Date.now());
    expect(plan.patch.homeTeamId).toBeUndefined();
    expect(plan.pickClearRemovedTeamIds.size).toBe(0);
  });

  it("buildCatalogGameSyncPatch tags playoff pickable when teams become set", () => {
    const future = Date.now() + 86_400_000;
    const week = { status: "picking", pickLockMode: "rolling" };
    const stored = {
      homeTeamId: "-1",
      homeTeamName: "TBD",
      awayTeamId: "-2",
      awayTeamName: "TBD",
      kickoff: { toMillis: () => future },
      status: "scheduled",
      teamsPending: true,
      isPlayoff: true,
      playoffRound: "semifinal",
    };
    const payload = {
      ...ESPN_LINE,
      homeTeamId: "194",
      homeTeamName: "Ohio State",
      awayTeamId: "251",
      awayTeamName: "Texas",
      teamsPending: false,
      isPlayoff: true,
      playoffRound: "semifinal",
      kickoff: { toMillis: () => future },
    };
    const plan = buildCatalogGameSyncPatch(week, stored, payload, "g1", Date.now());
    expect(plan.playoffBecamePickable).toBe(true);
    const noop = buildCatalogGameSyncPatch(
      week,
      { ...stored, teamsPending: false, homeTeamId: "194", awayTeamId: "251" },
      payload,
      "g1",
      Date.now()
    );
    expect(noop.playoffBecamePickable).toBe(false);
  });

  it("buildCatalogGameSyncPatch skips pick clears on locked weeks", () => {
    const future = Date.now() + 86_400_000;
    const week = { status: "locked" };
    const stored = {
      homeTeamId: "old",
      homeTeamName: "Old",
      awayTeamId: "a",
      awayTeamName: "Away",
      kickoff: { toMillis: () => future },
      status: "scheduled",
      teamsPending: false,
    };
    const payload = {
      homeTeamId: "new",
      homeTeamName: "New",
      homeTeamAbbreviation: "N",
      homeTeamLogoURL: null,
      awayTeamId: "a",
      awayTeamName: "Away",
      awayTeamAbbreviation: "A",
      awayTeamLogoURL: null,
      teamsPending: false,
      isPlayoff: false,
      playoffRound: null,
      eventNote: null,
    };
    const plan = buildCatalogGameSyncPatch(week, stored, payload, "g1", Date.now());
    expect(plan.pickClearRemovedTeamIds.size).toBe(0);
  });

  it("buildCatalogGameSyncPatch leaves final and scored games untouched", () => {
    const week = { status: "picking", pickLockMode: "firstKickoff", pickDeadline: Date.now() + 86_400_000 };
    const payload = { ...ESPN_LINE, kickoff: { toMillis: () => Date.now() + 86_400_000 } };
    expect(
      Object.keys(
        buildCatalogGameSyncPatch(
          week,
          { status: "final", spreadTeamId: "-1", kickoff: payload.kickoff },
          payload,
          "g1",
          Date.now()
        ).patch
      )
    ).toHaveLength(0);
    expect(
      Object.keys(
        buildCatalogGameSyncPatch(
          week,
          { status: "scheduled", homeScore: 14, awayScore: 7, spreadTeamId: "-1", kickoff: payload.kickoff },
          payload,
          "g1",
          Date.now()
        ).patch
      )
    ).toHaveLength(0);
  });

  it("mid-week unlock keeps started game locked while future game refreshes", () => {
    const now = Date.parse("2026-10-10T16:00:00Z");
    const future = now + 60_000;
    const past = now - 60_000;
    const reopened = { status: "picking", pickLockMode: "firstKickoff", pickDeadline: future };
    const started = {
      kickoff: { toMillis: () => past },
      status: "inProgress",
      homeScore: 7,
      awayScore: 0,
      teamsPending: false,
    };
    const futureGame = {
      kickoff: { toMillis: () => future },
      status: "scheduled",
      teamsPending: true,
      homeTeamId: "-1",
      homeTeamName: "TBD",
    };
    expect(openForCatalogTeamRefresh(reopened, started, "thu", now)).toBe(false);
    expect(
      gameEffectivelyLocked(reopened, { id: "thu", kickoff: started.kickoff, status: started.status }, now)
    ).toBe(true);
    expect(openForCatalogTeamRefresh(reopened, futureGame, "sun", now)).toBe(true);
  });

  it("does not plan team or spread writes after kickoff when now is past kick", () => {
    const kick = Date.parse("2027-01-01T20:00:00.000Z");
    const week = { status: "locked" };
    const stored = {
      homeTeamId: "-2",
      homeTeamName: "TBD",
      awayTeamId: "-1",
      awayTeamName: "TBD",
      kickoff: { toMillis: () => kick },
      status: "scheduled",
      spread: 0,
      spreadTeamId: "-1",
      teamsPending: true,
    };
    const payload = {
      homeTeamId: "87",
      homeTeamName: "Notre Dame",
      homeTeamAbbreviation: "ND",
      homeTeamLogoURL: null,
      awayTeamId: "2294",
      awayTeamName: "Iowa",
      awayTeamAbbreviation: "IOWA",
      awayTeamLogoURL: null,
      teamsPending: false,
      isPlayoff: true,
      playoffRound: "quarterfinal",
      eventNote: null,
      spread: 9.5,
      spreadTeamId: "87",
    };
    const beforeKick = buildCatalogGameSyncPatch(week, stored, payload, "g1", kick - 60_000);
    expect(beforeKick.patch.homeTeamId).toBe("87");
    const afterKick = buildCatalogGameSyncPatch(week, stored, payload, "g1", kick);
    expect(afterKick.patch.homeTeamId).toBeUndefined();
    expect(afterKick.patch.spread).toBeUndefined();
  });

  it("keeps a commissioner line when txn-time data shows a non-placeholder spread", () => {
    const payload = {
      homeTeamId: "2390",
      awayTeamId: "254",
      teamsPending: false,
      spread: 6.5,
      spreadTeamId: "254",
      kickoff: { toMillis: () => Date.now() + 86_400_000 },
    };
    const outerRead = { spread: 0, spreadTeamId: "-1", kickoff: payload.kickoff, status: "scheduled" };
    const txnRead = { spread: 3, spreadTeamId: "2390", kickoff: payload.kickoff, status: "scheduled" };
    const week = { status: "picking", pickLockMode: "firstKickoff", pickDeadline: Date.now() + 86_400_000 };
    expect(
      Object.keys(buildCatalogGameSyncPatch(week, outerRead, payload, "g1", Date.now()).patch).length
    ).toBeGreaterThan(0);
    expect(
      buildCatalogGameSyncPatch(week, txnRead, payload, "g1", Date.now()).patch.spread
    ).toBeUndefined();
  });

  it("catalog spread sync is idempotent on a second pass", () => {
    const stored = {
      spread: 6.5,
      spreadTeamId: "254",
      lockedSpread: 3,
      lockedSpreadTeamId: "2390",
      homeTeamId: "2390",
      awayTeamId: "254",
      teamsPending: false,
    };
    expect(catalogSpreadSyncPatch(stored, ESPN_LINE, { fillLockedSpread: true })).toBeNull();
    expect(
      buildCatalogGameSyncPatch(
        { status: "picking", pickLockMode: "firstKickoff", pickDeadline: Date.now() + 86_400_000 },
        { ...stored, kickoff: { toMillis: () => Date.now() + 86_400_000 }, status: "scheduled" },
        ESPN_LINE,
        "g1",
        Date.now()
      ).patch
    ).toEqual({});
  });

  it("buildCatalogGameSyncPatch skips catalog txn when live spread unchanged", () => {
    const kickoff = { toMillis: () => Date.now() + 86_400_000 };
    const stored = {
      ...ESPN_LINE,
      kickoff,
      status: "scheduled",
      liveSpread: 6.5,
      liveSpreadTeamId: "254",
    };
    const payload = {
      ...ESPN_LINE,
      kickoff,
      liveSpread: 6.5,
      liveSpreadTeamId: "254",
    };
    expect(
      Object.keys(
        buildCatalogGameSyncPatch(
          { status: "picking", pickLockMode: "firstKickoff", pickDeadline: Date.now() + 86_400_000 },
          stored,
          payload,
          "g1",
          Date.now()
        ).patch
      )
    ).toHaveLength(0);
  });

  it("bowlCatalogWeekMergePatch returns null when gameKickoffs maps match by value", () => {
    const ms = 1_700_000_000_000;
    const kickA = { g1: Timestamp.fromMillis(ms), g2: Timestamp.fromMillis(ms + 1000) };
    const kickB = { g2: Timestamp.fromMillis(ms + 1000), g1: Timestamp.fromMillis(ms) };
    const week = {
      slateSize: 2,
      slateSource: "bowlCatalog",
      bowlFullSlate: true,
      pickLockMode: "rolling",
      gameKickoffs: kickA,
      gameIds: ["g1", "g2"],
    };
    const patch = {
      slateSize: 2,
      slateSource: "bowlCatalog",
      bowlFullSlate: true,
      pickLockMode: "rolling",
      gameKickoffs: kickB,
      gameIds: ["g1", "g2"],
    };
    expect(bowlCatalogWeekMergePatch(week, patch)).toBeNull();
  });

  it("materializeFirestorePatch replaces serverTimestamp sentinels for in-memory slate", () => {
    const merged = materializeFirestorePatch(
      { playoffPickableNotifyPending: false },
      {
        playoffPickableNotifyPending: true,
        playoffPickableNotifyPendingAt: { __serverTimestamp: true },
      },
      1_700_000_000_000
    );
    expect(merged.playoffPickableNotifyPending).toBe(true);
    expect((merged.playoffPickableNotifyPendingAt as { toMillis: () => number }).toMillis()).toBe(
      1_700_000_000_000
    );
  });

  it("bowlCatalogWeekMergePatch returns null when week fields already match", () => {
    const ms = 1_700_000_000_000;
    const week = {
      slateSize: 42,
      slateSource: "bowlCatalog",
      bowlFullSlate: true,
      pickLockMode: "rolling",
      pickDeadline: Timestamp.fromMillis(ms),
    };
    const patch = {
      slateSize: 42,
      slateSource: "bowlCatalog",
      bowlFullSlate: true,
      pickLockMode: "rolling",
      pickDeadline: Timestamp.fromMillis(ms),
    };
    expect(bowlCatalogWeekMergePatch(week, patch)).toBeNull();
  });

  it("catalogGameLockMirrorChanged is false when scorer publishes final phases and liveIds", () => {
    const ms = 1_700_000_000_000;
    const kickoffs = { g1: Timestamp.fromMillis(ms) };
    const phases = { g1: "in" };
    const liveIds = ["g1"];
    expect(
      catalogGameLockMirrorChanged({ kickoffs, phases, liveIds }, kickoffs, phases, liveIds)
    ).toBe(false);
  });

  it("catalogGameLockMirrorChanged detects phase and kickoff deltas only", () => {
    const ms = 1_700_000_000_000;
    const kickoffs = { g1: Timestamp.fromMillis(ms) };
    const phases = { g1: "in" };
    const existing = {
      kickoffs: { g1: Timestamp.fromMillis(ms) },
      phases: { g1: "pre" },
      liveIds: [],
    };
    expect(catalogGameLockMirrorChanged(existing, kickoffs, phases, ["g1"])).toBe(true);
    expect(
      catalogGameLockMirrorChanged(
        { kickoffs, phases, liveIds: ["g1"] },
        kickoffs,
        phases,
        ["g1"]
      )
    ).toBe(false);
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