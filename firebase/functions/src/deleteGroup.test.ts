import { describe, expect, it } from "vitest";
import { HttpsError } from "firebase-functions/v2/https";
import { assertDeleteGroupAuthorized, type GroupDeleteDoc } from "./deleteGroupLogic";

const group: GroupDeleteDoc = {
  commissionerId: "comm",
  memberIds: ["comm", "member"],
  inviteCode: "ABC123",
};

function codeOf(fn: () => void): string | undefined {
  try {
    fn();
    return undefined;
  } catch (err) {
    if (err instanceof HttpsError) return err.code;
    throw err;
  }
}

describe("assertDeleteGroupAuthorized: commissioner deleteGroup", () => {
  it("allows the commissioner", () => {
    expect(
      codeOf(() =>
        assertDeleteGroupAuthorized({ callerUid: "comm", group, mode: "commissioner" })
      )
    ).toBeUndefined();
  });

  it("denies a non-commissioner member", () => {
    expect(
      codeOf(() =>
        assertDeleteGroupAuthorized({ callerUid: "member", group, mode: "commissioner" })
      )
    ).toBe("permission-denied");
  });

  it("denies when the league is missing", () => {
    expect(
      codeOf(() =>
        assertDeleteGroupAuthorized({ callerUid: "comm", group: undefined, mode: "commissioner" })
      )
    ).toBe("not-found");
  });
});

describe("assertDeleteGroupAuthorized: sole-member account deletion", () => {
  const sole: GroupDeleteDoc = { commissionerId: "solo", memberIds: ["solo"] };

  it("allows the only member", () => {
    expect(
      codeOf(() =>
        assertDeleteGroupAuthorized({
          callerUid: "solo",
          group: sole,
          mode: "soleMemberAccountDeletion",
        })
      )
    ).toBeUndefined();
  });

  it("denies a multi-member non-commissioner", () => {
    expect(
      codeOf(() =>
        assertDeleteGroupAuthorized({
          callerUid: "member",
          group,
          mode: "soleMemberAccountDeletion",
        })
      )
    ).toBe("permission-denied");
  });

  it("denies the commissioner when other members remain", () => {
    expect(
      codeOf(() =>
        assertDeleteGroupAuthorized({
          callerUid: "comm",
          group,
          mode: "soleMemberAccountDeletion",
        })
      )
    ).toBe("permission-denied");
  });
});