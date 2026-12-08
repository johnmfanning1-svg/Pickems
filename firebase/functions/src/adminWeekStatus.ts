import { HttpsError } from "firebase-functions/v2/https";

/** Guards `adminSetWeekStatus` — scoring sets `scored`; operators cannot. */
export function assertAdminSetWeekStatusAllowed(input: {
  beforeStatus: unknown;
  requestedStatus: string;
  callerIsAdmin: boolean;
}): void {
  const beforeStatus = typeof input.beforeStatus === "string" ? input.beforeStatus : undefined;
  if (beforeStatus === "scored" && !input.callerIsAdmin) {
    throw new HttpsError(
      "failed-precondition",
      "This week is already scored. Only a super-admin can change it."
    );
  }
  if (input.requestedStatus === "scored" && !input.callerIsAdmin) {
    throw new HttpsError(
      "failed-precondition",
      "Only automatic scoring or a super-admin can mark a week scored."
    );
  }
}
