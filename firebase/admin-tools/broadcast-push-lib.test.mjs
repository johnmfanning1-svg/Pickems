import { describe, expect, it } from "vitest";
import {
  MULTICAST_BATCH_SIZE,
  buildBroadcastMulticastPayload,
  chunkTokens,
  collectFcmTokens,
  isValidAnnouncementDeepLink,
  parseBroadcastPushArgs,
  summarizeMulticastResponses,
  validateBroadcastPushInput,
} from "./broadcast-push-lib.mjs";

describe("parseBroadcastPushArgs", () => {
  it("reads title, body, deep link, and flags", () => {
    const argv = [
      "node",
      "send-broadcast-push.mjs",
      "--title",
      "Hello",
      "--body",
      "World",
      "--deep-link",
      "pickems://discover",
      "--dry-run",
      "--confirm",
    ];
    expect(parseBroadcastPushArgs(argv)).toEqual({
      title: "Hello",
      body: "World",
      deepLink: "pickems://discover",
      dryRun: true,
      confirm: true,
    });
  });

  it("omits missing optional args", () => {
    expect(parseBroadcastPushArgs(["node", "script.mjs", "--title", "T", "--body", "B"])).toEqual({
      title: "T",
      body: "B",
      deepLink: undefined,
      dryRun: false,
      confirm: false,
    });
  });
});

describe("validateBroadcastPushInput", () => {
  it("requires title and body", () => {
    expect(validateBroadcastPushInput({ title: " ", body: "ok" }).ok).toBe(false);
    expect(validateBroadcastPushInput({ title: "ok", body: "" }).ok).toBe(false);
  });

  it("accepts valid deep links and rejects home", () => {
    expect(
      validateBroadcastPushInput({
        title: "T",
        body: "B",
        deepLink: "pickems://league/group-1/week/2026-W6/pickems",
      }).ok
    ).toBe(true);
    expect(
      validateBroadcastPushInput({ title: "T", body: "B", deepLink: "pickems://home" }).ok
    ).toBe(false);
  });
});

describe("isValidAnnouncementDeepLink", () => {
  it("allows pickems and universal league routes", () => {
    expect(isValidAnnouncementDeepLink("pickems://discover")).toBe(true);
    expect(isValidAnnouncementDeepLink("pickems://pickems")).toBe(true);
    expect(isValidAnnouncementDeepLink("pickems://leagues")).toBe(true);
    expect(
      isValidAnnouncementDeepLink("pickems://league/group-1/week/2026-W6/game/game-osu")
    ).toBe(true);
    expect(
      isValidAnnouncementDeepLink(
        "https://pickems.app/league/group-1/week/2026-W6/leaderboard"
      )
    ).toBe(true);
    expect(isValidAnnouncementDeepLink("pickems://join?code=ABC123")).toBe(true);
  });

  it("rejects unknown hosts and malformed league paths", () => {
    expect(isValidAnnouncementDeepLink("pickems://home")).toBe(false);
    expect(isValidAnnouncementDeepLink("pickems://league")).toBe(false);
    expect(isValidAnnouncementDeepLink("https://example.com/join?code=ABC")).toBe(false);
    expect(isValidAnnouncementDeepLink("not a url")).toBe(false);
  });
});

describe("collectFcmTokens", () => {
  it("dedupes and skips empty or non-string tokens", () => {
    const tokens = collectFcmTokens([
      { fcmToken: " tok-a " },
      { fcmToken: "tok-b" },
      { fcmToken: "tok-a" },
      { fcmToken: "" },
      { fcmToken: "   " },
      { fcmToken: 42 },
      {},
    ]);
    expect(tokens).toEqual(["tok-a", "tok-b"]);
  });
});

describe("chunkTokens", () => {
  it("splits at the multicast limit", () => {
    const tokens = Array.from({ length: MULTICAST_BATCH_SIZE + 3 }, (_, i) => `t${i}`);
    const chunks = chunkTokens(tokens);
    expect(chunks).toHaveLength(2);
    expect(chunks[0]).toHaveLength(MULTICAST_BATCH_SIZE);
    expect(chunks[1]).toHaveLength(3);
  });
});

describe("buildBroadcastMulticastPayload", () => {
  it("sets announcement type, alert, and sound", () => {
    const payload = buildBroadcastMulticastPayload({
      title: "Title",
      body: "Body",
      deepLink: "pickems://discover",
    });
    expect(payload.data).toEqual({ type: "announcement", deepLink: "pickems://discover" });
    expect(payload.notification).toEqual({ title: "Title", body: "Body" });
    expect(payload.apns.payload.aps.alert).toEqual({ title: "Title", body: "Body" });
    expect(payload.apns.payload.aps.sound).toBe("default");
    expect(payload.apns.headers["apns-push-type"]).toBe("alert");
  });

  it("omits deepLink in data when absent", () => {
    const payload = buildBroadcastMulticastPayload({ title: "T", body: "B" });
    expect(payload.data).toEqual({ type: "announcement" });
  });
});

describe("summarizeMulticastResponses", () => {
  it("counts sent, failed, and invalid tokens", () => {
    const summary = summarizeMulticastResponses([
      { success: true },
      { success: false, error: { code: "messaging/internal-error" } },
      {
        success: false,
        error: { code: "messaging/registration-token-not-registered" },
      },
      { success: false, error: { code: "messaging/invalid-registration-token" } },
    ]);
    expect(summary).toEqual({ sent: 1, failed: 3, invalidToken: 2 });
  });
});