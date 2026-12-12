import { describe, it, expect } from "vitest";
import {
  allSlateGamesFinal,
  parseCompetitorScore,
  parseEventScores,
  parseSlateEventScores,
  parseLineScoreList,
  nextGameStatus,
  nextLockAndScoreStatus,
  slateGameNeedsWrite,
  scoreboardURL,
  resolveSpreadTeamId,
  competitionEventNote,
  gameHasRecordedScores,
  resolveEspnTeamLogoUrl,
  espnDisruptionLabel,
  espnCanceledStatus,
  type EspnEvent,
  type ParsedEventScores,
} from "./espn";

function event(overrides: {
  homeScore?: string;
  awayScore?: string;
  completed?: boolean;
  state?: string;
  statusName?: string;
  shortDetail?: string;
}): EspnEvent {
  return {
    id: "401",
    competitions: [
      {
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
            completed: overrides.completed,
            state: overrides.state,
            name: overrides.statusName,
            shortDetail: overrides.shortDetail,
          },
        },
      },
    ],
  };
}

describe("competitionEventNote", () => {
  it("returns the first ESPN competition headline", () => {
    const event: EspnEvent = {
      id: "1",
      competitions: [{ notes: [{ headline: "Boca Raton Bowl" }] }],
    };
    expect(competitionEventNote(event)).toBe("Boca Raton Bowl");
  });
});

describe("scoreboardURL", () => {
  it("matches the iOS client query shape", () => {
    const url = new URL(scoreboardURL({ week: 1, seasonType: 2 }));
    expect(url.searchParams.get("groups")).toBe("80");
    expect(url.searchParams.get("limit")).toBe("300");
    expect(url.searchParams.get("week")).toBe("1");
    expect(url.searchParams.get("seasontype")).toBe("2");
  });
});

describe("parseCompetitorScore", () => {
  it("does not coerce missing or garbage scores to 0", () => {
    expect(parseCompetitorScore(undefined)).toBeNull();
    expect(parseCompetitorScore("")).toBeNull();
    expect(parseCompetitorScore("n/a")).toBeNull();
    expect(parseCompetitorScore("21")).toBe(21);
  });
});

describe("gameHasRecordedScores", () => {
  it("treats scheduled ESPN placeholder 0-0 as unscored", () => {
    expect(
      gameHasRecordedScores({ status: "scheduled", homeScore: 0, awayScore: 0 })
    ).toBe(false);
  });

  it("blocks orientation when live or final", () => {
    expect(
      gameHasRecordedScores({ status: "inProgress", homeScore: 0, awayScore: 0 })
    ).toBe(true);
    expect(
      gameHasRecordedScores({ status: "final", homeScore: 0, awayScore: 0 })
    ).toBe(true);
  });

  it("counts non-zero scheduled scores as recorded", () => {
    expect(
      gameHasRecordedScores({ status: "scheduled", homeScore: 14, awayScore: 0 })
    ).toBe(true);
  });

  it("counts real recorded scores on scheduled games", () => {
    expect(
      gameHasRecordedScores({ status: "scheduled", homeScore: 24, awayScore: 17 })
    ).toBe(true);
  });
});

describe("parseEventScores / nextGameStatus", () => {
  it("keeps scheduled when ESPN marks complete without scores", () => {
    const parsed = parseEventScores(event({ completed: true, state: "post" }));
    expect(parsed?.homeScore).toBeNull();
    expect(parsed?.awayScore).toBeNull();
    expect(nextGameStatus("scheduled", parsed)).toBe("scheduled");
  });

  it("marks final only when complete and both scores exist", () => {
    const parsed = parseEventScores(
      event({ homeScore: "28", awayScore: "17", completed: true, state: "post" })
    );
    expect(nextGameStatus("inProgress", parsed)).toBe("final");
  });

  it("does not finalize a state-post game whose completed flag is false", () => {
    const parsed = parseEventScores(
      event({ homeScore: "0", awayScore: "0", completed: false, state: "post" })
    );
    expect(parsed?.completed).toBe(false);
    expect(nextGameStatus("scheduled", parsed)).not.toBe("final");
  });

  it("keeps a delayed game scheduled while ESPN state is still pre", () => {
    const parsed = parseEventScores(
      event({ homeScore: "0", awayScore: "0", completed: false, state: "pre" })
    );
    expect(parsed?.completed).toBe(false);
    expect(nextGameStatus("scheduled", parsed)).toBe("scheduled");
  });

  it("does not mark a completed 0-0 canceled game final", () => {
    const parsed = parseEventScores(
      event({
        homeScore: "0",
        awayScore: "0",
        completed: true,
        state: "post",
        statusName: "STATUS_CANCELED",
        shortDetail: "Canceled",
      })
    );
    expect(parsed?.completed).toBe(false);
    expect(nextGameStatus("scheduled", parsed)).not.toBe("final");
  });

  it("recognizes ESPN disruption tokens from fixtures", () => {
    expect(espnDisruptionLabel("STATUS_POSTPONED", "Postponed", undefined)).toBe("Postponed");
    expect(espnDisruptionLabel("STATUS_CANCELED", "Canceled", undefined)).toBe("Canceled");
    expect(espnDisruptionLabel("STATUS_SUSPENDED", "Suspended", undefined)).toBe("Suspended");
    expect(espnDisruptionLabel("STATUS_FINAL", "Final", undefined)).toBeNull();
  });

  it("prefers STATUS_* name over a misleading shortDetail", () => {
    expect(espnDisruptionLabel("STATUS_FINAL", "Final (delayed start)", undefined)).toBeNull();
  });

  it("keeps a delayed game in progress when ESPN state is in", () => {
    const parsed = parseEventScores(
      event({
        homeScore: "14",
        awayScore: "10",
        completed: false,
        state: "in",
        statusName: "STATUS_DELAYED",
        shortDetail: "Delayed",
      })
    );
    expect(parsed?.inProgress).toBe(true);
    expect(parsed?.completed).toBe(false);
    expect(nextGameStatus("inProgress", parsed)).toBe("inProgress");
  });

  it("detects canceled status for auto-void but not postponed", () => {
    expect(espnCanceledStatus("STATUS_CANCELED", "Canceled", undefined)).toBe(true);
    expect(espnCanceledStatus("STATUS_POSTPONED", "Postponed", undefined)).toBe(false);
    expect(espnCanceledStatus("STATUS_FINAL", "Canceled", undefined)).toBe(false);
  });
});

