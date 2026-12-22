import { readFileSync, existsSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, resolve } from "node:path";
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import {
  doc,
  collection,
  getDoc,
  getDocs,
  setDoc,
  updateDoc,
  deleteDoc,
  deleteField,
  runTransaction,
  query,
  where,
  serverTimestamp,
  arrayUnion,
  arrayRemove,
  increment,
} from "firebase/firestore";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";

const here = dirname(fileURLToPath(import.meta.url));

const GROUP_ID = "group1";
const WEEK_ID = "2026-W3";
const COMMISH = "commish";
const MEMBER = "member";
const OTHER_MEMBER = "member2";
const OUTSIDER = "outsider";
const ADMIN_UID = "superadmin";

let testEnv;
const rulesLogPath = resolve(here, "..", "firestore-debug.log");
let rulesLogCursor = 0;

/** Signed-in context with the super-admin custom claim. */
function adminCtx() {
  return testEnv.authenticatedContext(ADMIN_UID, { admin: true });
}

async function seed() {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, "groups", GROUP_ID), {
      id: GROUP_ID,
      name: "Test League",
      inviteCode: "ABC123",
      commissionerId: COMMISH,
      memberIds: [COMMISH, MEMBER, OTHER_MEMBER],
      isPublic: false,
    });
    await setDoc(doc(db, "inviteCodes", "ABC123"), { groupId: GROUP_ID });
    for (const uid of [COMMISH, MEMBER, OTHER_MEMBER]) {
      await setDoc(doc(db, "groups", GROUP_ID, "members", uid), {
        id: uid,
        displayName: uid,
        avatarColorHex: "#DC2626",
        role: uid === COMMISH ? "commissioner" : "member",
        seasonWins: 0,
        seasonLosses: 0,
      });
    }
    // `picking` with a future deadline: picks are open and not yet public.
    await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID), {
      id: WEEK_ID,
      seasonYear: 2026,
      weekNumber: 3,
      status: "picking",
      slateSize: 5,
      nominationCount: 5,
      pickDeadline: new Date(Date.now() + 60 * 60 * 1000),
    });
    for (const uid of [MEMBER, OTHER_MEMBER]) {
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", uid), {
        id: uid,
        userId: uid,
        displayName: uid,
        picks: { game1: "home" },
        isLocked: false,
      });
    }
    await setDoc(doc(db, "groups", GROUP_ID, "messages", "msg1"), {
      id: "msg1",
      groupId: GROUP_ID,
      weekId: null,
      userId: MEMBER,
      displayName: MEMBER,
      avatarColorHex: "#DC2626",
      text: "roll tide",
      createdAt: new Date(),
      isDeleted: false,
      reportCount: 0,
    });
    await setDoc(doc(db, "appConfig", "live"), { chatEnabled: true, minimumBuild: 230 });
  });
}

function newMessage(uid, overrides = {}) {
  return {
    id: "new1",
    groupId: GROUP_ID,
    weekId: null,
    userId: uid,
    displayName: uid,
    avatarColorHex: "#DC2626",
    text: "hello",
    createdAt: serverTimestamp(),
    isDeleted: false,
    reportCount: 0,
    ...overrides,
  };
}

beforeAll(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: "pickems-rules-test",
    firestore: {
      rules: readFileSync(resolve(here, "..", "firestore.rules"), "utf8"),
      host: process.env.FIRESTORE_EMULATOR_HOST?.split(":")[0] ?? "127.0.0.1",
      port: Number(process.env.FIRESTORE_EMULATOR_HOST?.split(":")[1] ?? 8080),
    },
  });
  rulesLogCursor = existsSync(rulesLogPath) ? statSync(rulesLogPath).size : 0;
});

afterAll(async () => {
  if (existsSync(rulesLogPath)) {
    const fresh = readFileSync(rulesLogPath).subarray(rulesLogCursor).toString("utf8");
    if (fresh.includes("1000 expressions")) {
      throw new Error(
        "Firestore rules hit the 1,000-expression evaluation limit. New emulator log tail:\n" +
          fresh.slice(-2000)
      );
    }
  }
  await testEnv?.cleanup();
});

afterEach(async () => {
  await testEnv.clearFirestore();
});

describe("chat messages", () => {
  it("lets a member read the thread and keeps a non-member out", async () => {
    await seed();
    const messages = collection(testEnv.authenticatedContext(MEMBER).firestore(), "groups", GROUP_ID, "messages");
    await assertSucceeds(getDocs(messages));

    const outsiderMessages = collection(
      testEnv.authenticatedContext(OUTSIDER).firestore(),
      "groups",
      GROUP_ID,
      "messages"
    );
    await assertFails(getDocs(outsiderMessages));
  });

  it("lets a super admin read a thread in a group they are not in", async () => {
    await seed();
    const messages = collection(adminCtx().firestore(), "groups", GROUP_ID, "messages");
    await assertSucceeds(getDocs(messages));
  });

  it("accepts a well-formed message from a member", async () => {
    await seed();
    const db = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      setDoc(doc(db, "groups", GROUP_ID, "messages", "new1"), newMessage(MEMBER))
    );
  });

  it("rejects a spoofed author, empty text, and 501 characters", async () => {
    await seed();
    const db = testEnv.authenticatedContext(MEMBER).firestore();
    const ref = doc(db, "groups", GROUP_ID, "messages", "new1");

    await assertFails(setDoc(ref, newMessage(MEMBER, { userId: OTHER_MEMBER })));
    await assertFails(setDoc(ref, newMessage(MEMBER, { text: "" })));
    await assertFails(setDoc(ref, newMessage(MEMBER, { text: "x".repeat(501) })));
    await assertSucceeds(setDoc(ref, newMessage(MEMBER, { text: "x".repeat(500) })));
  });

  it("rejects a client-forged reportCount or backdated createdAt", async () => {
    await seed();
    const db = testEnv.authenticatedContext(MEMBER).firestore();
    const ref = doc(db, "groups", GROUP_ID, "messages", "new1");

    await assertFails(setDoc(ref, newMessage(MEMBER, { reportCount: 3 })));
    await assertFails(setDoc(ref, newMessage(MEMBER, { isDeleted: true })));
    // A backdated timestamp would let a client pin a message to the top.
    await assertFails(setDoc(ref, newMessage(MEMBER, { createdAt: new Date(0) })));
  });

  it("lets the author edit text but not another member", async () => {
    await seed();
    const authorDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      updateDoc(doc(authorDb, "groups", GROUP_ID, "messages", "msg1"), { text: "war eagle" })
    );

    const otherDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    await assertFails(
      updateDoc(doc(otherDb, "groups", GROUP_ID, "messages", "msg1"), { text: "hacked" })
    );
  });

  it("lets a non-author change only reactions", async () => {
    await seed();
    const db = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    const ref = doc(db, "groups", GROUP_ID, "messages", "msg1");

    await assertSucceeds(updateDoc(ref, { reactions: { "🔥": [OTHER_MEMBER] } }));
    // Reactions may not be used as a trojan horse for text or the report count.
    await assertFails(updateDoc(ref, { reactions: { "🔥": [OTHER_MEMBER] }, text: "nope" }));
    await assertFails(updateDoc(ref, { reportCount: 5 }));
  });

  it("lets the commissioner soft-delete and a super admin hard-delete", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      updateDoc(doc(commishDb, "groups", GROUP_ID, "messages", "msg1"), { isDeleted: true })
    );
    await assertSucceeds(deleteDoc(doc(adminCtx().firestore(), "groups", GROUP_ID, "messages", "msg1")));
  });

  it("lets a member report a message only under their own uid", async () => {
    await seed();
    const db = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    const base = ["groups", GROUP_ID, "messages", "msg1", "reports"];
    await assertSucceeds(
      setDoc(doc(db, ...base, OTHER_MEMBER), {
        reporterUid: OTHER_MEMBER,
        reason: "abuse",
        createdAt: serverTimestamp(),
      })
    );
    await assertFails(
      setDoc(doc(db, ...base, MEMBER), {
        reporterUid: MEMBER,
        reason: "abuse",
        createdAt: serverTimestamp(),
      })
    );
  });
});

describe("appConfig and adminAudit", () => {
  it("lets any signed-in client read appConfig but only an admin write it", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(getDoc(doc(memberDb, "appConfig", "live")));
    await assertFails(updateDoc(doc(memberDb, "appConfig", "live"), { chatEnabled: false }));

    await assertSucceeds(
      updateDoc(doc(adminCtx().firestore(), "appConfig", "live"), { chatEnabled: false })
    );
  });

  it("keeps adminAudit admin-only and append-only", async () => {
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(setDoc(doc(memberDb, "adminAudit", "e1"), { action: "nope" }));
    await assertFails(getDoc(doc(memberDb, "adminAudit", "e1")));

    const adminDb = adminCtx().firestore();
    await assertSucceeds(
      setDoc(doc(adminDb, "adminAudit", "e1"), {
        actorUid: ADMIN_UID,
        action: "adminSetWeekStatus",
        targetPath: `groups/${GROUP_ID}`,
        createdAt: serverTimestamp(),
      })
    );
    await assertSucceeds(getDoc(doc(adminDb, "adminAudit", "e1")));
    await assertFails(updateDoc(doc(adminDb, "adminAudit", "e1"), { action: "tampered" }));
    await assertFails(deleteDoc(doc(adminDb, "adminAudit", "e1")));
  });
});

describe("alert center", () => {
  it("exposes published app messages to signed-in clients only", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "appMessages", "pub1"), {
        title: "Shipped",
        body: "Alert Center is live.",
        published: true,
        createdAt: new Date(),
        publishedAt: new Date(),
      });
      await setDoc(doc(db, "appMessages", "draft1"), {
        title: "Draft",
        body: "Not yet",
        published: false,
        createdAt: new Date(),
      });
    });

    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(getDoc(doc(memberDb, "appMessages", "pub1")));
    await assertFails(getDoc(doc(memberDb, "appMessages", "draft1")));
    await assertFails(
      setDoc(doc(memberDb, "appMessages", "spam"), {
        title: "nope",
        body: "nope",
        published: true,
      })
    );
    await assertFails(deleteDoc(doc(memberDb, "appMessages", "pub1")));

    const adminDb = adminCtx().firestore();
    await assertSucceeds(
      setDoc(doc(adminDb, "appMessages", "admin1"), {
        title: "From ops",
        body: "Hello",
        published: true,
        createdAt: serverTimestamp(),
        publishedAt: serverTimestamp(),
      })
    );
    await assertSucceeds(
      setDoc(doc(adminDb, "appMessages", "draft2"), {
        title: "Draft",
        body: "Hidden",
        published: false,
        createdAt: serverTimestamp(),
      })
    );
  });

  it("denies client access to push dedupe markers", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "users", MEMBER, "pushDedupe", "playoffPickable_g1"), {
        kind: "playoffPickable",
        status: "sent",
        expireAt: new Date("2026-06-01T12:00:00.000Z"),
      });
    });

    const ownerDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(getDoc(doc(ownerDb, "users", MEMBER, "pushDedupe", "playoffPickable_g1")));
    await assertFails(
      setDoc(doc(ownerDb, "users", MEMBER, "pushDedupe", "forged"), {
        kind: "playoffPickable",
        status: "pending",
      })
    );
    await assertFails(deleteDoc(doc(ownerDb, "users", MEMBER, "pushDedupe", "playoffPickable_g1")));
  });

  it("keeps notification history server-written and limits client updates to read state", async () => {
    const createdAt = new Date("2026-03-01T12:00:00.000Z");
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "users", MEMBER, "notifications", "n1"), {
        type: "deadline_reminder",
        prefType: "deadline_reminder",
        title: "Locks soon",
        body: "Pick before kickoff",
        createdAt,
        expireAt: new Date("2026-06-01T12:00:00.000Z"),
        read: false,
      });
    });

    const ownerDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(getDoc(doc(ownerDb, "users", MEMBER, "notifications", "n1")));
    await assertSucceeds(
      getDocs(collection(ownerDb, "users", MEMBER, "notifications"))
    );
    await assertSucceeds(
      updateDoc(doc(ownerDb, "users", MEMBER, "notifications", "n1"), {
        read: true,
        readAt: serverTimestamp(),
      })
    );
    await assertFails(
      updateDoc(doc(ownerDb, "users", MEMBER, "notifications", "n1"), {
        read: true,
        readAt: "not-a-timestamp",
      })
    );
    await assertFails(
      updateDoc(doc(ownerDb, "users", MEMBER, "notifications", "n1"), {
        title: "tampered",
      })
    );
    await assertFails(
      setDoc(doc(ownerDb, "users", MEMBER, "notifications", "forged"), {
        type: "game_final",
        prefType: "game_final",
        title: "Fake",
        body: "Fake",
        createdAt,
        read: false,
      })
    );
    await assertFails(deleteDoc(doc(ownerDb, "users", MEMBER, "notifications", "n1")));

    const otherDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    await assertFails(getDoc(doc(otherDb, "users", MEMBER, "notifications", "n1")));
  });

  it("lets owners manage only their appMessageReads receipts", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "appMessages", "m1"), {
        title: "Hello",
        body: "World",
        published: true,
        publishedAt: new Date(),
        createdAt: new Date(),
      });
    });

    const ownerDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      setDoc(doc(ownerDb, "users", MEMBER, "appMessageReads", "m1"), {
        readAt: serverTimestamp(),
      })
    );
    await assertSucceeds(
      updateDoc(doc(ownerDb, "users", MEMBER, "appMessageReads", "m1"), {
        readAt: serverTimestamp(),
      })
    );
    await assertSucceeds(deleteDoc(doc(ownerDb, "users", MEMBER, "appMessageReads", "m1")));
    await assertFails(
      setDoc(doc(ownerDb, "users", MEMBER, "appMessageReads", "m1"), {
        readAt: serverTimestamp(),
        extra: "nope",
      })
    );

    const otherDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    await assertFails(
      setDoc(doc(otherDb, "users", MEMBER, "appMessageReads", "m1"), {
        readAt: serverTimestamp(),
      })
    );
  });

  it("denies unauthenticated access to alert center collections", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "appMessages", "pub2"), {
        title: "Hi",
        body: "There",
        published: true,
        publishedAt: new Date(),
        createdAt: new Date(),
      });
    });

    const anonDb = testEnv.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(anonDb, "appMessages", "pub2")));
    await assertFails(getDoc(doc(anonDb, "users", MEMBER, "notifications", "n1")));
  });
});

