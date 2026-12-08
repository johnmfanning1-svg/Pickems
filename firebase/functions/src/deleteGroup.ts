import {
  getFirestore,
  type CollectionReference,
  type DocumentReference,
  type Firestore,
} from "firebase-admin/firestore";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions";
import { assertDeleteGroupAuthorized, type GroupDeleteDoc } from "./deleteGroupLogic";

const BATCH_SIZE = 400;

async function deleteCollection(ref: CollectionReference): Promise<number> {
  let removed = 0;
  // eslint-disable-next-line no-constant-condition
  while (true) {
    const snap = await ref.limit(BATCH_SIZE).get();
    if (snap.empty) break;
    const batch = ref.firestore.batch();
    for (const doc of snap.docs) {
      batch.delete(doc.ref);
    }
    await batch.commit();
    removed += snap.size;
    if (snap.size < BATCH_SIZE) break;
  }
  return removed;
}

async function deleteMessagesTree(groupRef: DocumentReference): Promise<number> {
  const messagesRef = groupRef.collection("messages");
  const messages = await messagesRef.get();
  let removed = 0;
  for (const message of messages.docs) {
    removed += await deleteCollection(message.ref.collection("reports"));
    await message.ref.delete();
    removed += 1;
  }
  return removed;
}

async function deleteNominationsTree(weekRef: DocumentReference): Promise<number> {
  const nominationsRef = weekRef.collection("nominations");
  const nominations = await nominationsRef.get();
  let removed = 0;
  for (const nomination of nominations.docs) {
    removed += await deleteCollection(nomination.ref.collection("vetoVotes"));
    await nomination.ref.delete();
    removed += 1;
  }
  return removed;
}

const WEEK_LEAF_COLLECTIONS = [
  "games",
  "picks",
  "submissions",
  "gameLock",
  "vetoes",
  "vetoTallies",
  "leadAlerts",
  "noPickAlerts",
] as const;

async function deleteWeekTree(weekRef: DocumentReference): Promise<void> {
  await deleteNominationsTree(weekRef);
  for (const name of WEEK_LEAF_COLLECTIONS) {
    await deleteCollection(weekRef.collection(name));
  }
  await weekRef.delete();
}

async function deleteGroupTree(db: Firestore, groupId: string): Promise<{ alreadyDeleted: boolean }> {
  const groupRef = db.collection("groups").doc(groupId);
  const groupSnap = await groupRef.get();
  if (!groupSnap.exists) {
    return { alreadyDeleted: true };
  }
  const group = groupSnap.data() as GroupDeleteDoc;
  const inviteCode = group.inviteCode;

  const weeks = await groupRef.collection("weeks").get();
  for (const week of weeks.docs) {
    await deleteWeekTree(week.ref);
  }

  await deleteCollection(groupRef.collection("members"));
  await deleteCollection(groupRef.collection("joinTickets"));
  await deleteCollection(groupRef.collection("seasons"));
  await deleteCollection(groupRef.collection("career"));
  await deleteMessagesTree(groupRef);

  const standings = await groupRef.collection("standings").get();
  for (const doc of standings.docs) {
    await doc.ref.delete();
  }

  if (inviteCode) {
    await db.collection("inviteCodes").doc(inviteCode).delete().catch(() => undefined);
  }
  await db.collection("publicLeagues").doc(groupId).delete().catch(() => undefined);
  await groupRef.delete();

  return { alreadyDeleted: false };
}

async function runDeleteGroupCallable(
  request: { auth?: { uid: string }; data?: unknown },
  mode: "commissioner" | "soleMemberAccountDeletion"
) {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  const data = (request.data ?? {}) as { groupId?: unknown };
  if (typeof data.groupId !== "string" || data.groupId.trim().length === 0) {
    throw new HttpsError("invalid-argument", "`groupId` is required.");
  }
  const groupId = data.groupId.trim();
  const db = getFirestore();
  const groupSnap = await db.collection("groups").doc(groupId).get();
  if (!groupSnap.exists) {
    return { groupId, deleted: true, idempotent: true };
  }
  const group = groupSnap.data() as GroupDeleteDoc;

  assertDeleteGroupAuthorized({
    callerUid: auth.uid,
    group,
    mode,
  });

  const result = await deleteGroupTree(db, groupId);
  logger.info("deleteGroup", {
    groupId,
    callerUid: auth.uid,
    mode,
    idempotent: result.alreadyDeleted,
  });
  return { groupId, deleted: true, idempotent: result.alreadyDeleted };
}

/** Commissioner dissolves a league (Admin SDK bypasses started-game delete rules). */
export const deleteGroup = onCall(async (request) =>
  runDeleteGroupCallable(request, "commissioner")
);

/** Sole remaining member dissolves a league during account deletion. */
export const deleteGroupForAccountDeletion = onCall(async (request) =>
  runDeleteGroupCallable(request, "soleMemberAccountDeletion")
);