describe("allSlateGamesFinal / bowl week scoring gate", () => {
  it("does not score a bowl week while a canceled game is still not final", () => {
    const titleFinal = parseSlateEventScores(
      event({ homeScore: "31", awayScore: "24", completed: true, state: "post" }),
      "home",
      "away"
    );
    const canceled = parseSlateEventScores(
      event({
        homeScore: "0",
        awayScore: "0",
        completed: true,
        state: "post",
        statusName: "STATUS_CANCELED",
        shortDetail: "Canceled",
      }),
      "bowl-home",
      "bowl-away"
    );
    const games = [
      {
        id: "title",
        status: nextLockAndScoreStatus("inProgress", titleFinal, titleFinal),
      },
      {
        id: "bowl",
        status: nextLockAndScoreStatus("scheduled", canceled, canceled),
      },
    ];
    expect(games[0].status).toBe("final");
    expect(games[1].status).not.toBe("final");
    expect(allSlateGamesFinal(games)).toBe(false);
  });

  it("allows scoring when a voided cancel sits beside real finals", () => {
    const games = [
      { status: "final" },
      { status: "voided", voided: true },
    ];
    expect(allSlateGamesFinal(games)).toBe(true);
  });
});

describe("parseLineScoreList", () => {
  it("reads ESPN value objects and drops a broken period", () => {
    expect(parseLineScoreList([{ value: 7 }, { displayValue: "3" }, { value: 0 }])).toEqual([7, 3, 0]);
    expect(parseLineScoreList([{ value: 7 }, { value: "nope" }])).toBeNull();
    expect(parseLineScoreList([])).toBeNull();
    expect(parseLineScoreList(undefined)).toBeNull();
  });

  it("attaches linescores without inventing them", () => {
    const withPeriods = parseEventScores({
      id: "401",
      competitions: [
        {
          competitors: [
            {
              id: "h",
              homeAway: "home",
              score: "28",
              linescores: [{ value: 7 }, { value: 14 }, { value: 7 }, { value: 0 }],
              team: { id: "home", displayName: "Home", abbreviation: "HOM" },
            },
            {
              id: "a",
              homeAway: "away",
              score: "17",
              linescores: [{ value: 0 }, { value: 3 }, { value: 7 }, { value: 7 }],
              team: { id: "away", displayName: "Away", abbreviation: "AWY" },
            },
          ],
          status: { type: { completed: true, state: "post" } },
        },
      ],
    });
    expect(withPeriods?.homeLineScores).toEqual([7, 14, 7, 0]);
    expect(withPeriods?.awayLineScores).toEqual([0, 3, 7, 7]);

    const missing = parseEventScores(event({ homeScore: "28", awayScore: "17", completed: true, state: "post" }));
    expect(missing?.homeLineScores).toBeNull();
    expect(missing?.awayLineScores).toBeNull();
  });
});