describe("support inbox", () => {
  it("keeps the public support inbox admin-only and function-written", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "supportMessages", "m1"), {
        email: "fan@example.com",
        message: "help",
        createdAt: new Date(),
      });
      await setDoc(doc(db, "adminConfig", "support"), {
        inboxEmail: "ops@example.com",
      });
    });

    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(getDoc(doc(memberDb, "supportMessages", "m1")));
    await assertFails(
      setDoc(doc(memberDb, "supportMessages", "from-web"), {
        email: "fan@example.com",
        message: "spam",
      })
    );
    await assertFails(getDoc(doc(memberDb, "adminConfig", "support")));
    await assertFails(
      setDoc(doc(memberDb, "adminConfig", "support"), { inboxEmail: "stolen@example.com" })
    );

    const adminDb = adminCtx().firestore();
    await assertSucceeds(getDoc(doc(adminDb, "supportMessages", "m1")));
    await assertSucceeds(getDoc(doc(adminDb, "adminConfig", "support")));
    await assertSucceeds(
      setDoc(doc(adminDb, "adminConfig", "support"), { inboxEmail: "ops@example.com" })
    );
    await assertFails(
      setDoc(doc(adminDb, "supportMessages", "from-portal"), { message: "nope" })
    );
    await assertSucceeds(deleteDoc(doc(adminDb, "supportMessages", "m1")));
  });
});

describe("super admin blast radius", () => {
  it("lets an admin write a group they are not a member of", async () => {
    await seed();
    const adminDb = adminCtx().firestore();
    await assertSucceeds(updateDoc(doc(adminDb, "groups", GROUP_ID), { name: "Renamed by admin" }));
    await assertSucceeds(
      updateDoc(doc(adminDb, "groups", GROUP_ID, "weeks", WEEK_ID), { slateSize: 8 })
    );
    await assertSucceeds(getDocs(collection(adminDb, "groups", GROUP_ID, "members")));
  });

  it("lets a commissioner persist rules.pickMode on the group doc", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      updateDoc(doc(commishDb, "groups", GROUP_ID), {
        rules: {
          selectionMode: "member",
          selectionsPerMember: 3,
          slateSize: 12,
          pickDeadline: "firstKickoff",
          tieBreaker: "commissionerOverride",
          customDeadlineHour: 18,
          customDeadlineMinute: 0,
          allowConfidencePick: false,
          allowLatePicks: false,
          latePickPenaltyWins: 1,
          pickMode: "straightUp",
        },
      })
    );
  });

  it("still blocks a signed-in non-admin, non-member from the same writes", async () => {
    await seed();
    const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
    await assertFails(updateDoc(doc(outsiderDb, "groups", GROUP_ID), { name: "hijacked" }));
    await assertFails(
      updateDoc(doc(outsiderDb, "groups", GROUP_ID, "weeks", WEEK_ID), { slateSize: 99 })
    );
    await assertFails(getDocs(collection(outsiderDb, "groups", GROUP_ID, "members")));
    // The unscoped group list is the claim's privilege, not any signed-in user's.
    await assertFails(getDocs(collection(outsiderDb, "groups")));
    await assertSucceeds(getDocs(collection(adminCtx().firestore(), "groups")));
  });

  it("keeps the membership-scoped group list working for members", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      getDocs(query(collection(memberDb, "groups"), where("memberIds", "array-contains", MEMBER)))
    );
  });
});

describe("existing invariants (regression)", () => {
  it("keeps a member's own pick readable pre-deadline and others' hidden", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const own = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    const theirs = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER);

    await assertSucceeds(getDoc(own));
    await assertFails(getDoc(theirs));
    // The admin portal's pick grid depends on this read.
    await assertSucceeds(
      getDoc(doc(adminCtx().firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER))
    );
  });

  it("keeps the commissioner week field allow-list in force for the commissioner", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const week = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);

    await assertSucceeds(updateDoc(week, { pickMode: "straightUp" }));
    await assertSucceeds(updateDoc(week, { status: "locked", lockedAt: new Date() }));
    // slateSize alone is not on the allow-list once the week left selection.
    await assertFails(updateDoc(week, { slateSize: 12 }));
    await assertSucceeds(updateDoc(week, { tieBreakOrder: [COMMISH, MEMBER] }));
  });

  it("blocks a member from writing this week's commissioner tie-break order", async () => {
    await seed();
    const memberWeek = doc(
      testEnv.authenticatedContext(MEMBER).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertFails(updateDoc(memberWeek, { tieBreakOrder: [MEMBER] }));
    await assertFails(updateDoc(memberWeek, { pickMode: "straightUp" }));
  });

  it("blocks a commissioner from changing pickMode after the week is locked", async () => {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID),
        { status: "locked" },
        { merge: true }
      );
    });
    const week = doc(
      testEnv.authenticatedContext(COMMISH).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertFails(updateDoc(week, { pickMode: "straightUp" }));
  });

  it("lets the commissioner set a selection deadline and sync slate knobs while selecting", async () => {
    await seed();
    const adminDb = testEnv.authenticatedContext(COMMISH).firestore();
    // Reset week to selection for this case.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          id: WEEK_ID,
          status: "selection",
          slateSize: 12,
          selectionMode: "member",
          selectionsPerMember: 3,
          nominationCount: 0,
        },
        { merge: true }
      );
    });
    const week = doc(adminDb, "groups", GROUP_ID, "weeks", WEEK_ID);
    await assertSucceeds(
      updateDoc(week, {
        selectionDeadline: new Date(),
        selectionDeadlineSetAt: new Date(),
        selectionDeadlineSetBy: COMMISH,
      })
    );
    await assertSucceeds(
      updateDoc(week, {
        slateSize: 9,
        selectionMode: "member",
        selectionsPerMember: 3,
      })
    );
  });

  it("lets the commissioner extend pickDeadline alone and reopen a locked week", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const week = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);

    await assertSucceeds(
      updateDoc(week, {
        pickDeadline: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000),
      })
    );

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "locked",
          lockedAt: new Date(),
          pickDeadline: new Date(Date.now() - 60 * 1000),
        },
        { merge: true }
      );
    });

    await assertSucceeds(
      updateDoc(week, {
        status: "picking",
        pickDeadline: new Date(Date.now() + 3 * 24 * 60 * 60 * 1000),
        lockedAt: deleteField(),
      })
    );
  });

  it("lets the commissioner reopen Selections after lock-early", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const week = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "picking",
          lockedAt: new Date(),
          selectionDeadline: new Date(Date.now() - 60 * 1000),
          selectionDeadlineSetAt: new Date(),
          selectionDeadlineSetBy: COMMISH,
          selectionDeadlinePassedNotified: true,
        },
        { merge: true }
      );
    });

    await assertSucceeds(
      updateDoc(week, {
        status: "selection",
        lockedAt: deleteField(),
      })
    );
    await assertSucceeds(
      updateDoc(week, {
        selectionDeadline: deleteField(),
        selectionDeadlineSetAt: deleteField(),
        selectionDeadlineSetBy: deleteField(),
        selectionDeadlinePassedNotified: deleteField(),
      })
    );

    // Status is already `selection`; a no-op member write would pass `hasOnly`
    // on an empty diff. Put the week back in picking so this is a real reopen.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID), {
        status: "picking",
        lockedAt: new Date(),
      });
    });
    await assertFails(
      updateDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID), {
        status: "selection",
        lockedAt: deleteField(),
      })
    );
  });

  it("keeps submissions readable by members and picks unforgeable by others", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "submissions", MEMBER), {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        isLocked: false,
      })
    );
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER), {
        id: OTHER_MEMBER,
        userId: OTHER_MEMBER,
        displayName: OTHER_MEMBER,
        picks: {},
        isLocked: false,
      })
    );
  });
});

describe("audit hardening (inviteCodes, member fields, pick delete, group create)", () => {
  it("allows invite code get but denies listing all codes", async () => {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      // Reuse one client: a second ctx.firestore() after a write throws
      // "Firestore has already been started".
      const db = ctx.firestore();
      await setDoc(doc(db, "inviteCodes", "ABC123"), { groupId: GROUP_ID });
      await setDoc(doc(db, "inviteCodes", "XYZ999"), { groupId: "other" });
    });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(getDoc(doc(memberDb, "inviteCodes", "ABC123")));
    await assertFails(getDocs(collection(memberDb, "inviteCodes")));
  });

  it("blocks a member from rewriting their own seasonWins", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(
      updateDoc(doc(memberDb, "groups", GROUP_ID, "members", MEMBER), { seasonWins: 99 })
    );
    await assertSucceeds(
      updateDoc(doc(memberDb, "groups", GROUP_ID, "members", MEMBER), {
        displayName: "Updated",
      })
    );
    await assertSucceeds(
      updateDoc(doc(memberDb, "groups", GROUP_ID, "members", MEMBER), {
        notifyGameFinals: false,
        notifyCommissionerDeadlines: true,
        chatMuted: true,
        notifyChatMessages: false,
      })
    );
  });

  it("blocks self-delete of picks after the deadline", async () => {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID), {
        pickDeadline: new Date(Date.now() - 60 * 1000),
        status: "picking",
      });
    });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(
      deleteDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
  });

  it("lets the commissioner change only spread fields on a slate game", async () => {
    await seed();
    const gamePath = ["groups", GROUP_ID, "weeks", WEEK_ID, "games", "401671749"];
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), ...gamePath), {
        id: "401671749",
        espnEventId: "401671749",
        homeTeamId: "333",
        homeTeamName: "Alabama",
        awayTeamId: "61",
        awayTeamName: "Georgia",
        spread: 3.5,
        spreadTeamId: "333",
        kickoff: new Date(Date.now() + 60 * 60 * 1000),
        status: "scheduled",
      });
    });

    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const game = doc(commishDb, ...gamePath);

    await assertSucceeds(updateDoc(game, { spread: 7, spreadTeamId: "61" }));
    await assertFails(updateDoc(game, { spread: 7, homeTeamName: "Bama" }));
    await assertFails(
      updateDoc(doc(memberDb, ...gamePath), { spread: 10, spreadTeamId: "333" })
    );
  });

  it("rejects group create that spoofs commissioner or extra members", async () => {
    const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
    await assertFails(
      setDoc(doc(outsiderDb, "groups", "spoof1"), {
        id: "spoof1",
        name: "Hijack",
        inviteCode: "HIJACK",
        commissionerId: COMMISH,
        memberIds: [OUTSIDER],
        isPublic: false,
      })
    );
    await assertFails(
      setDoc(doc(outsiderDb, "groups", "spoof2"), {
        id: "spoof2",
        name: "Force add",
        inviteCode: "FORCE1",
        commissionerId: OUTSIDER,
        memberIds: [OUTSIDER, MEMBER],
        isPublic: false,
      })
    );
    await assertSucceeds(
      setDoc(doc(outsiderDb, "groups", "legit1"), {
        id: "legit1",
        name: "Legit",
        inviteCode: "LEGIT1",
        commissionerId: OUTSIDER,
        memberIds: [OUTSIDER],
        isPublic: false,
      })
    );
  });
});

