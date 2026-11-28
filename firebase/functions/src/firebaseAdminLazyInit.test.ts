import { describe, it, expect, vi, beforeEach } from "vitest";

/**
 * Regression guard: index.ts imports many modules before `initializeApp()`.
 * These must not call `getFirestore()` / `getMessaging()` at module load.
 */
describe("firebase admin lazy module load", () => {
  beforeEach(() => {
    vi.resetModules();
  });

  async function expectImportWithoutFirestore(mod: string): Promise<void> {
    const getFirestore = vi.fn(() => {
      throw new Error("getFirestore must not run at import");
    });
    vi.doMock("firebase-admin/firestore", () => ({
      getFirestore,
      Timestamp: { fromMillis: (ms: number) => ({ toMillis: () => ms }) },
      FieldValue: {},
    }));
    vi.doMock("firebase-admin/messaging", () => ({
      getMessaging: vi.fn(() => {
        throw new Error("getMessaging must not run at import");
      }),
    }));
    await import(mod);
    expect(getFirestore).not.toHaveBeenCalled();
    vi.doUnmock("firebase-admin/firestore");
    vi.doUnmock("firebase-admin/messaging");
  }

  const safeModules = [
    "./pickAllEligible",
    "./shortSlate",
    "./regularSeasonSpecialWeek",
    "./pickemsOpenNotify",
    "./pickLock",
    "./bowlWeek",
    "./skipPickAllEligibleSlate",
  ] as const;

  it.each(safeModules)("%s imports without top-level Firestore", async (mod) => {
    await expectImportWithoutFirestore(mod);
  });
});