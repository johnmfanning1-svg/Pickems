import { HttpsError } from "firebase-functions/v2/https";

export type GroupDeleteDoc = {
  commissionerId?: string;
  memberIds?: string[];
  inviteCode?: string;
};

export type DeleteGroupAuthMode = "commissioner" | "soleMemberAccountDeletion";

/** Client-side dissolve must use a callable — started games block commissioner game deletes. */
export function assertDeleteGroupAuthorized(params: {
  callerUid: string;
  group: GroupDeleteDoc | undefined;
  mode: DeleteGroupAuthMode;
  callerIsAdmin?: boolean;
}): void {
  const { callerUid, group, mode, callerIsAdmin = false } = params;
  if (!group) {
    throw new HttpsError("not-found", "League not found.");
  }
  const memberIds = group.memberIds ?? [];
  if (mode === "commissioner") {
    if (group.commissionerId !== callerUid && !callerIsAdmin) {
      throw new HttpsError("permission-denied", "Only the commissioner can delete this league.");
    }
    return;
  }
  if (memberIds.length !== 1 || memberIds[0] !== callerUid) {
    throw new HttpsError(
      "permission-denied",
      "Account deletion can only dissolve a league when you are the only member."
    );
  }
}