describe("commissioner nomination management", () => {
  function futureKickoff() {
    return new Date(Date.now() + 3 * 60 * 60 * 1000);
  }

  function pastKickoff() {
    return new Date(Date.now() - 60 * 1000);
  }

  function nomination(submittedBy, id = "nom1", kickoff = futureKickoff()) {
    return {
      id,
      submittedBy,
      submitterName: submittedBy,
      espnEventId: "401000001",
      spread: 3.5,
      spreadTeamId: "333",
      homeTeamId: "333",
      homeTeamName: "Alabama",
      awayTeamId: "61",
      awayTeamName: "Georgia",
      kickoff,
      createdAt: new Date(),
    };
  }

  async function putWeekInSelection({ deadlineOffsetMs = 60 * 60 * 1000 } = {}) {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID), {
        status: "selection",
        selectionDeadline: new Date(Date.now() + deadlineOffsetMs),
      });
    });
  }

  it("lets the commissioner create a nomination for another member", async () => {
    await putWeekInSelection();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      setDoc(
        doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "for-member"),
        nomination(MEMBER, "for-member")
      )
    );
  });

  it("blocks a member from creating a nomination as someone else", async () => {
    await putWeekInSelection();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(
      setDoc(
        doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "spoof"),
        nomination(OTHER_MEMBER, "spoof")
      )
    );
  });

  it("lets the commissioner add a nomination after the member deadline", async () => {
    await putWeekInSelection({ deadlineOffsetMs: -60 * 1000 });
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(
      setDoc(
        doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "late-own"),
        nomination(MEMBER, "late-own")
      )
    );
    await assertSucceeds(
      setDoc(
        doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "late-for-member"),
        nomination(MEMBER, "late-for-member")
      )
    );
  });

  it("lets the commissioner replace or delete another member's nomination", async () => {
    await putWeekInSelection();
    const path = ["groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "n1"];
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), ...path), nomination(MEMBER, "n1"));
    });
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      updateDoc(doc(commishDb, ...path), {
        espnEventId: "401000002",
        spread: 7,
        kickoff: futureKickoff(),
      })
    );
    await assertSucceeds(deleteDoc(doc(commishDb, ...path)));
  });

  it("lets a member create a selection that has not kicked off", async () => {
    await putWeekInSelection();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      setDoc(
        doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "open-game"),
        nomination(MEMBER, "open-game", futureKickoff())
      )
    );
  });

  it("lets a super admin repair a selection whose kickoff is already past", async () => {
    await putWeekInSelection();
    const adminDb = adminCtx().firestore();
    await assertSucceeds(
      setDoc(
        doc(adminDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "repair"),
        nomination(MEMBER, "repair", pastKickoff())
      )
    );
  });

  it("rejects creating a selection whose kickoff is already past", async () => {
    await putWeekInSelection();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertFails(
      setDoc(
        doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "played"),
        nomination(MEMBER, "played", pastKickoff())
      )
    );
    await assertFails(
      setDoc(
        doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "played-by-commish"),
        nomination(MEMBER, "played-by-commish", pastKickoff())
      )
    );
  });

  it("rejects a selection create with no kickoff", async () => {
    await putWeekInSelection();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const data = nomination(MEMBER, "missing-kickoff");
    delete data.kickoff;
    await assertFails(
      setDoc(
        doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "missing-kickoff"),
        data
      )
    );
  });

  it("leaves an already-saved past-kickoff selection in place", async () => {
    await putWeekInSelection();
    const path = ["groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "already-played"];
    const saved = nomination(MEMBER, "already-played", pastKickoff());
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), ...path), saved);
    });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const snap = await assertSucceeds(getDoc(doc(memberDb, ...path)));
    expect(snap.exists()).toBe(true);
    expect(snap.data().espnEventId).toBe(saved.espnEventId);
    await assertFails(updateDoc(doc(memberDb, ...path), { spread: 10 }));
    await assertFails(
      updateDoc(doc(testEnv.authenticatedContext(COMMISH).firestore(), ...path), { spread: 10 })
    );
    await assertFails(
      updateDoc(doc(memberDb, ...path), {
        espnEventId: "401000099",
        kickoff: pastKickoff(),
      })
    );
    const after = await assertSucceeds(getDoc(doc(memberDb, ...path)));
    expect(after.data().espnEventId).toBe(saved.espnEventId);
    expect(after.data().spread).toBe(saved.spread);
  });
});

describe("user profile reads", () => {
  it("lets a user read their own doc and blocks other signed-in users", async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "users", MEMBER), {
        displayName: MEMBER,
        fcmToken: "secret-token",
      });
    });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
    await assertSucceeds(getDoc(doc(memberDb, "users", MEMBER)));
    await assertFails(getDoc(doc(outsiderDb, "users", MEMBER)));
    await assertSucceeds(getDoc(doc(adminCtx().firestore(), "users", MEMBER)));
  });
});

describe("rolling pick lock", () => {
  const past = () => new Date(Date.now() - 60 * 1000);
  const future = () => new Date(Date.now() + 60 * 60 * 1000);

  async function seedRolling() {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          id: WEEK_ID,
          status: "picking",
          pickLockMode: "rolling",
          pickDeadline: past(),
          weekLockAt: future(),
          gameIds: ["game1", "game2"],
          gameKickoffs: {
            game1: past(),
            game2: future(),
          },
        },
        { merge: true }
      );
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER), {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        picks: { game1: "home", game2: "away" },
        isLocked: false,
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "game1"), {
        id: "game1",
        espnEventId: "game1",
        homeTeamId: "home",
        awayTeamId: "away",
        spread: 3,
        spreadTeamId: "home",
        kickoff: past(),
        status: "inProgress",
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "game2"), {
        id: "game2",
        espnEventId: "game2",
        homeTeamId: "home",
        awayTeamId: "away",
        spread: 7,
        spreadTeamId: "home",
        kickoff: future(),
        status: "scheduled",
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "revealedPicks", "game1"), {
        picks: { [MEMBER]: "home", [OTHER_MEMBER]: "away" },
        confidenceUserIds: [],
      });
    });
  }

  it("keeps other members' pick docs private until the last kickoff", async () => {
    await seedRolling();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      getDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
    await assertFails(
      getDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER))
    );
  });

  it("lets members read revealedPicks for locked games", async () => {
    await seedRolling();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      getDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "revealedPicks", "game1"))
    );
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "revealedPicks", "game2"), {
        picks: {},
      })
    );
  });

  it("blocks changing a kicked-off game and allows a later game", async () => {
    await seedRolling();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const pick = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    await assertFails(
      setDoc(pick, {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        picks: { game1: "away", game2: "away" },
        isLocked: false,
      })
    );
    await assertSucceeds(
      setDoc(pick, {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        picks: { game1: "home", game2: "home" },
        isLocked: false,
      })
    );
    const saved = await getDoc(pick);
    if (saved.data()?.picks?.game1 !== "home" || saved.data()?.picks?.game2 !== "home") {
      throw new Error("rolling update did not keep the locked pick and write the open game");
    }
  });

  it("lets a member create a pick doc with only remaining open games", async () => {
    await seedRolling();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await deleteDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER));
    });
    const member2Db = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    const pick = doc(member2Db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER);
    await assertFails(
      setDoc(pick, {
        id: OTHER_MEMBER,
        userId: OTHER_MEMBER,
        displayName: OTHER_MEMBER,
        picks: { game1: "home", game2: "away" },
        isLocked: false,
      })
    );
    await assertSucceeds(
      setDoc(pick, {
        id: OTHER_MEMBER,
        userId: OTHER_MEMBER,
        displayName: OTHER_MEMBER,
        picks: { game2: "away" },
        isLocked: false,
      })
    );
  });

  it("lets the commissioner freeze remaining games", async () => {
    await seedRolling();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      updateDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID), {
        remainingLockAt: new Date(),
      })
    );
  });
});

describe("PR C: pick delete respects per-game locks", () => {
  const past = () => new Date(Date.now() - 60 * 60 * 1000);
  const future = () => new Date(Date.now() + 60 * 60 * 1000);

  async function seedRollingPickDelete({
    bothFuture = false,
    fullRosterPicks = false,
    memberSubmission = false,
  } = {}) {
    await seed();
    const game1Kick = bothFuture ? future() : past();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "picking",
          pickLockMode: "rolling",
          pickDeadline: past(),
          weekLockAt: future(),
          gameIds: ["game1", "game2"],
          gameKickoffs: { game1: game1Kick, game2: future() },
        },
        { merge: true }
      );
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "gameLock", "current"), {
        kickoffs: { game1: game1Kick, game2: future() },
        phases: { game1: bothFuture ? "pre" : "in", game2: "pre" },
        liveIds: bothFuture ? [] : ["game1"],
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER), {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        picks: { game1: "home", game2: "away" },
        isLocked: false,
      });
      if (fullRosterPicks) {
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER), {
          id: OTHER_MEMBER,
          userId: OTHER_MEMBER,
          displayName: OTHER_MEMBER,
          picks: { game1: "away", game2: "home" },
          isLocked: false,
        });
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", COMMISH), {
          id: COMMISH,
          userId: COMMISH,
          displayName: COMMISH,
          picks: { game1: "home", game2: "home" },
          isLocked: false,
        });
      }
      if (memberSubmission) {
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "submissions", MEMBER), {
          id: MEMBER,
          userId: MEMBER,
          displayName: MEMBER,
          isLocked: false,
        });
      }
    });
  }

  it("denies member pick delete after kickoff but still lets the commissioner delete any pick sheet (rolling)", async () => {
    await seedRollingPickDelete({ fullRosterPicks: true });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertFails(
      deleteDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
    await assertSucceeds(
      deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
    await assertSucceeds(
      deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER))
    );
    await assertSucceeds(
      deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", COMMISH))
    );
  });

  it("lets a member delete a pick doc before any slate game kicks off (rolling)", async () => {
    await seedRollingPickDelete({ bothFuture: true });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      deleteDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
  });

  it("denies pick delete after the week deadline when allowLatePicks is on but a game has kicked off", async () => {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(
        doc(db, "groups", GROUP_ID),
        { rules: { allowLatePicks: true, pickDeadline: "firstKickoff" } },
        { merge: true }
      );
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "picking",
          pickLockMode: "firstKickoff",
          pickDeadline: past(),
          weekLockAt: future(),
          gameIds: ["game1", "game2"],
          gameKickoffs: { game1: past(), game2: future() },
        },
        { merge: true }
      );
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "gameLock", "current"), {
        kickoffs: { game1: past(), game2: future() },
        liveIds: ["game1"],
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER), {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        picks: { game1: "home", game2: "away" },
        isLocked: false,
      });
    });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(
      deleteDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
  });

  it("denies member pick delete after the week fully locks but still lets the commissioner clear picks (teardown)", async () => {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "picking",
          pickLockMode: "firstKickoff",
          pickDeadline: past(),
          weekLockAt: past(),
          gameIds: ["game1", "game2"],
          gameKickoffs: { game1: future(), game2: future() },
        },
        { merge: true }
      );
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "gameLock", "current"), {
        kickoffs: { game1: future(), game2: future() },
        liveIds: [],
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER), {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        picks: { game1: "home", game2: "away" },
        isLocked: false,
      });
    });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertFails(
      deleteDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
    await assertSucceeds(
      deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
  });

  it("blocks deleteWeekData order when games run before picks and a game has kicked off", async () => {
    await seedRollingPickDelete({ fullRosterPicks: true, memberSubmission: true });
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "game1"), {
        id: "game1",
        kickoff: past(),
        status: "in_progress",
        spread: 3.5,
        spreadTeamId: "333",
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "game2"), {
        id: "game2",
        kickoff: future(),
        status: "scheduled",
        spread: 6,
        spreadTeamId: "61",
      });
    });
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const weekSub = (sub, id) => doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, sub, id);
    // Mirrors GroupService.deleteWeekData: nominations, games, picks, submissions.
    await assertFails(deleteDoc(weekSub("games", "game1")));
    await assertSucceeds(deleteDoc(weekSub("games", "game2")));
    await assertSucceeds(deleteDoc(weekSub("picks", MEMBER)));
    await assertSucceeds(deleteDoc(weekSub("submissions", MEMBER)));
  });

  it("lets the commissioner tear down a mid-slate picking week after games have kicked off (deleteGroup)", async () => {
    await seedRollingPickDelete({ fullRosterPicks: true, memberSubmission: true });
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
    await assertSucceeds(
      deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER))
    );
    await assertSucceeds(
      deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "submissions", MEMBER))
    );
    await assertSucceeds(deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID)));
  });

  it("lets the commissioner clear picks on a scored week (deleteGroup teardown)", async () => {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "scored",
          pickLockMode: "rolling",
          gameIds: ["game1", "game2"],
          gameKickoffs: { game1: past(), game2: past() },
        },
        { merge: true }
      );
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "gameLock", "current"), {
        kickoffs: { game1: past(), game2: past() },
        liveIds: ["game1", "game2"],
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER), {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        picks: { game1: "home", game2: "away" },
        isLocked: true,
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "submissions", MEMBER), {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        isLocked: true,
      });
    });
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER))
    );
    await assertSucceeds(
      deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "submissions", MEMBER))
    );
    await assertSucceeds(deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID)));
    await assertSucceeds(deleteDoc(doc(commishDb, "groups", GROUP_ID)));
  });
});

