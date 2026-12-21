import { describe, expect, it, vi } from "vitest";
import { HttpsError } from "firebase-functions/v2/https";
import { assertDeleteGroupAuthorized, type GroupDeleteDoc } from "./deleteGroupLogic";
import { executeDeleteGroupCallable, loadAndAuthorizeGroupDelete } from "./deleteGroup";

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

  it("allows a platform admin who is not the commissioner", () => {
    expect(
      codeOf(() =>
        assertDeleteGroupAuthorized({
          callerUid: "admin-user",
          group,
          mode: "commissioner",
          callerIsAdmin: true,
        })
      )
    ).toBeUndefined();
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

describe("executeDeleteGroupCallable", () => {
  it("rejects unauthenticated callers", async () => {
    await expect(
      executeDeleteGroupCallable({ data: { groupId: "g1" } }, "commissioner")
    ).rejects.toMatchObject({ code: "unauthenticated" });
  });

  it("rejects a missing groupId", async () => {
    await expect(
      executeDeleteGroupCallable({ auth: { uid: "comm" }, data: {} }, "commissioner")
    ).rejects.toMatchObject({ code: "invalid-argument" });
  });
});

describe("loadAndAuthorizeGroupDelete", () => {
  it("returns idempotent when the group is already gone", async () => {
    const db = {
      collection: () => ({
        doc: () => ({
          get: vi.fn().mockResolvedValue({ exists: false }),
        }),
      }),
    };
    const result = await loadAndAuthorizeGroupDelete(
      db as never,
      "g1",
      "solo",
      "soleMemberAccountDeletion"
    );
    expect(result).toEqual({ idempotent: true });
  });

  it("denies sole-member delete when a join lands between reads", async () => {
    const sole: GroupDeleteDoc = { commissionerId: "c", memberIds: ["solo"] };
    const joined: GroupDeleteDoc = { commissionerId: "c", memberIds: ["solo", "newbie"] };
    const get = vi
      .fn()
      .mockResolvedValueOnce({ exists: true, data: () => sole })
      .mockResolvedValueOnce({ exists: true, data: () => joined });
    const db = {
      collection: () => ({
        doc: () => ({ get }),
      }),
    };
    await expect(
      loadAndAuthorizeGroupDelete(db as never, "g1", "solo", "soleMemberAccountDeletion")
    ).rejects.toMatchObject({ code: "permission-denied" });
    expect(get).toHaveBeenCalledTimes(2);
  });
});