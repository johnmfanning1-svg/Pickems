import { describe, expect, it, vi } from "vitest";
import type { DocumentReference } from "firebase-admin/firestore";
import { PUSH_DEDUPE_RETRY_MS, completePushAfterClaim, shouldClaimPushDedupe } from "./pushDedupe";

describe("shouldClaimPushDedupe", () => {
  const now = 1_000_000;

  it("claims when no doc exists", () => {
    expect(shouldClaimPushDedupe(null, now)).toBe(true);
  });

  it("skips when already sent", () => {
    expect(shouldClaimPushDedupe({ status: "sent", claimedAt: now - 1000 }, now)).toBe(false);
  });

  it("skips overlapping runs with fresh pending", () => {
    expect(
      shouldClaimPushDedupe(
        { status: "pending", claimedAt: now - PUSH_DEDUPE_RETRY_MS + 60_000 },
        now
      )
    ).toBe(false);
  });

  it("retries stale pending claims", () => {
    expect(
      shouldClaimPushDedupe(
        { status: "pending", claimedAt: now - PUSH_DEDUPE_RETRY_MS - 1 },
        now
      )
    ).toBe(true);
  });
});

describe("completePushAfterClaim", () => {
  it("releases the marker when delivery fails", async () => {
    const ref = {
      delete: vi.fn().mockResolvedValue(undefined),
      set: vi.fn(),
    } as unknown as DocumentReference;
    await expect(completePushAfterClaim(ref, false)).resolves.toBe(false);
    expect(ref.delete).toHaveBeenCalled();
    expect(ref.set).not.toHaveBeenCalled();
  });

  it("marks sent when delivery succeeds", async () => {
    const ref = {
      delete: vi.fn(),
      set: vi.fn().mockResolvedValue(undefined),
    } as unknown as DocumentReference;
    await expect(completePushAfterClaim(ref, true)).resolves.toBe(true);
    expect(ref.set).toHaveBeenCalled();
    expect(ref.delete).not.toHaveBeenCalled();
  });
});