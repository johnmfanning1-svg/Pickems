import { describe, it, expect } from "vitest";
import { Timestamp } from "firebase-admin/firestore";
import {
  NOTIFICATION_HISTORY_RETENTION_DAYS,
  buildNotificationHistoryPayload,
  deliverPushAndRecordHistory,
  isNotificationHistoryDenied,
  notificationExpireAt,
  sanitizeNotificationDocId,
  shouldRecordNotificationHistory,
  resolveStoredNotificationType,
  truncateForHistory,
} from "./notificationHistory";

describe("notification history helpers", () => {
  it("denies chat_message for inbox history", () => {
    expect(isNotificationHistoryDenied("chat_message")).toBe(true);
    expect(isNotificationHistoryDenied("game_final")).toBe(false);
  });

  it("skips history when prefs disable the type but still allows missing-token users when prefs are on", () => {
    expect(
      shouldRecordNotificationHistory("game_final", { notifyGameFinals: false })
    ).toBe(false);
    expect(
      shouldRecordNotificationHistory("chat_message", { fcmToken: "tok" })
    ).toBe(false);
    expect(
      shouldRecordNotificationHistory("deadline_reminder", {
        notifyPickemsDeadlines: false,
      })
    ).toBe(false);
    expect(
      shouldRecordNotificationHistory("game_final", { fcmToken: "" })
    ).toBe(true);
    expect(shouldRecordNotificationHistory("week_scored", {})).toBe(true);
  });

  it("uses payload type overlay for stored client type", () => {
    expect(resolveStoredNotificationType("took_the_lead", { payloadType: "lead" })).toBe(
      "lead"
    );
    expect(
      resolveStoredNotificationType("game_final", { payloadType: "no_pick" })
    ).toBe("no_pick");
    expect(resolveStoredNotificationType("deadline_reminder")).toBe("deadline_reminder");
  });

  it("sanitizes collapse ids for Firestore doc ids", () => {
    expect(sanitizeNotificationDocId("league-g1:game:espn/401")).toBe(
      "league-g1:game:espn_401"
    );
    const long = "x".repeat(200);
    expect(sanitizeNotificationDocId(long).length).toBe(128);
  });

  it("sets expireAt about 90 days after createdAt", () => {
    const created = new Date("2026-01-15T12:00:00.000Z");
    const expire = notificationExpireAt(created);
    expect(expire.getTime() - created.getTime()).toBe(
      NOTIFICATION_HISTORY_RETENTION_DAYS * 24 * 60 * 60 * 1000
    );
  });

  it("uses collapse id as doc id when present", () => {
    const { docId, data } = buildNotificationHistoryPayload(
      {
        userId: "u1",
        title: "You took the lead",
        body: "Nice work",
        prefType: "took_the_lead",
        extra: { groupId: "g1", weekId: "w1", deepLink: "pickems://home" },
        presentation: {
          payloadType: "lead",
          collapseId: "league-g1:lead:w1",
          subtitle: "Test League",
        },
      },
      new Date("2026-03-01T00:00:00.000Z")
    );
    expect(docId).toBe("league-g1:lead:w1");
    expect(data.type).toBe("lead");
    expect(data.prefType).toBe("took_the_lead");
    expect(data.groupId).toBe("g1");
    expect(data.weekId).toBe("w1");
    expect(data.deepLink).toBe("pickems://home");
    expect(data.subtitle).toBe("Test League");
    expect((data.expireAt as Timestamp).toDate().toISOString()).toBe(
      notificationExpireAt(new Date("2026-03-01T00:00:00.000Z")).toISOString()
    );
    expect(data.read).toBe(false);
  });

  it("auto-ids when collapse id is absent", () => {
    const { docId } = buildNotificationHistoryPayload({
      userId: "u1",
      title: "Reminder",
      body: "Locks soon",
      prefType: "deadline_reminder",
    });
    expect(docId).toBeNull();
  });

  it("truncates very long push copy", () => {
    const long = "a".repeat(600);
    expect(truncateForHistory(long, 500).length).toBeLessThanOrEqual(500);
    const { data } = buildNotificationHistoryPayload({
      userId: "u1",
      title: "t".repeat(300),
      body: long,
      prefType: "game_final",
    });
    expect((data.title as string).length).toBeLessThanOrEqual(200);
    expect((data.body as string).length).toBeLessThanOrEqual(500);
  });
});

describe("deliverPushAndRecordHistory", () => {
  it("starts push without waiting for a slow history write to finish", async () => {
    let pushFinished = false;
    let releaseHistory: (() => void) | undefined;
    const historyBlocked = new Promise<void>((resolve) => {
      releaseHistory = resolve;
    });

    const sendPush = async () => {
      pushFinished = true;
    };
    const recordHistory = async () => {
      await historyBlocked;
    };

    const deliverPromise = deliverPushAndRecordHistory(sendPush, recordHistory);
    await new Promise((r) => setTimeout(r, 0));
    expect(pushFinished).toBe(true);

    releaseHistory!();
    await deliverPromise;
  });

  it("still throws when push fails even if history succeeds", async () => {
    await expect(
      deliverPushAndRecordHistory(
        async () => {
          throw new Error("fcm down");
        },
        async () => undefined
      )
    ).rejects.toThrow("fcm down");
  });

  it("skips history when recordHistory is null", async () => {
    let sent = false;
    await deliverPushAndRecordHistory(async () => {
      sent = true;
    }, null);
    expect(sent).toBe(true);
  });
});