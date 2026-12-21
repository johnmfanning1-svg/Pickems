import { beforeEach, describe, expect, it, vi } from "vitest";
import { logger } from "firebase-functions";
import { planLiveActivityPushes } from "./liveActivityContent";
import { logLiveActivityPushFailure } from "./liveActivityPush";
import type { SlateGameDoc } from "./scoring";

vi.mock("firebase-functions", () => ({
  logger: { warn: vi.fn(), error: vi.fn(), info: vi.fn() },
}));

const NOW = 1_700_000_000_000;

function actToken(suffix: string): string {
  const hex = Buffer.from(suffix, "utf8").toString("hex");
  return (hex + "0".repeat(64)).slice(0, 64);
}

function game(): SlateGameDoc {
  return {
    id: "g1",
    espnEventId: "g1",
    homeTeamId: "HOME",
    awayTeamId: "AWAY",
    homeTeamAbbreviation: "HOME",
    awayTeamAbbreviation: "AWAY",
    homeTeamName: "Home",
    awayTeamName: "Away",
    spread: 7,
    spreadTeamId: "HOME",
    status: "inProgress",
    homeScore: 21,
    awayScore: 17,
    kickoff: 2_000,
  };
}

describe("live activity push logging", () => {
  beforeEach(() => {
    vi.mocked(logger.warn).mockClear();
    vi.mocked(logger.error).mockClear();
  });

  it("warns on skip with userId and reason, never a token", () => {
    planLiveActivityPushes({
      games: [game()],
      members: [{ id: "ada", displayName: "Ada" }],
      picksByUserId: { ada: { picks: { g1: "HOME" } } },
      subscriptions: [{ userId: "ada", fcmToken: "fcm-ada", liveActivityToken: "short" }],
      changedGameIds: new Set(["g1"]),
      pickMode: "ats",
      dismiss: false,
      nowMs: NOW,
    });
    expect(logger.warn).toHaveBeenCalledWith("live activity push skipped", {
      userId: "ada",
      reason: "invalid_live_activity_token",
    });
    const payload = JSON.stringify(vi.mocked(logger.warn).mock.calls);
    expect(payload).not.toMatch(/[0-9a-f]{32,}/i);
  });

  it("logs push failures with code and redacted message", () => {
    const leakedHex = "a".repeat(64);
    const leakedFcm =
      "dGhpcy1pcy1ub3QtYS1yZWFsLXRva2VuLWJ1dC1sb25nOmFwYTkxYjEyMzQ1Njc4OTBhYmNkZWZnaGlqa2xtbm9wcXJzdHV2d3h5ejEyMzQ1Njc4OTBhYmNkZWZnaGlqa2xtbm9wcXJzdHV2d3h5ejEyMzQ1";
    logLiveActivityPushFailure(
      {
        code: "messaging/invalid-argument",
        message: `Invalid live_activity_token value ${leakedHex} for registration ${leakedFcm}`,
      },
      { groupId: "g", weekId: "w", userId: "u", event: "update" }
    );
    expect(logger.error).toHaveBeenCalledWith(
      "live activity push failed",
      expect.objectContaining({
        code: "messaging/invalid-argument",
        message: expect.not.stringContaining(leakedHex),
      })
    );
    const logged = vi.mocked(logger.error).mock.calls[0]?.[1] as { message: string };
    expect(logged.message).toContain("[REDACTED_HEX]");
    expect(logged.message).not.toContain(leakedFcm);
  });
});