describe("P1: operator week snapshot and scored status", () => {
  const future = () => new Date(Date.now() + 60 * 60 * 1000);

  async function seedScoredWeek() {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "scored",
          scoredAt: new Date(),
          pickLockMode: "firstKickoff",
          weekLockAt: new Date(Date.now() - 60 * 60 * 1000),
          gameIds: ["game1"],
          gameKickoffs: { game1: new Date(Date.now() - 60 * 60 * 1000) },
        },
        { merge: true }
      );
    });
  }

  it("denies a snapshot rewrite on a scored week", async () => {
    await seedScoredWeek();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const week = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);
    await assertFails(
      updateDoc(week, {
        pickLockMode: "rolling",
        weekLockAt: future(),
        gameIds: ["game1", "game2"],
        gameKickoffs: { game1: future(), game2: future() },
      })
    );
  });

  it("denies operators setting status to scored", async () => {
    await seed();
    const commishWeek = doc(
      testEnv.authenticatedContext(COMMISH).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertFails(updateDoc(commishWeek, { status: "scored" }));

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID), {
        coordinators: { oc: MEMBER },
      });
    });
    const ocWeek = doc(
      testEnv.authenticatedContext(MEMBER).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertFails(updateDoc(ocWeek, { status: "scored" }));

    const adminWeek = doc(adminCtx().firestore(), "groups", GROUP_ID, "weeks", WEEK_ID);
    await assertSucceeds(updateDoc(adminWeek, { status: "scored", scoredAt: new Date() }));
  });

  it("lets the commissioner delete a scored week for teardown flows", async () => {
    await seedScoredWeek();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const week = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);
    await assertSucceeds(deleteDoc(week));
  });

  it("denies scored to picking for a coordinator or commissioner", async () => {
    await seedScoredWeek();
    const commishWeek = doc(
      testEnv.authenticatedContext(COMMISH).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertFails(updateDoc(commishWeek, { status: "picking" }));

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID), {
        coordinators: { oc: MEMBER },
      });
    });
    const ocWeek = doc(
      testEnv.authenticatedContext(MEMBER).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertFails(updateDoc(ocWeek, { status: "picking" }));
  });

  it("still allows switch to rolling lock mid-week from locked", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const weekRef = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);
    const lockAt = future();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "locked",
          lockedAt: new Date(),
          pickLockMode: "firstKickoff",
          weekLockAt: lockAt,
          gameIds: ["game1"],
          gameKickoffs: { game1: lockAt },
        },
        { merge: true }
      );
    });
    await assertSucceeds(
      updateDoc(weekRef, {
        pickLockMode: "rolling",
        weekLockAt: lockAt,
        status: "picking",
        lockedAt: deleteField(),
      })
    );
  });

  it("opens picking with a snapshot from selection and blocks a later rewrite", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const weekRef = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);
    const kickoff = future();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "selection",
          slateSize: 12,
          selectionMode: "member",
          selectionsPerMember: 3,
          nominationCount: 5,
        },
        { merge: true }
      );
    });
    await assertSucceeds(
      updateDoc(weekRef, {
        status: "picking",
        nominationCount: 5,
        pickDeadline: kickoff,
        pickLockMode: "firstKickoff",
        weekLockAt: kickoff,
        gameIds: ["game1"],
        gameKickoffs: { game1: kickoff },
      })
    );
    await assertFails(
      updateDoc(weekRef, {
        weekLockAt: kickoff,
        gameIds: ["game1", "game2"],
        gameKickoffs: { game1: kickoff, game2: kickoff },
      })
    );
  });

  it("denies a snapshot rewrite on an already-open picking week", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const weekRef = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);
    const kickoff = future();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: "picking",
          pickLockMode: "firstKickoff",
          weekLockAt: kickoff,
          gameIds: ["game1"],
          gameKickoffs: { game1: kickoff },
        },
        { merge: true }
      );
    });
    await assertFails(
      updateDoc(weekRef, {
        weekLockAt: kickoff,
        gameIds: ["game1", "game2"],
        gameKickoffs: { game1: kickoff, game2: kickoff },
      })
    );
  });
});

describe("P0: invite join, season record, lock snapshot", () => {
  function safeMember(uid, role = "member") {
    return {
      id: uid,
      displayName: uid.slice(0, 20),
      avatarColorHex: "#DC2626",
      role,
      joinedAt: serverTimestamp(),
      seasonWins: 0,
      seasonLosses: 0,
    };
  }

  async function writeJoinTicket(db, uid, code = "ABC123") {
    await setDoc(doc(db, "groups", GROUP_ID, "joinTickets", uid), {
      code,
      createdAt: serverTimestamp(),
    });
  }

  it("hides the group doc from outsiders and still lets members read it", async () => {
    await seed();
    const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(getDoc(doc(outsiderDb, "groups", GROUP_ID)));
    await assertSucceeds(getDoc(doc(memberDb, "groups", GROUP_ID)));
    await assertSucceeds(getDoc(doc(adminCtx().firestore(), "groups", GROUP_ID)));
  });

  it("rejects a naked memberIds write and accepts a fresh invite ticket", async () => {
    await seed();
    const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
    const group = doc(outsiderDb, "groups", GROUP_ID);

    await assertFails(updateDoc(group, { memberIds: arrayUnion(OUTSIDER) }));
    await assertFails(
      setDoc(doc(outsiderDb, "groups", GROUP_ID, "joinTickets", OUTSIDER), {
        code: "NOPE00",
        createdAt: serverTimestamp(),
      })
    );
    await assertFails(
      setDoc(doc(outsiderDb, "groups", GROUP_ID, "joinTickets", OUTSIDER), {
        code: "ABC123",
        createdAt: new Date(),
      })
    );

    await assertSucceeds(writeJoinTicket(outsiderDb, OUTSIDER));
    // Retry overwrites the ticket; rules allow that only while still outside.
    await assertSucceeds(writeJoinTicket(outsiderDb, OUTSIDER));
    await assertSucceeds(updateDoc(group, { memberIds: arrayUnion(OUTSIDER) }));
    await assertSucceeds(
      setDoc(doc(outsiderDb, "groups", GROUP_ID, "members", OUTSIDER), safeMember(OUTSIDER))
    );
    await assertSucceeds(getDoc(group));
  });

  it("lets a removed member rejoin only with a fresh code proof", async () => {
    await seed();
    const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
    const group = doc(outsiderDb, "groups", GROUP_ID);

    await writeJoinTicket(outsiderDb, OUTSIDER);
    await updateDoc(group, { memberIds: arrayUnion(OUTSIDER) });

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await updateDoc(doc(db, "groups", GROUP_ID), {
        memberIds: arrayRemove(OUTSIDER),
      });
      await setDoc(doc(db, "groups", GROUP_ID, "joinTickets", OUTSIDER), {
        code: "ABC123",
        createdAt: new Date(Date.now() - 15 * 60 * 1000),
      });
    });

    await assertFails(updateDoc(group, { memberIds: arrayUnion(OUTSIDER) }));
    await assertSucceeds(writeJoinTicket(outsiderDb, OUTSIDER));
    await assertSucceeds(updateDoc(group, { memberIds: arrayUnion(OUTSIDER) }));
  });

  it("lets a member leave without a join ticket, then blocks self-delete until they have left", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const memberDoc = doc(memberDb, "groups", GROUP_ID, "members", MEMBER);

    await assertFails(deleteDoc(memberDoc));
    await assertSucceeds(
      updateDoc(doc(memberDb, "groups", GROUP_ID), { memberIds: arrayRemove(MEMBER) })
    );
    await assertSucceeds(deleteDoc(memberDoc));
  });

  it("blocks forging seasonWins on create, including after delete", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
    const memberDoc = doc(memberDb, "groups", GROUP_ID, "members", MEMBER);

    await assertFails(deleteDoc(memberDoc));
    await assertFails(
      setDoc(doc(outsiderDb, "groups", GROUP_ID, "members", OUTSIDER), {
        ...safeMember(OUTSIDER),
        seasonWins: 999,
      })
    );

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await deleteDoc(doc(db, "groups", GROUP_ID, "members", MEMBER));
    });

    await assertFails(
      setDoc(memberDoc, { ...safeMember(MEMBER), seasonWins: 999, seasonLosses: 0 })
    );
    await assertFails(setDoc(memberDoc, { ...safeMember(MEMBER), role: "commissioner" }));
    await assertFails(
      setDoc(memberDoc, { ...safeMember(MEMBER), joinedAt: new Date(0) })
    );
    // A device clock (installed builds) is accepted inside the skew window.
    await assertSucceeds(
      setDoc(memberDoc, { ...safeMember(MEMBER), joinedAt: new Date() })
    );
  });

  it("lets the commissioner create their own 0-0 member doc and nobody else spoof the role", async () => {
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      setDoc(doc(commishDb, "groups", "fresh"), {
        id: "fresh",
        name: "Fresh",
        inviteCode: "FRESH1",
        commissionerId: COMMISH,
        memberIds: [COMMISH],
      })
    );
    await assertSucceeds(
      setDoc(doc(commishDb, "groups", "fresh", "members", COMMISH), safeMember(COMMISH, "commissioner"))
    );
    await assertFails(
      setDoc(
        doc(commishDb, "groups", "fresh", "members", "extra"),
        safeMember("extra")
      )
    );
  });

  it("blocks members from rewriting the lock snapshot or opening picking", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const week = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID);
    const far = new Date("2099-01-01T00:00:00Z");

    await assertFails(
      updateDoc(week, {
        pickLockMode: "rolling",
        weekLockAt: far,
        gameIds: ["game1"],
        gameKickoffs: { game1: far },
        remainingLockAt: far,
      })
    );
    await assertFails(updateDoc(week, { nominationCount: 6, weekLockAt: far }));
    await assertSucceeds(updateDoc(week, { nominationCount: increment(1) }));

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID), {
        status: "selection",
      });
    });
    await assertFails(
      updateDoc(week, {
        status: "picking",
        pickDeadline: far,
        nominationCount: 5,
      })
    );

    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", "2026-W10"), {
        id: "2026-W10",
        seasonYear: 2026,
        weekNumber: 10,
        status: "picking",
        nominationCount: 0,
        pickDeadline: far,
        pickLockMode: "rolling",
        weekLockAt: far,
      })
    );
    await assertSucceeds(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", "2026-W9"), {
        id: "2026-W9",
        seasonYear: 2026,
        weekNumber: 9,
        status: "selection",
        slateSize: 12,
        selectionMode: "member",
        selectionsPerMember: 3,
        nominationCount: 0,
      })
    );
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", "2026-W8"), {
        id: "2026-W8",
        seasonYear: 2026,
        weekNumber: 8,
        status: "selection",
        slateSize: 12,
        selectionMode: "member",
        selectionsPerMember: 3,
        nominationCount: 0,
        selectionDeadline: far,
        selectionDeadlineSetAt: new Date(),
        selectionDeadlineSetBy: MEMBER,
      })
    );
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", "2026-W8"), {
        id: "2026-W8",
        seasonYear: 2026,
        weekNumber: 8,
        status: "selection",
        slateSize: 12,
        selectionMode: "member",
        selectionsPerMember: 3,
        nominationCount: 0,
        selectionDeadline: far,
        selectionDeadlineSetAt: new Date(),
        selectionDeadlineSetBy: "default",
      })
    );
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID),
        {
          rules: {
            selectionMode: "member",
            selectionsPerMember: 3,
            slateSize: 12,
            pickDeadline: "firstKickoff",
            tieBreaker: "commissionerOverride",
            customDeadlineHour: 18,
            customDeadlineMinute: 0,
            defaultSelectionLock: {
              enabled: true,
              weekday: 3,
              hour: 23,
              minute: 59,
              timeZone: "America/New_York",
            },
          },
        },
        { merge: true }
      );
    });
    await assertSucceeds(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", "2026-W8"), {
        id: "2026-W8",
        seasonYear: 2026,
        weekNumber: 8,
        status: "selection",
        slateSize: 12,
        selectionMode: "member",
        selectionsPerMember: 3,
        nominationCount: 0,
        selectionDeadline: far,
        selectionDeadlineSetAt: new Date(),
        selectionDeadlineSetBy: "default",
      })
    );
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", "2026-W7"), {
        id: "2026-W7",
        seasonYear: 2026,
        weekNumber: 7,
        status: "selection",
        slateSize: 12,
        selectionMode: "member",
        selectionsPerMember: 3,
        nominationCount: 0,
        selectionDeadline: new Date(Date.now() - 60_000),
        selectionDeadlineSetAt: new Date(),
        selectionDeadlineSetBy: "default",
      })
    );
    await assertSucceeds(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", "2026-W0"), {
        id: "2026-W0",
        seasonYear: 2026,
        weekNumber: 0,
        status: "picking",
        slateSize: 8,
        selectionMode: "commissioner",
        selectionsPerMember: 3,
        nominationCount: 0,
        slateSource: "fixedBoard",
        lockedAt: new Date(),
      })
    );
  });

  it("keeps an in-window pick write working and a past-deadline write denied", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const pick = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    const week = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID);

    await assertSucceeds(
      updateDoc(pick, { picks: { game1: "away" }, isLocked: false })
    );

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID), {
        pickDeadline: new Date(Date.now() - 60 * 1000),
        status: "picking",
      });
    });
    await assertFails(updateDoc(pick, { picks: { game1: "home" }, isLocked: false }));
    await assertFails(
      updateDoc(week, {
        pickLockMode: "rolling",
        weekLockAt: new Date("2099-01-01T00:00:00Z"),
        gameKickoffs: { game1: new Date("2099-01-01T00:00:00Z") },
        gameIds: ["game1"],
      })
    );
    await assertFails(updateDoc(pick, { picks: { game1: "home" }, isLocked: false }));
  });
});

describe("lead alert dedupe", () => {
  it("denies every client read and write of leadAlerts", async () => {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "leadAlerts", MEMBER),
        { lastWins: 1, lastSentAt: new Date(), count: 1 }
      );
    });
    const contexts = [
      testEnv.authenticatedContext(MEMBER),
      testEnv.authenticatedContext(COMMISH),
      adminCtx(),
      testEnv.unauthenticatedContext(),
    ];
    for (const ctx of contexts) {
      const ref = doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "leadAlerts", MEMBER);
      await assertFails(getDoc(ref));
      await assertFails(setDoc(ref, { lastWins: 9, count: 2 }));
      await assertFails(updateDoc(ref, { count: 3 }));
    }
  });
});