describe("parseSlateEventScores", () => {
  it("maps scores by stored slate team id when ESPN home/away is swapped", () => {
    const swapped: EspnEvent = {
      id: "401869534",
      competitions: [
        {
          competitors: [
            {
              id: "h",
              homeAway: "home",
              score: "31",
              team: { id: "84", displayName: "Indiana", abbreviation: "IU" },
            },
            {
              id: "a",
              homeAway: "away",
              score: "24",
              team: { id: "26", displayName: "UCLA", abbreviation: "UCLA" },
            },
          ],
          status: { type: { completed: true, state: "post" } },
        },
      ],
    };
    const parsed = parseSlateEventScores(swapped, "26", "84");
    expect(parsed?.teamIdsMatched).toBe(true);
    expect(parsed?.homeScore).toBe(24);
    expect(parsed?.awayScore).toBe(31);
    expect(nextGameStatus("inProgress", parsed)).toBe("final");
  });

  it("leaves scores null when slate team ids are not both on the feed", () => {
    const feed = event({ homeScore: "21", awayScore: "14", completed: false, state: "in" });
    const parsed = parseSlateEventScores(feed, "26", "99");
    expect(parsed?.teamIdsMatched).toBe(false);
    expect(parsed?.homeScore).toBeNull();
    expect(parsed?.awayScore).toBeNull();
    expect(parsed?.inProgress).toBe(true);
    expect(slateGameNeedsWrite({ status: "scheduled" }, "inProgress", parsed!)).toBe(false);
  });
});

describe("nextLockAndScoreStatus", () => {
  it("does not advance to final without scoredParsed (id mismatch or bowl gate)", () => {
    const mismatch: ParsedEventScores = {
      homeScore: null,
      awayScore: null,
      homeTeamId: "26",
      awayTeamId: "84",
      completed: true,
      inProgress: false,
      teamIdsMatched: false,
    };
    expect(nextLockAndScoreStatus("scheduled", mismatch, null)).toBe("scheduled");
    expect(nextLockAndScoreStatus("inProgress", mismatch, null)).toBe("inProgress");

    const completed = parseSlateEventScores(
      event({ homeScore: "31", awayScore: "24", completed: true, state: "post" }),
      "home",
      "away"
    );
    expect(nextLockAndScoreStatus("scheduled", completed, null)).toBe("scheduled");
    expect(nextLockAndScoreStatus("scheduled", completed, completed)).toBe("final");
  });

  it("allows scheduled to inProgress for locking when scores are not writable", () => {
    const liveMismatch: ParsedEventScores = {
      homeScore: null,
      awayScore: null,
      homeTeamId: "26",
      awayTeamId: "84",
      completed: false,
      inProgress: true,
      teamIdsMatched: false,
    };
    expect(nextLockAndScoreStatus("scheduled", liveMismatch, null)).toBe("inProgress");
  });
});

describe("slateGameNeedsWrite", () => {
  const parsed = {
    homeScore: 14,
    awayScore: 21,
    homeTeamId: "home",
    awayTeamId: "away",
    completed: false,
    inProgress: true,
  };

  it("writes when only the away score moved", () => {
    expect(
      slateGameNeedsWrite(
        { status: "inProgress", homeScore: 14, awayScore: 17 },
        "inProgress",
        parsed
      )
    ).toBe(true);
  });

  it("skips when nothing changed", () => {
    expect(
      slateGameNeedsWrite(
        { status: "inProgress", homeScore: 14, awayScore: 21 },
        "inProgress",
        parsed
      )
    ).toBe(false);
  });
});

describe("resolveSpreadTeamId", () => {
  it("uses home favorite flag even when spread is negative", () => {
    expect(
      resolveSpreadTeamId({
        homeTeamId: "30",
        awayTeamId: "23",
        spread: -38.5,
        homeFavorite: true,
        awayFavorite: false,
      })
    ).toBe("30");
  });

  it("uses away favorite flag when home flag is absent", () => {
    expect(
      resolveSpreadTeamId({
        homeTeamId: "home",
        awayTeamId: "away",
        spread: 3.5,
        awayFavorite: true,
      })
    ).toBe("away");
  });

  it("does not default to away when favorite flags are missing and spread is negative", () => {
    expect(
      resolveSpreadTeamId({
        homeTeamId: "30",
        awayTeamId: "23",
        spread: -38.5,
      })
    ).toBe("30");
  });

  it("treats a positive home-centric spread as away favored", () => {
    expect(
      resolveSpreadTeamId({
        homeTeamId: "home",
        awayTeamId: "away",
        spread: 7.5,
      })
    ).toBe("away");
  });
});

describe("resolveEspnTeamLogoUrl", () => {
  it("prefers ESPN logo href when set", () => {
    expect(resolveEspnTeamLogoUrl({ id: "333", logo: "https://cdn.example/usc.png" })).toBe(
      "https://cdn.example/usc.png"
    );
  });

  it("builds NCAA CDN URL for positive numeric team ids", () => {
    expect(resolveEspnTeamLogoUrl({ id: "333" })).toBe(
      "https://a.espncdn.com/i/teamlogos/ncaa/500/333.png"
    );
  });

  it("returns null for bowl TBD placeholder ids", () => {
    expect(resolveEspnTeamLogoUrl({ id: "-1" })).toBeNull();
    expect(resolveEspnTeamLogoUrl({ id: "-2" })).toBeNull();
  });

  it("returns null for non-numeric and empty ids", () => {
    expect(resolveEspnTeamLogoUrl({ id: "TBD" })).toBeNull();
    expect(resolveEspnTeamLogoUrl({ id: "" })).toBeNull();
    expect(resolveEspnTeamLogoUrl({ id: "0" })).toBeNull();
  });
});
