import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import { shouldSendDeadlinePush, type MemberPushPrefFields } from "./deadlinePushPrefs";
import type { PushPresentation } from "./pushAlert";

/** v1: league chat already has a thread; inbox history can opt in later. */
export const NOTIFICATION_HISTORY_DENYLIST = new Set(["chat_message"]);

export const NOTIFICATION_HISTORY_RETENTION_DAYS = 90;

const MAX_HISTORY_TITLE = 200;
const MAX_HISTORY_BODY = 500;
const MAX_HISTORY_SUBTITLE = 100;
const MAX_COLLAPSE_DOC_ID_LENGTH = 128;

export function isNotificationHistoryDenied(prefType: string): boolean {
  return NOTIFICATION_HISTORY_DENYLIST.has(prefType);
}

export function shouldRecordNotificationHistory(
  prefType: string,
  userData: Parameters<typeof shouldSendDeadlinePush>[0],
  member?: MemberPushPrefFields
): boolean {
  if (isNotificationHistoryDenied(prefType)) {
    return false;
  }
  return shouldSendDeadlinePush(userData, prefType, member);
}

export function resolveStoredNotificationType(
  prefType: string,
  presentation?: PushPresentation
): string {
  return presentation?.payloadType ?? prefType;
}

/** Firestore doc ids cannot contain "/". */
export function sanitizeNotificationDocId(collapseId: string): string {
  const trimmed = collapseId.trim();
  if (!trimmed) {
    return "";
  }
  const sanitized = trimmed.replace(/\//g, "_");
  return sanitized.length <= MAX_COLLAPSE_DOC_ID_LENGTH
    ? sanitized
    : sanitized.slice(0, MAX_COLLAPSE_DOC_ID_LENGTH);
}

export function truncateForHistory(text: string, max: number): string {
  const trimmed = text.trim();
  if (trimmed.length <= max) {
    return trimmed;
  }
  return trimmed.slice(0, Math.max(0, max - 1)).trimEnd() + "…";
}

export function notificationExpireAt(createdAt: Date): Date {
  const expire = new Date(createdAt.getTime());
  expire.setUTCDate(expire.getUTCDate() + NOTIFICATION_HISTORY_RETENTION_DAYS);
  return expire;
}

export interface NotificationHistoryInput {
  userId: string;
  title: string;
  body: string;
  prefType: string;
  extra?: Record<string, string>;
  presentation?: PushPresentation;
}

export function buildNotificationHistoryPayload(
  input: NotificationHistoryInput,
  now: Date = new Date()
): { docId: string | null; data: Record<string, unknown> } {
  const type = resolveStoredNotificationType(input.prefType, input.presentation);
  const extra = input.extra ?? {};
  const data: Record<string, unknown> = {
    type,
    prefType: input.prefType,
    title: truncateForHistory(input.title, MAX_HISTORY_TITLE),
    body: truncateForHistory(input.body, MAX_HISTORY_BODY),
    createdAt: Timestamp.fromDate(now),
    expireAt: Timestamp.fromDate(notificationExpireAt(now)),
    read: false,
  };

  const subtitle = input.presentation?.subtitle;
  if (typeof subtitle === "string" && subtitle.trim()) {
    data.subtitle = truncateForHistory(subtitle, MAX_HISTORY_SUBTITLE);
  }
  if (typeof extra.groupId === "string" && extra.groupId) {
    data.groupId = extra.groupId;
  }
  if (typeof extra.weekId === "string" && extra.weekId) {
    data.weekId = extra.weekId;
  }
  if (typeof extra.gameId === "string" && extra.gameId) {
    data.gameId = extra.gameId;
  }
  if (typeof extra.deepLink === "string" && extra.deepLink) {
    data.deepLink = extra.deepLink;
  }
  if (typeof extra.result === "string" && extra.result) {
    data.result = extra.result;
  }

  const collapseRaw = input.presentation?.collapseId;
  const docId =
    typeof collapseRaw === "string" && collapseRaw.trim()
      ? sanitizeNotificationDocId(collapseRaw)
      : "";
  return { docId: docId || null, data };
}

export async function recordNotificationHistory(input: NotificationHistoryInput): Promise<void> {
  try {
    const { docId, data } = buildNotificationHistoryPayload(input);
    const collection = getFirestore()
      .collection("users")
      .doc(input.userId)
      .collection("notifications");
    if (docId) {
      await collection.doc(docId).set(data, { merge: true });
    } else {
      await collection.add(data);
    }
  } catch (err) {
    logger.error("notification history write failed", {
      userId: input.userId,
      type: input.prefType,
      error: String(err),
    });
  }
}

/** Run FCM send and history write in parallel so a slow history write never blocks push. */
export async function deliverPushAndRecordHistory(
  sendPush: () => Promise<void>,
  recordHistory: (() => Promise<void>) | null
): Promise<void> {
  if (!recordHistory) {
    await sendPush();
    return;
  }
  const results = await Promise.allSettled([sendPush(), recordHistory()]);
  if (results[0].status === "rejected") {
    throw results[0].reason;
  }
}