describe("league spread lock", () => {
  const past = () => new Date(Date.now() - 60 * 1000);
  const future = () => new Date(Date.now() + 60 * 60 * 1000);
  const startedId = "started";
  const upcomingId = "upcoming";

  function game(id, kickoff, status, spread = 3.5) {
    return {
      id,
      espnEventId: id,
      homeTeamId: "333",
      homeTeamName: "Alabama",
      awayTeamId: "61",
      awayTeamName: "Georgia",
      spread,
      spreadTeamId: "333",
      kickoff,
      status,
    };
  }

  async function seedSlate({ weekStatus = "picking", deadline = future() } = {}) {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: weekStatus,
          pickLockMode: "firstKickoff",
          pickDeadline: deadline,
          weekLockAt: deadline,
          gameIds: [startedId, upcomingId],
          gameKickoffs: {
            [startedId]: past(),
            [upcomingId]: future(),
          },
        },
        { merge: true }
      );
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "games", startedId),
        game(startedId, past(), "inProgress", 7)
      );
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "games", upcomingId),
        game(upcomingId, future(), "scheduled", 3.5)
      );
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER), {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        picks: { [startedId]: "333", [upcomingId]: "61" },
        isLocked: false,
      });
    });
  }

  it("rejects client void flags from members and commissioners", async () => {
    await seedSlate();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const upcoming = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", upcomingId);
    await assertFails(
      updateDoc(upcoming, { voided: true, status: "voided", voidReason: "operator" })
    );
    await assertFails(
      updateDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", upcomingId), {
        voided: true,
      })
    );
  });

  it("lets the commissioner edit a spread before kickoff and rejects everyone else", async () => {
    await seedSlate();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const upcoming = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", upcomingId);
    await assertSucceeds(updateDoc(upcoming, { spread: 6.5, spreadTeamId: "61" }));
    await assertFails(
      updateDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", upcomingId), {
        spread: 10,
        spreadTeamId: "333",
      })
    );
    await assertFails(updateDoc(upcoming, { spread: 6.5, homeTeamName: "Bama" }));
  });

  it("rejects a commissioner spread edit after kickoff or lock", async () => {
    await seedSlate();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const started = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", startedId);
    await assertFails(updateDoc(started, { spread: 14, spreadTeamId: "61" }));
    await assertFails(updateDoc(started, { lockedSpread: 2, lockedSpreadTeamId: "333" }));

    await seedSlate({ weekStatus: "locked", deadline: past() });
    const lockedUpcoming = doc(
      testEnv.authenticatedContext(COMMISH).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID,
      "games",
      upcomingId
    );
    await assertFails(updateDoc(lockedUpcoming, { spread: 1, spreadTeamId: "333" }));
  });

  it("still lets the live line move after the graded spread is frozen", async () => {
    await seedSlate();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const started = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", startedId);
    await assertSucceeds(updateDoc(started, { liveSpread: 9.5, liveSpreadTeamId: "61" }));
    await assertFails(updateDoc(started, { spread: 9.5, spreadTeamId: "61" }));
    const saved = await getDoc(started);
    if (saved.data()?.liveSpread !== 9.5 || saved.data()?.spread !== 7) {
      throw new Error("live line did not move independently of the graded spread");
    }
  });

  it("unlocks only games that have not kicked off", async () => {
    await seedSlate({ weekStatus: "locked", deadline: past() });
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const week = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);
    await assertFails(
      updateDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", upcomingId), {
        spread: 4,
        spreadTeamId: "333",
      })
    );

    await assertSucceeds(
      updateDoc(week, {
        status: "picking",
        pickDeadline: future(),
        lockedAt: deleteField(),
      })
    );

    await assertSucceeds(
      updateDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", upcomingId), {
        spread: 4,
        spreadTeamId: "61",
        lockedSpread: deleteField(),
        lockedSpreadTeamId: deleteField(),
      })
    );
    await assertFails(
      updateDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", startedId), {
        spread: 2,
        spreadTeamId: "333",
      })
    );

    const pick = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    await assertSucceeds(
      updateDoc(pick, {
        picks: { [startedId]: "333", [upcomingId]: "333" },
        isLocked: false,
      })
    );
    await assertFails(
      updateDoc(pick, {
        picks: { [startedId]: "61", [upcomingId]: "333" },
        isLocked: false,
      })
    );
    const saved = await getDoc(pick);
    if (saved.data()?.picks?.[startedId] !== "333" || saved.data()?.picks?.[upcomingId] !== "333") {
      throw new Error("mid-week unlock changed a started game or missed the upcoming game");
    }
  });

  it("trusts the game lock mirror over a rewritten week kickoff snapshot", async () => {
    await seedSlate({ weekStatus: "picking", deadline: future() });
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "gameLock", "current"), {
        kickoffs: { [startedId]: past(), [upcomingId]: future() },
        phases: { [startedId]: "in", [upcomingId]: "pre" },
      });
      await updateDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID), {
        gameKickoffs: { [startedId]: future(), [upcomingId]: future() },
        gamePhases: { [startedId]: "scheduled", [upcomingId]: "scheduled" },
      });
    });

    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(
      setDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "gameLock", "current"), {
        kickoffs: { [startedId]: future() },
        phases: { [startedId]: "pre" },
      })
    );
    await assertFails(
      updateDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", startedId), {
        spread: 1,
        spreadTeamId: "333",
        lockedSpread: 1,
        lockedSpreadTeamId: "333",
      })
    );

    const pick = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    await assertSucceeds(
      updateDoc(pick, {
        picks: { [startedId]: "333", [upcomingId]: "333" },
        isLocked: false,
      })
    );
    await assertFails(
      updateDoc(pick, {
        picks: { [startedId]: "61", [upcomingId]: "333" },
        isLocked: false,
      })
    );
  });

  it("rejects a spread edit when kickoff has passed even if status is still pre", async () => {
    await seedSlate();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "games", startedId), {
        status: "scheduled",
        kickoff: past(),
      });
    });
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertFails(
      updateDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", startedId), {
        spread: 8,
        spreadTeamId: "333",
      })
    );
  });
});

describe("pick write expression budget", () => {
  const SLATE = 20;
  const past = () => new Date(Date.now() - 60 * 1000);
  const future = () => new Date(Date.now() + 3 * 60 * 60 * 1000);
  const gameId = (index) => `g${String(index).padStart(2, "0")}`;

  function slateIds() {
    return Array.from({ length: SLATE }, (_, index) => gameId(index));
  }

  async function seedFullWeek({
    started = 0,
    liveIds = [],
    withMirror = true,
    weekStatus = "picking",
    deadline,
    flattenSnapshot = false,
  } = {}) {
    await seed();
    const ids = slateIds();
    const kickoffs = {};
    const phases = {};
    const picks = {};
    for (let index = 0; index < SLATE; index += 1) {
      const id = ids[index];
      const locked = index < started || liveIds.includes(id);
      kickoffs[id] = index < started ? past() : future();
      phases[id] = locked ? "in" : "pre";
      picks[id] = "home";
    }
    const snapshotKickoffs = flattenSnapshot
      ? Object.fromEntries(ids.map((id) => [id, future()]))
      : kickoffs;
    const snapshotPhases = flattenSnapshot
      ? Object.fromEntries(ids.map((id) => [id, "scheduled"]))
      : phases;
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID),
        {
          status: weekStatus,
          pickLockMode: "firstKickoff",
          pickDeadline: deadline ?? future(),
          weekLockAt: deadline ?? future(),
          gameIds: ids,
          gameKickoffs: snapshotKickoffs,
          gamePhases: snapshotPhases,
        },
        { merge: true }
      );
      if (withMirror) {
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "gameLock", "current"), {
          kickoffs,
          phases,
          liveIds,
        });
      }
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER), {
        id: MEMBER,
        userId: MEMBER,
        displayName: MEMBER,
        picks,
        isLocked: false,
        confidenceGameId: ids[Math.min(started, SLATE - 1)],
      });
      for (const id of [ids[0], ids[SLATE - 1]]) {
        const index = ids.indexOf(id);
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "games", id), {
          id,
          espnEventId: id,
          homeTeamId: "home",
          awayTeamId: "away",
          spread: 3.5,
          spreadTeamId: "home",
          kickoff: index < started ? past() : future(),
          status: index < started ? "inProgress" : "scheduled",
        });
      }
    });
    return { ids, picks };
  }

  function flipped(picks, ids) {
    const next = { ...picks };
    for (const id of ids) next[id] = "away";
    return next;
  }

  it("lets a coordinator save another member's full slate without the expression cap", async () => {
    const { ids, picks } = await seedFullWeek();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID), {
        coordinators: { oc: OTHER_MEMBER },
      });
    });
    const ocDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    const pick = doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    await assertSucceeds(updateDoc(pick, { picks: flipped(picks, ids), isLocked: false }));

    const started = await seedFullWeek({ started: 1, flattenSnapshot: true });
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID), {
        coordinators: { oc: OTHER_MEMBER },
      });
    });
    const lockedPick = doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    await assertFails(
      updateDoc(lockedPick, {
        picks: flipped(started.picks, [started.ids[0]]),
        isLocked: false,
      })
    );
  });

  it("allows a full-slate save and rejects a started game without the expression cap", async () => {
    const { ids, picks } = await seedFullWeek();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const pick = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    await assertSucceeds(updateDoc(pick, { picks: flipped(picks, ids), isLocked: false }));

    const started = await seedFullWeek({ started: 1, flattenSnapshot: true });
    const lockedPick = doc(
      testEnv.authenticatedContext(MEMBER).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID,
      "picks",
      MEMBER
    );
    const openIds = started.ids.slice(1);
    await assertSucceeds(
      updateDoc(lockedPick, { picks: flipped(started.picks, openIds), isLocked: false })
    );
    await assertFails(
      updateDoc(lockedPick, {
        picks: flipped(started.picks, [started.ids[0]]),
        isLocked: false,
      })
    );
    await assertFails(
      updateDoc(lockedPick, {
        picks: flipped(started.picks, [started.ids[SLATE - 1], started.ids[0]]),
        isLocked: false,
      })
    );
  });

  it("allows a 20-game create from the week snapshot when the mirror is not written yet", async () => {
    const { ids } = await seedFullWeek({ withMirror: false });
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await deleteDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER));
    });
    const memberDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    const picks = Object.fromEntries(ids.map((id) => [id, "away"]));
    await assertSucceeds(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER), {
        id: OTHER_MEMBER,
        userId: OTHER_MEMBER,
        displayName: OTHER_MEMBER,
        picks,
        isLocked: false,
      })
    );
  });

  it("locks a game the mirror marks live even when its kickoff is still ahead", async () => {
    const { ids, picks } = await seedFullWeek({ liveIds: [gameId(0)] });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const pick = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    await assertSucceeds(
      updateDoc(pick, { picks: flipped(picks, ids.slice(1)), isLocked: false })
    );
    await assertFails(updateDoc(pick, { picks: flipped(picks, [ids[0]]), isLocked: false }));
  });

  it("allows a tiebreaker move between open games and blocks one onto a started game", async () => {
    const { ids, picks } = await seedFullWeek({ started: 1 });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const pick = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    await assertSucceeds(updateDoc(pick, { confidenceGameId: ids[2], isLocked: false }));
    await assertFails(updateDoc(pick, { confidenceGameId: ids[0], isLocked: false }));

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER), {
        confidenceGameId: ids[0],
      });
    });
    await assertFails(updateDoc(pick, { confidenceGameId: ids[3], isLocked: false }));
    await assertSucceeds(
      updateDoc(pick, {
        confidenceGameId: ids[0],
        picks: { ...picks, [ids[4]]: "away" },
        isLocked: false,
      })
    );
  });

  it("reopens only unstarted games after a mid-week unlock and still allows a pre-kickoff spread edit", async () => {
    const { ids, picks } = await seedFullWeek({
      started: 4,
      weekStatus: "locked",
      deadline: past(),
      flattenSnapshot: true,
    });
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const week = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID);
    const upcoming = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", ids[SLATE - 1]);
    const startedGame = doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", ids[0]);

    await assertFails(updateDoc(upcoming, { spread: 6, spreadTeamId: "away" }));
    await assertSucceeds(
      updateDoc(week, {
        status: "picking",
        pickDeadline: future(),
        lockedAt: deleteField(),
      })
    );
    await assertSucceeds(updateDoc(upcoming, { spread: 6.5, spreadTeamId: "away" }));
    await assertFails(updateDoc(startedGame, { spread: 1, spreadTeamId: "home" }));
    await assertFails(
      updateDoc(upcoming, {
        spread: 6.5,
        spreadTeamId: "away",
        lockedSpread: 6.5,
        lockedSpreadTeamId: "away",
      })
    );

    const pick = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", MEMBER);
    await assertSucceeds(
      updateDoc(pick, { picks: flipped(picks, ids.slice(4)), isLocked: false })
    );
    await assertFails(
      updateDoc(pick, { picks: flipped(picks, [ids[1]]), isLocked: false })
    );
  });
});

describe("member writes to other people and league records", () => {
  it("blocks a member from writing standings, seasons, career, or another member", async () => {
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "standings", "current"), {
        groupId: GROUP_ID,
        entries: [{ id: MEMBER, weeklyWins: 99 }],
      })
    );
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "seasons", "2026"), {
        championUserId: MEMBER,
        seasonYear: 2026,
      })
    );
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "career", MEMBER), { titles: 9 })
    );
    await assertFails(
      updateDoc(doc(memberDb, "groups", GROUP_ID, "members", OTHER_MEMBER), {
        displayName: "Not Them",
      })
    );
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      setDoc(doc(commishDb, "groups", GROUP_ID, "standings", "current"), {
        groupId: GROUP_ID,
        entries: [],
      })
    );
  });

  // KNOWN ISSUE (October audit): the rules let the author clear isDeleted after a
  // commissioner hide. This states the intended behaviour; it.fails keeps CI green
  // until the rule is fixed, then flips red so the marker gets removed.
  it.fails("blocks the author from un-hiding a message the commissioner hid", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      updateDoc(doc(commishDb, "groups", GROUP_ID, "messages", "msg1"), { isDeleted: true })
    );
    const authorDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(
      updateDoc(doc(authorDb, "groups", GROUP_ID, "messages", "msg1"), { isDeleted: false })
    );
  });
});

