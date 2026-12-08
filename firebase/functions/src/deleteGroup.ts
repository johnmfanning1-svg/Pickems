import { getFirestore, type Firestore } from "firebase-admin/firestore";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions";
import {
  assertDeleteGroupAuthorized,
  type DeleteGroupAuthMode,
  type GroupDeleteDoc,
} from "./deleteGroupLogic";

/** Fresh read immediately before delete — closes join-between-checks race for sole-member mode. */
export async function loadAndAuthorizeGroupDelete(
  db: Firestore,
  groupId: string,
  callerUid: string,
  mode: DeleteGroupAuthMode
): Promise<{ idempotent: true } | { idempotent: false; inviteCode?: string }> {
  const ref = db.collection("groups").doc(groupId);
  let snap = await ref.get();
  if (!snap.exists) {
    return { idempotent: true };
  }
  assertDeleteGroupAuthorized({
    callerUid,
    group: snap.data() as GroupDeleteDoc,
    mode,
  });

  snap = await ref.get();
  if (!snap.exists) {
    return { idempotent: true };
  }
  const group = snap.data() as GroupDeleteDoc;
  assertDeleteGroupAuthorized({ callerUid, group, mode });
  return { idempotent: false, inviteCode: group.inviteCode };
}

/** Removes the group document tree via Admin SDK, then top-level index rows. */
export async function deleteGroupTree(
  db: Firestore,
  groupId: string,
  inviteCode?: string
): Promise<void> {
  const groupRef = db.collection("groups").doc(groupId);
  await db.recursiveDelete(groupRef);
  if (inviteCode) {
    await db.collection("inviteCodes").doc(inviteCode).delete().catch(() => undefined);
  }
  await db.collection("publicLeagues").doc(groupId).delete().catch(() => undefined);
}

async function runDeleteGroupCallable(
  request: { auth?: { uid: string }; data?: unknown },
  mode: DeleteGroupAuthMode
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

  const authorized = await loadAndAuthorizeGroupDelete(db, groupId, auth.uid, mode);
  if (authorized.idempotent) {
    return { groupId, deleted: true, idempotent: true };
  }

  await deleteGroupTree(db, groupId, authorized.inviteCode);
  logger.info("deleteGroup", {
    groupId,
    callerUid: auth.uid,
    mode,
    idempotent: false,
  });
  return { groupId, deleted: true, idempotent: false };
}

/** Commissioner dissolves a league (Admin SDK bypasses started-game delete rules). */
export const deleteGroup = onCall(async (request) =>
  runDeleteGroupCallable(request, "commissioner")
);

/** Sole remaining member dissolves a league during account deletion. */
export const deleteGroupForAccountDeletion = onCall(async (request) =>
  runDeleteGroupCallable(request, "soleMemberAccountDeletion")
);