import { describe, expect, it } from "vitest";
import type { EspnEvent } from "./espn";
import {
  nextGameStatus,
  parseSlateEventScores,
} from "./espn";
import { fillMissingEspnEventsFromSummaries } from "./scoreboardLoad";

function finalSummaryEvent(
  eventId: string,
  homeId: string,
  awayId: string,
  homeScore: string,
  awayScore: string
): EspnEvent {
  return {
    id: eventId,
    competitions: [
      {
        competitors: [
          {
            id: "1",
            homeAway: "home",
            score: homeScore,
            team: { id: homeId, displayName: "Home", abbreviation: "HOM" },
          },
          {
            id: "2",
            homeAway: "away",
            score: awayScore,
            team: { id: awayId, displayName: "Away", abbreviation: "AWY" },
          },
        ],
        status: {
          type: { state: "post", completed: true, name: "STATUS_FINAL", shortDetail: "Final" },
        },
      },
    ],
  };
}

describe("fillMissingEspnEventsFromSummaries", () => {
  it("fills a missing slate game from summary and yields final scores", async () => {
    const byId = new Map<string, EspnEvent>();
    const event = finalSummaryEvent("401874421", "2428", "2569", "51", "34");
    const stats = await fillMissingEspnEventsFromSummaries(["401874421"], byId, {
      fetchSummary: async (id) => (id === "401874421" ? event : null),
    });
    expect(stats).toEqual({ attempted: 1, filled: 1, failed: 0 });
    const loaded = byId.get("401874421");
    expect(loaded).toBeDefined();
    const parsed = parseSlateEventScores(loaded!, "2428", "2569");
    expect(parsed?.completed).toBe(true);
    expect(parsed?.homeScore).toBe(51);
    expect(parsed?.awayScore).toBe(34);
    expect(nextGameStatus("scheduled", parsed!)).toBe("final");
  });

  it("tolerates summary failures without throwing", async () => {
    const byId = new Map<string, EspnEvent>();
    const stats = await fillMissingEspnEventsFromSummaries(["missing-one", "missing-two"], byId, {
      fetchSummary: async () => {
        throw new Error("timeout");
      },
    });
    expect(stats).toEqual({ attempted: 2, filled: 0, failed: 2 });
    expect(byId.size).toBe(0);
  });

  it("skips ids already on the scoreboard", async () => {
    const existing = finalSummaryEvent("on-board", "h", "a", "7", "0");
    const byId = new Map<string, EspnEvent>([["on-board", existing]]);
    let calls = 0;
    const stats = await fillMissingEspnEventsFromSummaries(["on-board"], byId, {
      fetchSummary: async () => {
        calls += 1;
        return null;
      },
    });
    expect(stats).toEqual({ attempted: 0, filled: 0, failed: 0 });
    expect(calls).toBe(0);
  });
});