describe("selection veto votes", () => {
  function futureKickoff() {
    return new Date(Date.now() + 3 * 60 * 60 * 1000);
  }

  function pastKickoff() {
    return new Date(Date.now() - 60 * 1000);
  }

  function nomination(submittedBy, espnEventId = "401") {
    return {
      id: espnEventId,
      submittedBy,
      submitterName: submittedBy,
      espnEventId,
      spread: 3.5,
      spreadTeamId: "333",
      homeTeamId: "333",
      homeTeamName: "Georgia",
      homeTeamAbbreviation: "UGA",
      awayTeamId: "61",
      awayTeamName: "Alabama",
      awayTeamAbbreviation: "ALA",
      kickoff: futureKickoff(),
      createdAt: new Date(),
    };
  }

  function vote(voterId) {
    return { userId: voterId, createdAt: serverTimestamp() };
  }

  async function openVetoWindow({
    vetoEnabled = true,
    selectionMode = "member",
    deadlineOffsetMs = 60 * 60 * 1000,
    weekStatus = "selection",
    kickoff = futureKickoff(),
    recordVeto = false,
  } = {}) {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await updateDoc(doc(db, "groups", GROUP_ID), {
        rules: { vetoEnabled, vetoVotesNeeded: 2, selectionMode: "member" },
      });
      await updateDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID), {
        status: weekStatus,
        selectionMode,
        selectionDeadline: new Date(Date.now() + deadlineOffsetMs),
      });
      const body = nomination(MEMBER);
      body.kickoff = kickoff;
      const nominationRef = doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "401");
      await setDoc(nominationRef, body);
      if (recordVeto) {
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "vetoes", `${MEMBER}_401`), {
          submittedBy: MEMBER,
          espnEventId: "401",
        });
        await deleteDoc(nominationRef);
      }
    });
  }

  function voteRef(db, voterId, nominationId = "401") {
    return doc(
      db,
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID,
      "nominations",
      nominationId,
      "vetoVotes",
      voterId
    );
  }

  it("lets another member vote once while Selections are open", async () => {
    await openVetoWindow();
    const voterDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    await assertSucceeds(setDoc(voteRef(voterDb, OTHER_MEMBER), vote(OTHER_MEMBER)));
    await assertFails(setDoc(voteRef(voterDb, OTHER_MEMBER), vote(OTHER_MEMBER)));
    await assertFails(deleteDoc(voteRef(voterDb, OTHER_MEMBER)));
    const own = await assertSucceeds(getDoc(voteRef(voterDb, OTHER_MEMBER)));
    expect(own.exists()).toBe(true);
  });

  it("hides who voted from everyone except that voter", async () => {
    await openVetoWindow();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(voteRef(ctx.firestore(), OTHER_MEMBER), {
        userId: OTHER_MEMBER,
        createdAt: new Date(),
      });
    });
    const selectorDb = testEnv.authenticatedContext(MEMBER).firestore();
    const voterDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    await assertFails(getDoc(voteRef(selectorDb, OTHER_MEMBER)));
    await assertFails(
      getDocs(
        collection(
          voterDb,
          "groups",
          GROUP_ID,
          "weeks",
          WEEK_ID,
          "nominations",
          "401",
          "vetoVotes"
        )
      )
    );
    await assertSucceeds(getDoc(voteRef(voterDb, OTHER_MEMBER)));
  });

  it("rejects the selector, outsiders, and votes after the window", async () => {
    await openVetoWindow();
    const selectorDb = testEnv.authenticatedContext(MEMBER).firestore();
    const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
    await assertFails(setDoc(voteRef(selectorDb, MEMBER), vote(MEMBER)));
    await assertFails(setDoc(voteRef(outsiderDb, OUTSIDER), vote(OUTSIDER)));

    await openVetoWindow({ weekStatus: "picking" });
    const voterDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    await assertFails(setDoc(voteRef(voterDb, OTHER_MEMBER), vote(OTHER_MEMBER)));

    await openVetoWindow({ deadlineOffsetMs: -60 * 1000 });
    await assertFails(setDoc(voteRef(voterDb, OTHER_MEMBER), vote(OTHER_MEMBER)));

    await openVetoWindow({ kickoff: pastKickoff() });
    await assertFails(setDoc(voteRef(voterDb, OTHER_MEMBER), vote(OTHER_MEMBER)));

    await openVetoWindow({ vetoEnabled: false });
    await assertFails(setDoc(voteRef(voterDb, OTHER_MEMBER), vote(OTHER_MEMBER)));

    await openVetoWindow({ selectionMode: "commissioner" });
    await assertFails(setDoc(voteRef(voterDb, OTHER_MEMBER), vote(OTHER_MEMBER)));
  });

  it("lets the commissioner vote on someone else's selection", async () => {
    await openVetoWindow();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(setDoc(voteRef(commishDb, COMMISH), vote(COMMISH)));
  });

  it("rejects a vote that names someone else or adds extra fields", async () => {
    await openVetoWindow();
    const voterDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    await assertFails(setDoc(voteRef(voterDb, COMMISH), vote(COMMISH)));
    await assertFails(
      setDoc(voteRef(voterDb, OTHER_MEMBER), { ...vote(OTHER_MEMBER), note: "no" })
    );
  });

  it("blocks clients from writing the veto record or the tally", async () => {
    await openVetoWindow();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "vetoTallies", "401"), {
        count: 1,
        votesNeeded: 2,
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "vetoes", `${MEMBER}_401`), {
        submittedBy: MEMBER,
        espnEventId: "401",
        voteCount: 2,
      });
    });
    const voterDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    const tally = doc(voterDb, "groups", GROUP_ID, "weeks", WEEK_ID, "vetoTallies", "401");
    const veto = doc(voterDb, "groups", GROUP_ID, "weeks", WEEK_ID, "vetoes", `${MEMBER}_401`);
    await assertFails(setDoc(doc(voterDb, "groups", GROUP_ID, "weeks", WEEK_ID, "vetoTallies", "new"), {
      count: 9,
      votesNeeded: 1,
    }));
    await assertFails(
      setDoc(doc(voterDb, "groups", GROUP_ID, "weeks", WEEK_ID, "vetoes", "forged"), {
        submittedBy: MEMBER,
        espnEventId: "401",
        voteCount: 9,
      })
    );
    const tallySnap = await assertSucceeds(getDoc(tally));
    expect(tallySnap.data().count).toBe(1);
    const vetoSnap = await assertSucceeds(getDoc(veto));
    expect(vetoSnap.data().espnEventId).toBe("401");
    await assertFails(updateDoc(tally, { count: 0 }));
    await assertFails(deleteDoc(veto));
  });

  it("stops the vetoed member from reselecting that game and lets the commissioner restore it", async () => {
    await openVetoWindow({ recordVeto: true });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const otherDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    await assertFails(
      setDoc(
        doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "401"),
        nomination(MEMBER)
      )
    );
    await assertSucceeds(
      setDoc(
        doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "401-restored"),
        nomination(MEMBER, "401")
      )
    );
    await assertSucceeds(
      setDoc(
        doc(otherDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "401-other"),
        nomination(OTHER_MEMBER, "401")
      )
    );
  });

  it("stops the selector from moving or deleting kickoff", async () => {
    await openVetoWindow();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const nominationRef = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "401");
    const before = await assertSucceeds(getDoc(nominationRef));
    await assertFails(updateDoc(nominationRef, { kickoff: pastKickoff() }));
    await assertFails(updateDoc(nominationRef, { kickoff: futureKickoff() }));
    await assertFails(updateDoc(nominationRef, { kickoff: deleteField() }));
    await assertSucceeds(updateDoc(nominationRef, { spread: 6 }));
    const after = await assertSucceeds(getDoc(nominationRef));
    expect(after.data().kickoff.toMillis()).toBe(before.data().kickoff.toMillis());
    expect(after.data().spread).toBe(6);
  });

  it("stops an update from putting a vetoed game back or reassigning it", async () => {
    await openVetoWindow();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(
        doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "402"),
        nomination(MEMBER, "402")
      );
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "vetoes", `${MEMBER}_401`), {
        submittedBy: MEMBER,
        espnEventId: "401",
      });
    });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const otherRef = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "402");
    const beforeSwap = await assertSucceeds(getDoc(otherRef));
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "gameLock", "current"), {
        kickoffs: { 403: beforeSwap.data().kickoff },
        liveIds: [],
      });
    });
    await assertFails(updateDoc(otherRef, { espnEventId: "401" }));
    await assertFails(updateDoc(otherRef, { submittedBy: OTHER_MEMBER }));
    await assertSucceeds(updateDoc(otherRef, { espnEventId: "403" }));
    const after = await assertSucceeds(getDoc(otherRef));
    expect(after.data().espnEventId).toBe("403");
    expect(after.data().submittedBy).toBe(MEMBER);

    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      updateDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "401"), {
        espnEventId: "404",
        kickoff: futureKickoff(),
      })
    );
  });

  it("swaps a member selection in one transaction and keeps the old one if the new game is vetoed", async () => {
    await openVetoWindow();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const oldRef = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "401");
    const newRef = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "403");
    await assertSucceeds(
      runTransaction(memberDb, async (transaction) => {
        transaction.set(newRef, nomination(MEMBER, "403"));
        transaction.delete(oldRef);
      })
    );
    const created = await assertSucceeds(getDoc(newRef));
    expect(created.exists()).toBe(true);
    expect(created.data().espnEventId).toBe("403");
    const removed = await assertSucceeds(getDoc(oldRef));
    expect(removed.exists()).toBe(false);

    await openVetoWindow({ recordVeto: true });
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(
        doc(ctx.firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "402"),
        nomination(MEMBER, "402")
      );
    });
    const current = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "402");
    const blocked = doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "401");
    await assertFails(
      runTransaction(memberDb, async (transaction) => {
        transaction.set(blocked, nomination(MEMBER, "401"));
        transaction.delete(current);
      })
    );
    const stillThere = await assertSucceeds(getDoc(current));
    expect(stillThere.exists()).toBe(true);
    expect(stillThere.data().espnEventId).toBe("402");
    const notCreated = await assertSucceeds(getDoc(blocked));
    expect(notCreated.exists()).toBe(false);
  });
});

describe("selection veto votes needed", () => {
  function leagueRules(votesNeeded) {
    return {
      selectionMode: "member",
      selectionsPerMember: 3,
      slateSize: 12,
      pickDeadline: "firstKickoff",
      tieBreaker: "commissionerOverride",
      customDeadlineHour: 18,
      customDeadlineMinute: 0,
      allowConfidencePick: false,
      allowLatePicks: false,
      latePickPenaltyWins: 1,
      pickMode: "ats",
      vetoEnabled: true,
      vetoVotesNeeded: votesNeeded,
    };
  }

  it("lets the commissioner save 1 through the number of other members", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const ref = doc(commishDb, "groups", GROUP_ID);
    await assertSucceeds(updateDoc(ref, { rules: leagueRules(1) }));
    await assertSucceeds(updateDoc(ref, { rules: leagueRules(2) }));
    const snap = await assertSucceeds(getDoc(ref));
    expect(snap.data().rules.vetoVotesNeeded).toBe(2);
    expect(snap.data().rules.vetoEnabled).toBe(true);
  });

  it("rejects zero, a non-integer, and a count above the other members", async () => {
    await seed();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const ref = doc(commishDb, "groups", GROUP_ID);
    await assertFails(updateDoc(ref, { rules: leagueRules(0) }));
    await assertFails(updateDoc(ref, { rules: leagueRules(-1) }));
    await assertFails(updateDoc(ref, { rules: leagueRules(3) }));
    await assertFails(updateDoc(ref, { rules: leagueRules(2.5) }));
    await assertFails(
      setDoc(doc(commishDb, "groups", "solo-bad"), {
        id: "solo-bad",
        name: "Solo",
        inviteCode: "SOLO00",
        commissionerId: COMMISH,
        memberIds: [COMMISH],
        rules: leagueRules(0),
      })
    );
  });

  it("lets a one-person league store an integer and blocks a member from writing it", async () => {
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      setDoc(doc(commishDb, "groups", "solo"), {
        id: "solo",
        name: "Solo",
        inviteCode: "SOLO11",
        commissionerId: COMMISH,
        memberIds: [COMMISH],
        rules: leagueRules(2),
      })
    );
    await seed();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertFails(updateDoc(doc(memberDb, "groups", GROUP_ID), { rules: leagueRules(1) }));
  });

  it("still lets a member leave and a commissioner rename when the stored number is above the new cap", async () => {
    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await updateDoc(doc(db, "groups", GROUP_ID), {
        memberIds: [COMMISH, OTHER_MEMBER],
        rules: leagueRules(2),
      });
    });
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    const ref = doc(commishDb, "groups", GROUP_ID);
    const before = await assertSucceeds(getDoc(ref));
    expect(before.data().memberIds).toEqual([COMMISH, OTHER_MEMBER]);
    await assertSucceeds(updateDoc(ref, { name: "Still named" }));
    await assertFails(
      updateDoc(ref, { rules: { ...leagueRules(2), pickMode: "straightUp" } })
    );
    await assertSucceeds(updateDoc(ref, { rules: leagueRules(1) }));
    await assertFails(updateDoc(ref, { rules: leagueRules(2) }));

    await seed();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID), {
        rules: leagueRules(2),
      });
    });
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      updateDoc(doc(memberDb, "groups", GROUP_ID), { memberIds: arrayRemove(MEMBER) })
    );
  });
});

