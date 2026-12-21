import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { initializeApp, getApps, deleteApp, type App } from "firebase-admin/app";
import { getFirestore, type Firestore } from "firebase-admin/firestore";
import { deleteGroupTree } from "./deleteGroup";

const emulatorHost = process.env.FIRESTORE_EMULATOR_HOST;
const describeEmulator = emulatorHost ? describe : describe.skip;

describeEmulator("deleteGroupTree (Firestore emulator)", () => {
  const groupId = "emu-delete-group";
  const otherGroupId = "emu-delete-other-league";
  const weekId = "2026-W3";
  let app: App;
  let db: Firestore;

  beforeAll(async () => {
    if (!getApps().length) {
      app = initializeApp({ projectId: "pickems-rules-test" });
    } else {
      app = getApps()[0]!;
    }
    db = getFirestore();
  });

  afterAll(async () => {
    if (app) {
      await deleteApp(app);
    }
  });

  async function seedFullGroupTree() {
    const groupRef = db.collection("groups").doc(groupId);
    await groupRef.set({
      name: "Emulator League",
      commissionerId: "comm",
      memberIds: ["comm"],
      inviteCode: "EMU1",
      isPublic: true,
    });
    await db.collection("inviteCodes").doc("EMU1").set({ groupId });
    await db.collection("publicLeagues").doc(groupId).set({ groupId, name: "Emulator League" });

    await groupRef.collection("members").doc("comm").set({ role: "commissioner" });
    await groupRef.collection("joinTickets").doc("comm").set({ at: new Date() });
    await groupRef.collection("seasons").doc("2026").set({ year: 2026 });
    await groupRef.collection("career").doc("comm").set({ wins: 0 });
    await groupRef
      .collection("standings")
      .doc("current")
      .set({ entries: [{ id: "comm", weeklyWins: 1 }] });
    const messageRef = groupRef.collection("messages").doc("m1");
    await messageRef.set({ text: "hi", userId: "comm", groupId });
    await messageRef.collection("reports").doc("r1").set({ reason: "spam" });

    const weekRef = groupRef.collection("weeks").doc(weekId);
    await weekRef.set({ status: "picking", weekNumber: 3 });
    await weekRef.collection("games").doc("g1").set({ kickoff: new Date(), status: "in_progress" });
    await weekRef.collection("picks").doc("comm").set({ picks: { g1: "home" } });
    await weekRef.collection("submissions").doc("comm").set({ userId: "comm" });
    await weekRef.collection("revealedPicks").doc("g1").set({ home: 3 });
    await weekRef.collection("gameLock").doc("current").set({ kickoffs: {} });
    await weekRef.collection("vetoes").doc("v1").set({});
    await weekRef.collection("vetoTallies").doc("n1").set({ count: 1 });
    await weekRef.collection("leadAlerts").doc("comm").set({});
    await weekRef.collection("noPickAlerts").doc("comm").set({ gameIds: [] });
    const nomRef = weekRef.collection("nominations").doc("n1");
    await nomRef.set({ submittedBy: "comm" });
    await nomRef.collection("vetoVotes").doc("v1").set({ vote: true });
  }

  async function seedOtherLeague() {
    await db.collection("groups").doc(otherGroupId).set({
      name: "Untouched League",
      commissionerId: "other-comm",
      memberIds: ["other-comm"],
      inviteCode: "OTHER",
    });
  }

  it(
    "recursiveDelete leaves no documents under groups/{id}",
    async () => {
      await seedFullGroupTree();
      await seedOtherLeague();
      await deleteGroupTree(db, groupId, "EMU1");

      const groupRef = db.collection("groups").doc(groupId);
      expect((await groupRef.get()).exists).toBe(false);

      const subcollections = await groupRef.listCollections();
      expect(subcollections).toHaveLength(0);

      expect((await db.collection("inviteCodes").doc("EMU1").get()).exists).toBe(false);
      expect((await db.collection("publicLeagues").doc(groupId).get()).exists).toBe(false);

      expect((await db.collection("groups").doc(otherGroupId).get()).exists).toBe(true);
    },
    60_000
  );

  it(
    "second deleteGroupTree call is a no-op when the league is already gone",
    async () => {
      await seedFullGroupTree();
      await deleteGroupTree(db, groupId, "EMU1");
      await expect(deleteGroupTree(db, groupId, "EMU1")).resolves.toBeUndefined();
      expect((await db.collection("groups").doc(groupId).get()).exists).toBe(false);
    },
    60_000
  );
});