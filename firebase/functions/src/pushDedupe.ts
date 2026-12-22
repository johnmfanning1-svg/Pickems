import { FieldValue, Timestamp, type DocumentReference, type Firestore } from "firebase-admin/firestore";
import { toMillis } from "./scoring";

export const PUSH_DEDUPE_RETRY_MS = 60 * 60 * 1000;
export const PUSH_DEDUPE_TTL_DAYS = 90;

export type PushDedupeStatus = "pending" | "sent";

export type PushDedupeDoc = {
  kind?: unknown;
  status?: unknown;
  claimedAt?: unknown;
  sentAt?: unknown;
  expireAt?: unknown;
};

export function pushDedupeExpireAt(now: Date = new Date()): Date {
  const expire = new Date(now.getTime());
  expire.setUTCDate(expire.getUTCDate() + PUSH_DEDUPE_TTL_DAYS);
  return expire;
}

/** False when another run already sent or is still delivering (fresh pending). */
export function shouldClaimPushDedupe(
  existing: PushDedupeDoc | null | undefined,
  nowMs: number
): boolean {
  if (existing == null) return true;
  if (existing.status === "sent") return false;
  const claimedAt = toMillis(existing.claimedAt);
  // Legacy or partially written docs without claimedAt are safe to reclaim.
  if (claimedAt == null) return true;
  if (nowMs - claimedAt >= PUSH_DEDUPE_RETRY_MS) return true;
  return false;
}

export type ClaimPushDedupeResult = "claimed" | "busy" | "sent";

export async function claimPushDedupe(
  db: Firestore,
  dedupeRef: DocumentReference,
  payload: Record<string, unknown>,
  nowMs: number
): Promise<ClaimPushDedupeResult> {
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(dedupeRef);
    const existing = snap.exists ? (snap.data() as PushDedupeDoc) : null;
    if (!shouldClaimPushDedupe(existing, nowMs)) {
      return existing?.status === "sent" ? "sent" : "busy";
    }
    tx.set(dedupeRef, {
      ...payload,
      status: "pending" satisfies PushDedupeStatus,
      claimedAt: Timestamp.fromMillis(nowMs),
      expireAt: Timestamp.fromDate(pushDedupeExpireAt(new Date(nowMs))),
    });
    return "claimed";
  });
}

export async function markPushDedupeSent(dedupeRef: DocumentReference): Promise<void> {
  await dedupeRef.set(
    {
      status: "sent" satisfies PushDedupeStatus,
      sentAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
}

export async function releasePushDedupe(dedupeRef: DocumentReference): Promise<void> {
  await dedupeRef.delete();
}

/** Mark sent on success; release the claim when delivery fails so a later run can retry. */
export async function completePushAfterClaim(
  dedupeRef: DocumentReference,
  sent: boolean
): Promise<boolean> {
  if (!sent) {
    await releasePushDedupe(dedupeRef);
    return false;
  }
  await markPushDedupeSent(dedupeRef);
  return true;
}