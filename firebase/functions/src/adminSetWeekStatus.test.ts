import { describe, expect, it } from "vitest";
import { HttpsError } from "firebase-functions/v2/https";
import { assertAdminSetWeekStatusAllowed } from "./adminWeekStatus";

function codeOf(run: () => void): string | undefined {
  try {
    run();
    return undefined;
  } catch (err) {
    if (err instanceof HttpsError) return err.code;
    throw err;
  }
}

describe("assertAdminSetWeekStatusAllowed", () => {
  it("denies a commissioner changing a week that is already scored", () => {
    expect(
      codeOf(() =>
        assertAdminSetWeekStatusAllowed({
          beforeStatus: "scored",
          requestedStatus: "picking",
          callerIsAdmin: false,
        })
      )
    ).toBe("failed-precondition");
  });

  it("denies a commissioner setting status to scored", () => {
    expect(
      codeOf(() =>
        assertAdminSetWeekStatusAllowed({
          beforeStatus: "locked",
          requestedStatus: "scored",
          callerIsAdmin: false,
        })
      )
    ).toBe("failed-precondition");
  });

  it("allows a super-admin to change a scored week", () => {
    expect(
      codeOf(() =>
        assertAdminSetWeekStatusAllowed({
          beforeStatus: "scored",
          requestedStatus: "picking",
          callerIsAdmin: true,
        })
      )
    ).toBeUndefined();
  });

  it("allows a super-admin to set status scored", () => {
    expect(
      codeOf(() =>
        assertAdminSetWeekStatusAllowed({
          beforeStatus: "locked",
          requestedStatus: "scored",
          callerIsAdmin: true,
        })
      )
    ).toBeUndefined();
  });
});