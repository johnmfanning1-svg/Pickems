import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const supportDocGet = vi.fn();
const supportAdd = vi.fn();

vi.mock("firebase-admin/firestore", () => ({
  getFirestore: () => ({
    doc: () => ({ get: supportDocGet }),
    collection: () => ({
      add: supportAdd,
    }),
  }),
  FieldValue: { serverTimestamp: () => ({}) },
}));

vi.mock("firebase-functions", () => ({
  logger: {
    debug: vi.fn(),
    warn: vi.fn(),
    info: vi.fn(),
    error: vi.fn(),
  },
  defineString: () => ({ value: () => "" }),
}));

import { storeSupportMessageAndNotify } from "./support";

describe("storeSupportMessageAndNotify", () => {
  const originalFetch = globalThis.fetch;

  beforeEach(() => {
    supportDocGet.mockReset();
    supportAdd.mockReset();
    supportAdd.mockResolvedValue({ id: "stored-doc-id" });
    supportDocGet.mockResolvedValue({ data: () => ({}) });
    globalThis.fetch = vi.fn().mockRejectedValue(new Error("webhook offline")) as typeof fetch;
  });

  afterEach(() => {
    globalThis.fetch = originalFetch;
  });

  it("resolves when the webhook POST fails after a successful persist", async () => {
    await expect(
      storeSupportMessageAndNotify(
        {
          name: "Sam",
          email: "sam@example.com",
          subject: "",
          message: "Still works",
          honey: "",
        },
        "203.0.113.1"
      )
    ).resolves.toBeUndefined();
    expect(supportAdd).toHaveBeenCalledTimes(1);
  });

  it("resolves when adminConfig/support get rejects during webhook notify", async () => {
    supportDocGet
      .mockResolvedValueOnce({ data: () => ({}) })
      .mockRejectedValueOnce(new Error("firestore unavailable"));

    await expect(
      storeSupportMessageAndNotify(
        {
          name: "Sam",
          email: "sam@example.com",
          subject: "",
          message: "Persist ok",
          honey: "",
        },
        "203.0.113.1"
      )
    ).resolves.toBeUndefined();
    expect(supportAdd).toHaveBeenCalledTimes(1);
  });
});