describe("coordinator roles", () => {
  const future = () => new Date(Date.now() + 60 * 60 * 1000);

  function bothSeats() {
    return { oc: MEMBER, dc: OTHER_MEMBER };
  }

  async function appointBoth() {
    await seed();
    await assertSucceeds(
      updateDoc(doc(testEnv.authenticatedContext(COMMISH).firestore(), "groups", GROUP_ID), {
        coordinators: bothSeats(),
      })
    );
  }

  function nomination(submittedBy, id = "nom1") {
    return {
      id,
      submittedBy,
      submitterName: submittedBy,
      espnEventId: "401000001",
      spread: 3.5,
      spreadTeamId: "333",
      homeTeamId: "333",
      homeTeamName: "Alabama",
      awayTeamId: "61",
      awayTeamName: "Georgia",
      kickoff: future(),
      createdAt: new Date(),
    };
  }

  it("lets the commissioner appoint two different members and clear the map", async () => {
    await appointBoth();
    const ref = doc(testEnv.authenticatedContext(COMMISH).firestore(), "groups", GROUP_ID);
    const saved = await assertSucceeds(getDoc(ref));
    expect(saved.data().coordinators).toEqual(bothSeats());
    await assertSucceeds(updateDoc(ref, { coordinators: deleteField() }));
    const cleared = await assertSucceeds(getDoc(ref));
    expect(cleared.data().coordinators).toBeUndefined();
    await assertSucceeds(updateDoc(ref, { name: "Still the commissioner's league" }));
  });

  it("rejects the same person twice, the commissioner, an outsider, and an extra key", async () => {
    await seed();
    const ref = doc(testEnv.authenticatedContext(COMMISH).firestore(), "groups", GROUP_ID);
    await assertFails(updateDoc(ref, { coordinators: { oc: MEMBER, dc: MEMBER } }));
    await assertFails(updateDoc(ref, { coordinators: { oc: COMMISH } }));
    await assertFails(updateDoc(ref, { coordinators: { dc: OUTSIDER } }));
    await assertFails(updateDoc(ref, { coordinators: { oc: MEMBER, admin: true } }));
    await assertFails(updateDoc(ref, { coordinators: { oc: "" } }));
    const unchanged = await assertSucceeds(getDoc(ref));
    expect(unchanged.data().coordinators).toBeUndefined();
  });

  it("blocks a member and a coordinator from writing seats or league rules", async () => {
    await appointBoth();
    const memberRef = doc(testEnv.authenticatedContext(MEMBER).firestore(), "groups", GROUP_ID);
    const otherRef = doc(testEnv.authenticatedContext(OTHER_MEMBER).firestore(), "groups", GROUP_ID);
    await assertFails(updateDoc(memberRef, { coordinators: { oc: OTHER_MEMBER } }));
    await assertFails(updateDoc(otherRef, { coordinators: deleteField() }));
    await assertFails(updateDoc(memberRef, { name: "Taken over" }));
    await assertFails(updateDoc(memberRef, { commissionerId: MEMBER }));
    await assertFails(
      updateDoc(memberRef, {
        rules: {
          selectionMode: "member",
          selectionsPerMember: 3,
          slateSize: 12,
          pickDeadline: "firstKickoff",
          tieBreaker: "commissionerOverride",
          customDeadlineHour: 18,
          customDeadlineMinute: 0,
          allowConfidencePick: false,
          allowLatePicks: false,
          latePickPenaltyWins: 1,
          pickMode: "straightUp",
          vetoEnabled: false,
          vetoVotesNeeded: 1,
        },
      })
    );
    await assertFails(updateDoc(memberRef, { memberIds: [COMMISH, MEMBER] }));
  });

  it("lets a coordinator run the week and keeps scoring mode and deletes with the commissioner", async () => {
    await appointBoth();
    const ocWeek = doc(
      testEnv.authenticatedContext(MEMBER).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    const dcWeek = doc(
      testEnv.authenticatedContext(OTHER_MEMBER).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertSucceeds(updateDoc(ocWeek, { pickDeadline: future() }));
    await assertSucceeds(
      updateDoc(ocWeek, {
        selectionDeadline: future(),
        selectionDeadlineSetAt: new Date(),
        selectionDeadlineSetBy: MEMBER,
      })
    );
    await assertSucceeds(updateDoc(dcWeek, { status: "locked", lockedAt: new Date() }));
    await assertSucceeds(updateDoc(ocWeek, { status: "picking" }));
    await assertSucceeds(updateDoc(ocWeek, { tieBreakOrder: [MEMBER, OTHER_MEMBER, COMMISH] }));
    await assertFails(
      updateDoc(ocWeek, {
        pickLockMode: "firstKickoff",
        weekLockAt: future(),
        gameIds: ["game1"],
        gameKickoffs: { game1: future() },
        remainingLockAt: future(),
      })
    );
    await assertFails(updateDoc(ocWeek, { pickMode: "straightUp" }));
    await assertSucceeds(
      updateDoc(doc(testEnv.authenticatedContext(COMMISH).firestore(), "groups", GROUP_ID, "weeks", WEEK_ID), {
        pickMode: "straightUp",
      })
    );
    await assertFails(deleteDoc(ocWeek));
    await assertFails(deleteDoc(doc(testEnv.authenticatedContext(MEMBER).firestore(), "groups", GROUP_ID)));
    await assertFails(
      deleteDoc(
        doc(testEnv.authenticatedContext(MEMBER).firestore(), "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER)
      )
    );
  });

  it("lets a coordinator read and mirror another member's sheet while the week is open", async () => {
    await appointBoth();
    const ocDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(getDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER)));
    await assertSucceeds(
      updateDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "picks", OTHER_MEMBER), {
        picks: { game1: "away" },
      })
    );
    await assertSucceeds(
      setDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "submissions", OTHER_MEMBER), {
        userId: OTHER_MEMBER,
        displayName: OTHER_MEMBER,
        submittedAt: new Date(),
      })
    );
    await assertFails(
      setDoc(doc(ocDb, "groups", GROUP_ID, "standings", "current"), {
        groupId: GROUP_ID,
        entries: [],
      })
    );
  });

  it("lets a coordinator open the slate and the next week", async () => {
    await appointBoth();
    const ocDb = testEnv.authenticatedContext(MEMBER).firestore();
    const memberDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await updateDoc(doc(db, "groups", GROUP_ID), {
        coordinators: { oc: MEMBER },
      });
      await updateDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID), {
        status: "selection",
      });
    });
    await assertSucceeds(
      setDoc(
        doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "for-member"),
        nomination(OTHER_MEMBER, "for-member")
      )
    );
    await assertSucceeds(
      setDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "game-new"), {
        id: "game-new",
        espnEventId: "game-new",
        homeTeamId: "333",
        awayTeamId: "61",
        kickoff: future(),
        status: "scheduled",
      })
    );
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "game-blocked"), {
        id: "game-blocked",
        status: "scheduled",
      })
    );
    await assertSucceeds(
      setDoc(doc(ocDb, "groups", GROUP_ID, "weeks", "2026-W11"), {
        id: "2026-W11",
        seasonYear: 2026,
        weekNumber: 11,
        status: "selection",
        nominationCount: 0,
        slateSize: 12,
        selectionMode: "member",
        selectionsPerMember: 3,
      })
    );
    await assertFails(
      setDoc(doc(ocDb, "groups", GROUP_ID, "weeks", "2026-W13"), {
        id: "2026-W13",
        seasonYear: 2026,
        weekNumber: 13,
        status: "picking",
        nominationCount: 0,
        pickDeadline: future(),
        pickMode: "straightUp",
      })
    );
    await assertSucceeds(
      setDoc(doc(testEnv.authenticatedContext(COMMISH).firestore(), "groups", GROUP_ID, "weeks", "2026-W14"), {
        id: "2026-W14",
        seasonYear: 2026,
        weekNumber: 14,
        status: "picking",
        nominationCount: 0,
        pickDeadline: future(),
        pickMode: "straightUp",
      })
    );
    await assertFails(
      setDoc(doc(memberDb, "groups", GROUP_ID, "weeks", "2026-W12"), {
        id: "2026-W12",
        seasonYear: 2026,
        weekNumber: 12,
        status: "picking",
        nominationCount: 0,
        pickDeadline: future(),
      })
    );
  });

  it("ignores a seat after that person leaves or is the commissioner", async () => {
    await appointBoth();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID), {
        memberIds: [COMMISH, OTHER_MEMBER],
        coordinators: { oc: MEMBER, dc: COMMISH },
      });
    });
    const departed = doc(
      testEnv.authenticatedContext(MEMBER).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertFails(updateDoc(departed, { pickDeadline: future() }));
    const commishWeek = doc(
      testEnv.authenticatedContext(COMMISH).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertSucceeds(updateDoc(commishWeek, { pickMode: "straightUp" }));
  });

  it("keeps a league with no coordinators on the old commissioner path", async () => {
    await seed();
    await assertSucceeds(
      updateDoc(doc(testEnv.authenticatedContext(COMMISH).firestore(), "groups", GROUP_ID), {
        coordinators: null,
      })
    );
    const memberWeek = doc(
      testEnv.authenticatedContext(MEMBER).firestore(),
      "groups",
      GROUP_ID,
      "weeks",
      WEEK_ID
    );
    await assertFails(updateDoc(memberWeek, { pickDeadline: future() }));
    await assertSucceeds(updateDoc(memberWeek, { nominationCount: increment(1) }));
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      setDoc(doc(commishDb, "groups", "born-null"), {
        id: "born-null",
        name: "Born Null",
        inviteCode: "NULL01",
        commissionerId: COMMISH,
        memberIds: [COMMISH],
        coordinators: null,
      })
    );
    await assertFails(
      setDoc(doc(commishDb, "groups", "born-spoof"), {
        id: "born-spoof",
        name: "Born Spoof",
        inviteCode: "SPOOF1",
        commissionerId: COMMISH,
        memberIds: [COMMISH],
        coordinators: { oc: MEMBER },
      })
    );
  });

  it("lets a coordinator toggle rolling lock and no other league rule", async () => {
    await appointBoth();
    const ocRef = doc(testEnv.authenticatedContext(MEMBER).firestore(), "groups", GROUP_ID);
    await assertFails(updateDoc(ocRef, { "rules.pickDeadline": "rolling" }));
    await assertSucceeds(updateDoc(ocRef, { "rules.pickDeadline": "firstKickoff" }));
    await assertFails(updateDoc(ocRef, { "rules.pickDeadline": "custom" }));

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await updateDoc(doc(db, "groups", GROUP_ID), {
        coordinators: { oc: MEMBER },
        rules: {
          selectionMode: "member",
          selectionsPerMember: 3,
          slateSize: 12,
          pickDeadline: "firstKickoff",
          tieBreaker: "commissionerOverride",
          customDeadlineHour: 18,
          customDeadlineMinute: 0,
          allowConfidencePick: false,
          allowLatePicks: false,
          latePickPenaltyWins: 1,
          pickMode: "ats",
          vetoEnabled: false,
          vetoVotesNeeded: 1,
        },
      });
    });
    await assertFails(updateDoc(ocRef, { "rules.pickDeadline": "rolling" }));
    const saved = await assertSucceeds(getDoc(ocRef));
    expect(saved.data().rules.pickDeadline).toBe("firstKickoff");
    expect(saved.data().rules.pickMode).toBe("ats");
    await assertFails(updateDoc(ocRef, { "rules.pickMode": "straightUp" }));
    await assertFails(updateDoc(ocRef, { "rules.allowLatePicks": true }));
    await assertFails(updateDoc(ocRef, { name: "Taken", "rules.pickDeadline": "firstKickoff" }));
    const memberRef = doc(testEnv.authenticatedContext(OTHER_MEMBER).firestore(), "groups", GROUP_ID);
    await assertFails(updateDoc(memberRef, { "rules.pickDeadline": "firstKickoff" }));
  });

  it("freezes a nomination spread after kickoff and blocks game create, delete, and lockedSpread", async () => {
    await appointBoth();
    const past = new Date(Date.now() - 60 * 1000);
    const ocDb = testEnv.authenticatedContext(MEMBER).firestore();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await updateDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID), { status: "selection" });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "played"), {
        id: "played",
        submittedBy: OTHER_MEMBER,
        submitterName: OTHER_MEMBER,
        espnEventId: "401000099",
        spread: 3.5,
        spreadTeamId: "333",
        kickoff: past,
        createdAt: new Date(),
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "started"), {
        id: "started",
        espnEventId: "started",
        kickoff: past,
        status: "scheduled",
        spread: 3.5,
        spreadTeamId: "333",
      });
    });
    const played = (db) => doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "played");
    await assertFails(updateDoc(played(ocDb), { spread: 14 }));
    await assertFails(updateDoc(played(commishDb), { spread: 14, spreadTeamId: "61" }));
    await assertFails(updateDoc(played(ocDb), { kickoff: future() }));
    const openNom = doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "nominations", "open");
    await assertSucceeds(
      setDoc(openNom, {
        id: "open",
        submittedBy: OTHER_MEMBER,
        submitterName: OTHER_MEMBER,
        espnEventId: "401000100",
        spread: 3.5,
        spreadTeamId: "333",
        kickoff: future(),
        createdAt: new Date(),
      })
    );
    await assertSucceeds(updateDoc(openNom, { spread: 6 }));

    await assertFails(
      setDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "late"), {
        id: "late",
        kickoff: past,
        status: "scheduled",
        spread: 9,
      })
    );
    await assertFails(
      setDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "late-commish"), {
        id: "late-commish",
        kickoff: past,
        status: "scheduled",
      })
    );
    await assertFails(
      setDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "graded"), {
        id: "graded",
        kickoff: future(),
        status: "scheduled",
        lockedSpread: 7,
        lockedSpreadTeamId: "333",
      })
    );
    const fresh = doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "fresh");
    await assertSucceeds(
      setDoc(fresh, { id: "fresh", kickoff: future(), status: "scheduled", spread: 3 })
    );
    await assertSucceeds(deleteDoc(fresh));
    await assertFails(
      updateDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "started"), {
        spread: 14,
        spreadTeamId: "61",
      })
    );
    await assertFails(deleteDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "started")));
    await assertFails(deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "started")));
    await assertFails(
      setDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "gameLock", "current"), {
        kickoffs: {},
        liveIds: [],
      })
    );
  });

  it("denies create and delete of a later game after the week locks", async () => {
    await appointBoth();
    const ocDb = testEnv.authenticatedContext(MEMBER).firestore();
    const commishDb = testEnv.authenticatedContext(COMMISH).firestore();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await updateDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID), {
        status: "locked",
        pickLockMode: "firstKickoff",
        pickDeadline: new Date(Date.now() - 60 * 1000),
      });
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "later"), {
        id: "later",
        espnEventId: "later",
        kickoff: future(),
        status: "scheduled",
        spread: 3.5,
        spreadTeamId: "333",
      });
    });
    await assertFails(deleteDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "later")));
    await assertFails(deleteDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "later")));
    await assertFails(
      setDoc(doc(ocDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "rebuilt"), {
        id: "rebuilt",
        kickoff: future(),
        status: "scheduled",
        spread: 14,
        spreadTeamId: "61",
      })
    );
    await assertFails(
      setDoc(doc(commishDb, "groups", GROUP_ID, "weeks", WEEK_ID, "games", "rebuilt-commish"), {
        id: "rebuilt-commish",
        kickoff: future(),
        status: "scheduled",
        spread: 14,
        spreadTeamId: "61",
      })
    );
  });

  it("does not let a coordinator operate the same week id in another league", async () => {
    await appointBoth();
    const weekId = "2026-W7";
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "groups", GROUP_ID, "weeks", weekId), {
        id: weekId,
        seasonYear: 2026,
        weekNumber: 7,
        status: "picking",
        nominationCount: 0,
      });
      await setDoc(doc(db, "groups", "other-league"), {
        id: "other-league",
        name: "Other",
        inviteCode: "OTHER1",
        commissionerId: COMMISH,
        memberIds: [COMMISH, MEMBER],
      });
      await setDoc(doc(db, "groups", "other-league", "weeks", weekId), {
        id: weekId,
        seasonYear: 2026,
        weekNumber: 7,
        status: "picking",
        nominationCount: 0,
      });
    });
    const ocDb = testEnv.authenticatedContext(MEMBER).firestore();
    await assertSucceeds(
      updateDoc(doc(ocDb, "groups", GROUP_ID, "weeks", weekId), { pickDeadline: future() })
    );
    await assertFails(
      updateDoc(doc(ocDb, "groups", "other-league", "weeks", weekId), { pickDeadline: future() })
    );
    await assertFails(
      setDoc(doc(ocDb, "groups", "other-league", "weeks", weekId, "gameLock", "current"), {
        kickoffs: {},
      })
    );
    await assertFails(
      setDoc(doc(ocDb, "groups", GROUP_ID, "weeks", weekId, "games", "late"), {
        id: "late",
        kickoff: new Date(Date.now() - 60 * 1000),
        status: "scheduled",
      })
    );
  });

  it("clears a coordinator seat on leave and blocks a rejoin that would restore it", async () => {
    await appointBoth();
    const memberDb = testEnv.authenticatedContext(MEMBER).firestore();
    const group = doc(memberDb, "groups", GROUP_ID);

    await assertFails(
      updateDoc(group, {
        memberIds: arrayRemove(MEMBER),
        coordinators: deleteField(),
      })
    );

    await assertSucceeds(updateDoc(group, { memberIds: arrayRemove(MEMBER) }));
    await assertSucceeds(
      setDoc(doc(memberDb, "groups", GROUP_ID, "joinTickets", MEMBER), {
        code: "ABC123",
        createdAt: serverTimestamp(),
      })
    );
    await assertFails(updateDoc(group, { memberIds: arrayUnion(MEMBER) }));

    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", GROUP_ID), {
        memberIds: [COMMISH, MEMBER, OTHER_MEMBER],
        coordinators: { oc: MEMBER, dc: OTHER_MEMBER },
      });
    });
    await assertSucceeds(
      updateDoc(group, {
        memberIds: arrayRemove(MEMBER),
        coordinators: { dc: OTHER_MEMBER },
      })
    );
    await assertSucceeds(
      setDoc(doc(memberDb, "groups", GROUP_ID, "joinTickets", MEMBER), {
        code: "ABC123",
        createdAt: serverTimestamp(),
      })
    );
    await assertSucceeds(updateDoc(group, { memberIds: arrayUnion(MEMBER) }));
    const saved = await assertSucceeds(getDoc(group));
    expect(saved.data().coordinators).toEqual({ dc: OTHER_MEMBER });
    await assertFails(
      updateDoc(doc(memberDb, "groups", GROUP_ID, "weeks", WEEK_ID), { pickDeadline: future() })
    );
  });
});

