import { describe, expect, it } from "vitest";
import { HttpsError } from "firebase-functions/v2/https";
import { assertWeekOperator } from "./coordinators";
import { espnCanceledStatus, type EspnEvent } from "./espn";
import {
  competitionHasNonzeroEspnScores,
  denyUnvoidSlateGame,
  denyVoidSlateGame,
  espnCompetitionLiveOrPostWithoutOperatorVoid,
  espnCompetitionOperatorVoidAllowed,
  espnOperatorVoidDisruptionAllowed,
  espnShouldAutoVoidCompetition,
  voidedFromStatus,
} from "./slateVoid";

function group() {
  return {
    commissionerId: "comm",
    memberIds: ["comm", "oc", "member"],
    coordinators: { oc: "oc" },
  };
}

function codeOf(run: () => void): string | undefined {
  try {
    run();
    return undefined;
  } catch (err) {
    if (err instanceof HttpsError) return err.code;
    throw err;
  }
}

function competition(overrides: {
  state?: string;
  completed?: boolean;
  name?: string;
  shortDetail?: string;
  homeScore?: string;
  awayScore?: string;
}): NonNullable<EspnEvent["competitions"]>[0] {
  return {
    competitors: [
      {
        id: "h",
        homeAway: "home",
        score: overrides.homeScore,
        team: { id: "home", displayName: "Home", abbreviation: "HOM" },
      },
      {
        id: "a",
        homeAway: "away",
        score: overrides.awayScore,
        team: { id: "away", displayName: "Away", abbreviation: "AWY" },
      },
    ],
    status: {
      type: {
        state: overrides.state,
        completed: overrides.completed,
        name: overrides.name,
        shortDetail: overrides.shortDetail,
      },
    },
  };
}

describe("denyVoidSlateGame", () => {
  it("denies voiding a final game", () => {
    expect(
      denyVoidSlateGame({
        callerIsSuperAdmin: true,
        weekStatus: "locked",
        gameStatus: "final",
        espnOperatorVoidAllowed: false,
      })
    ).toBe("game_final");
  });

  it("denies voiding on a scored week", () => {
    expect(
      denyVoidSlateGame({
        callerIsSuperAdmin: true,
        weekStatus: "scored",
        gameStatus: "scheduled",
        espnOperatorVoidAllowed: false,
      })
    ).toBe("week_scored");
  });

  it("denies a commissioner void on in-progress without ESPN disruption", () => {
    expect(
      denyVoidSlateGame({
        callerIsSuperAdmin: false,
        weekStatus: "picking",
        gameStatus: "inProgress",
        espnOperatorVoidAllowed: false,
      })
    ).toBe("in_progress_no_disruption");
  });

  it("allows a commissioner void on in-progress when ESPN is suspended", () => {
    expect(
      denyVoidSlateGame({
        callerIsSuperAdmin: false,
        weekStatus: "picking",
        gameStatus: "inProgress",
        espnOperatorVoidAllowed: true,
      })
    ).toBeNull();
  });

  it("denies a commissioner void when Firestore is pre-sync but ESPN is in", () => {
    expect(
      denyVoidSlateGame({
        callerIsSuperAdmin: false,
        weekStatus: "picking",
        gameStatus: "scheduled",
        espnOperatorVoidAllowed: false,
        espnLiveOrPostWithoutDisruption: true,
      })
    ).toBe("in_progress_no_disruption");
  });

  it("denies a commissioner void when Firestore is pre-sync but ESPN is post", () => {
    expect(espnCompetitionLiveOrPostWithoutOperatorVoid(competition({ state: "post", completed: true }))).toBe(
      true
    );
    expect(
      denyVoidSlateGame({
        callerIsSuperAdmin: false,
        weekStatus: "locked",
        gameStatus: "scheduled",
        espnOperatorVoidAllowed: false,
        espnLiveOrPostWithoutDisruption: true,
      })
    ).toBe("in_progress_no_disruption");
  });

  it("allows super admin to void in-progress without ESPN disruption", () => {
    expect(
      denyVoidSlateGame({
        callerIsSuperAdmin: true,
        weekStatus: "locked",
        gameStatus: "inProgress",
        espnOperatorVoidAllowed: false,
      })
    ).toBeNull();
  });
});

describe("espnOperatorVoidDisruptionAllowed", () => {
  it("allows postponed, suspended, and canceled tokens", () => {
    expect(espnOperatorVoidDisruptionAllowed("STATUS_SUSPENDED", "Suspended", undefined)).toBe(true);
    expect(espnOperatorVoidDisruptionAllowed("STATUS_POSTPONED", "Postponed", undefined)).toBe(true);
    expect(espnOperatorVoidDisruptionAllowed("STATUS_CANCELED", "Canceled", undefined)).toBe(true);
    expect(espnCompetitionOperatorVoidAllowed(competition({ name: "STATUS_SUSPENDED", shortDetail: "Suspended" }))).toBe(
      true
    );
  });

  it("rejects weather delay alone", () => {
    expect(espnOperatorVoidDisruptionAllowed("STATUS_DELAYED", "Delayed", undefined)).toBe(false);
  });
});

describe("espnShouldAutoVoidCompetition", () => {
  it("uses STATUS_* precedence for canceled detection", () => {
    expect(espnCanceledStatus("STATUS_FINAL", "Canceled", undefined)).toBe(false);
  });

  it("does not auto-void live games or completed games with nonzero scores", () => {
    expect(
      espnShouldAutoVoidCompetition(
        competition({
          state: "in",
          name: "STATUS_CANCELED",
          shortDetail: "Canceled",
          homeScore: "0",
          awayScore: "0",
        })
      )
    ).toBe(false);

    expect(
      espnShouldAutoVoidCompetition(
        competition({
          state: "post",
          completed: true,
          name: "STATUS_CANCELED",
          shortDetail: "Canceled",
          homeScore: "14",
          awayScore: "0",
        })
      )
    ).toBe(false);
    expect(
      competitionHasNonzeroEspnScores(
        competition({ homeScore: "7", awayScore: "0", name: "STATUS_CANCELED" })
      )
    ).toBe(true);
  });

  it("auto-voids a credible canceled stub", () => {
    expect(
      espnShouldAutoVoidCompetition(
        competition({
          state: "post",
          completed: true,
          name: "STATUS_CANCELED",
          shortDetail: "Canceled",
          homeScore: "0",
          awayScore: "0",
        })
      )
    ).toBe(true);
  });

  it("auto-voids a credible postponed stub the same as canceled", () => {
    expect(
      espnShouldAutoVoidCompetition(
        competition({
          state: "post",
          completed: false,
          name: "STATUS_POSTPONED",
          shortDetail: "Postponed",
          homeScore: "0",
          awayScore: "0",
        })
      )
    ).toBe(true);
  });
});

describe("admin void auth", () => {
  it("rejects members at the week-operator gate", () => {
    expect(
      codeOf(() => assertWeekOperator({ callerUid: "member", callerIsAdmin: false, group: group() }))
    ).toBe("permission-denied");
  });
});

describe("denyUnvoidSlateGame", () => {
  it("requires the game to be voided", () => {
    expect(denyUnvoidSlateGame({ status: "scheduled", voided: false })).toBe("not_voided");
    expect(denyUnvoidSlateGame({ status: "voided", voided: true })).toBeNull();
  });
});

describe("voidedFromStatus", () => {
  it("remembers the pre-void phase for restore", () => {
    expect(voidedFromStatus("inProgress")).toBe("inProgress");
    expect(voidedFromStatus("scheduled")).toBe("scheduled");
  });
});