describe("public league browse index", () => {
  const PUBLIC_ID = "public-league";
  const PRIVATE_ID = "private-league";

  function indexPayload(groupId, code, name, extra = {}) {
    return {
      groupId,
      name,
      inviteCode: code,
      memberCount: 2,
      updatedAt: serverTimestamp(),
      ...extra,
    };
  }

  async function seedLeagues() {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "groups", PUBLIC_ID), {
        id: PUBLIC_ID,
        name: "Saturday Slate",
        inviteCode: "PUB123",
        commissionerId: COMMISH,
        memberIds: [COMMISH, MEMBER],
        isPublic: true,
      });
      await setDoc(doc(db, "groups", PRIVATE_ID), {
        id: PRIVATE_ID,
        name: "Office Pool",
        inviteCode: "PRIV88",
        commissionerId: COMMISH,
        memberIds: [COMMISH],
        isPublic: false,
      });
      await setDoc(doc(db, "groups", PRIVATE_ID, "weeks", "2026-W1", "picks", COMMISH), {
        userId: COMMISH,
        picks: [{ teamId: "333" }],
      });
      await setDoc(doc(db, "publicLeagues", PUBLIC_ID), {
        groupId: PUBLIC_ID,
        name: "Saturday Slate",
        inviteCode: "PUB123",
        memberCount: 2,
        updatedAt: new Date(),
      });
    });
  }

  it("lets a signed-in outsider list public leagues without private data", async () => {
    await seedLeagues();
    const outsider = testEnv.authenticatedContext(OUTSIDER).firestore();
    const listed = await assertSucceeds(getDocs(collection(outsider, "publicLeagues")));
    const ids = listed.docs.map((entry) => entry.id);
    expect(ids).toContain(PUBLIC_ID);
    expect(ids).not.toContain(PRIVATE_ID);

    await assertFails(getDoc(doc(outsider, "groups", PUBLIC_ID)));
    await assertFails(getDoc(doc(outsider, "groups", PRIVATE_ID)));
    await assertFails(
      getDocs(query(collection(outsider, "groups"), where("isPublic", "==", true)))
    );
    await assertFails(
      getDoc(doc(outsider, "groups", PRIVATE_ID, "weeks", "2026-W1", "picks", COMMISH))
    );
    await assertFails(
      getDoc(doc(testEnv.unauthenticatedContext().firestore(), "publicLeagues", PUBLIC_ID))
    );
  });

  it("lets the commissioner index a public league and blocks a private one", async () => {
    await seedLeagues();
    const commish = testEnv.authenticatedContext(COMMISH).firestore();
    await assertSucceeds(
      setDoc(
        doc(commish, "publicLeagues", PUBLIC_ID),
        indexPayload(PUBLIC_ID, "PUB123", "Saturday Slate")
      )
    );
    await assertFails(
      setDoc(
        doc(commish, "publicLeagues", PRIVATE_ID),
        indexPayload(PRIVATE_ID, "PRIV88", "Office Pool")
      )
    );
    await assertFails(
      setDoc(
        doc(commish, "publicLeagues", PUBLIC_ID),
        indexPayload(PUBLIC_ID, "PUB123", "Saturday Slate", { memberIds: [COMMISH] })
      )
    );
    await assertFails(
      setDoc(
        doc(testEnv.authenticatedContext(MEMBER).firestore(), "publicLeagues", PUBLIC_ID),
        indexPayload(PUBLIC_ID, "PUB123", "Saturday Slate")
      )
    );
    await assertSucceeds(
      updateDoc(doc(commish, "publicLeagues", PUBLIC_ID), { memberCount: 3 })
    );
  });

  describe("Mode B full bowl slate (2026-BOWL)", () => {
    const BOWL_WEEK = "2026-BOWL";
    const FUTURE = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000);

    async function seedBowlWeek() {
      await seed();
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", BOWL_WEEK), {
          id: BOWL_WEEK,
          seasonYear: 2026,
          weekNumber: 1,
          status: "picking",
          slateSize: 40,
          nominationCount: 0,
          slateSource: "bowlCatalog",
          bowlFullSlate: true,
          pickLockMode: "rolling",
          pickDeadline: FUTURE,
          seasonType: 3,
        });
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", BOWL_WEEK, "games", "g-open"), {
          id: "g-open",
          espnEventId: "g-open",
          kickoff: FUTURE,
          status: "scheduled",
          homeTeamId: "h1",
          awayTeamId: "a1",
          spread: 3,
          spreadTeamId: "h1",
        });
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", BOWL_WEEK, "gameLock", "current"), {
          kickoffs: { "g-open": FUTURE },
          phases: { "g-open": "pre" },
          liveIds: [],
        });
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", BOWL_WEEK, "picks", MEMBER), {
          userId: MEMBER,
          picks: {},
          isLocked: false,
        });
      });
    }

    it("denies member, commissioner, and coordinator direct pick writes", async () => {
      await seedBowlWeek();
      const member = testEnv.authenticatedContext(MEMBER).firestore();
      const commish = testEnv.authenticatedContext(COMMISH).firestore();
      const pickPath = doc(member, "groups", GROUP_ID, "weeks", BOWL_WEEK, "picks", MEMBER);
      await assertFails(
        updateDoc(pickPath, {
          picks: { "g-open": "h1" },
        })
      );
      const commishForMember = doc(
        commish,
        "groups",
        GROUP_ID,
        "weeks",
        BOWL_WEEK,
        "picks",
        OTHER_MEMBER
      );
      await assertFails(
        setDoc(commishForMember, {
          userId: OTHER_MEMBER,
          picks: { "g-open": "h1" },
          isLocked: false,
        })
      );
    });

    it("denies member pick delete on full catalog weeks", async () => {
      await seedBowlWeek();
      const member = testEnv.authenticatedContext(MEMBER).firestore();
      await assertFails(
        deleteDoc(doc(member, "groups", GROUP_ID, "weeks", BOWL_WEEK, "picks", MEMBER))
      );
    });

    it("lets the commissioner tear down a full bowl-slate week (deleteGroup / leaveAllGroups)", async () => {
      await seedBowlWeek();
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", BOWL_WEEK, "picks", OTHER_MEMBER), {
          userId: OTHER_MEMBER,
          picks: {},
          isLocked: false,
        });
        await setDoc(doc(db, "groups", GROUP_ID, "weeks", BOWL_WEEK, "picks", COMMISH), {
          userId: COMMISH,
          picks: {},
          isLocked: false,
        });
      });
      const commish = testEnv.authenticatedContext(COMMISH).firestore();
      await assertSucceeds(
        deleteDoc(doc(commish, "groups", GROUP_ID, "weeks", BOWL_WEEK, "picks", MEMBER))
      );
      await assertSucceeds(
        deleteDoc(doc(commish, "groups", GROUP_ID, "weeks", BOWL_WEEK, "picks", OTHER_MEMBER))
      );
      await assertSucceeds(
        deleteDoc(doc(commish, "groups", GROUP_ID, "weeks", BOWL_WEEK, "picks", COMMISH))
      );
      await assertSucceeds(deleteDoc(doc(commish, "groups", GROUP_ID, "weeks", BOWL_WEEK)));
    });

  });

  it("lets the commissioner remove the index after the league goes private", async () => {
    await seedLeagues();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), "groups", PUBLIC_ID), { isPublic: false });
    });
    const commish = testEnv.authenticatedContext(COMMISH).firestore();
    const index = doc(commish, "publicLeagues", PUBLIC_ID);
    await assertFails(updateDoc(index, { memberCount: 1 }));
    await assertFails(
      deleteDoc(doc(testEnv.authenticatedContext(OUTSIDER).firestore(), "publicLeagues", PUBLIC_ID))
    );
    await assertSucceeds(deleteDoc(index));
  });
});
