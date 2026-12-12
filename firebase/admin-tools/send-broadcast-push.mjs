#!/usr/bin/env node
/**
 * Send a broadcast push to every user with a stored FCM token.
 *
 *   export GOOGLE_APPLICATION_CREDENTIALS=~/secrets/pickems-sa.json
 *   node firebase/admin-tools/send-broadcast-push.mjs \
 *     --title "What's new" \
 *     --body "Bowl Bonanza is live — open the app to see your league." \
 *     [--deep-link "pickems://discover"] \
 *     [--dry-run] \
 *     [--confirm]
 *
 * Requires --confirm to send (or use --dry-run). Never commit the service-account JSON.
 */
import { initializeApp, applicationDefault } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import {
  buildBroadcastMulticastPayload,
  chunkTokens,
  collectFcmTokens,
  parseBroadcastPushArgs,
  summarizeMulticastResponses,
  validateBroadcastPushInput,
} from "./broadcast-push-lib.mjs";

function usage() {
  console.error(`Usage:
  node firebase/admin-tools/send-broadcast-push.mjs \\
    --title "Short title" \\
    --body "Plain-text body" \\
    [--deep-link "pickems://..."] \\
    [--dry-run] \\
    [--confirm]

  Sends require --confirm. --dry-run prints the token count and payload without sending.`);
  process.exit(1);
}

const args = parseBroadcastPushArgs(process.argv.slice(2));

if (process.argv.includes("--help") || process.argv.includes("-h")) {
  usage();
}

const validated = validateBroadcastPushInput(args);
if (!validated.ok) {
  console.error(validated.message);
  usage();
}

const { title, body, deepLink } = validated;

if (!args.dryRun && !args.confirm) {
  console.error(
    "Refusing to send without --confirm.\n" +
      "  Re-run with --dry-run to preview, or add --confirm to broadcast."
  );
  process.exit(1);
}

if (!process.env.GOOGLE_APPLICATION_CREDENTIALS && !process.env.FIREBASE_CONFIG) {
  console.error(
    "GOOGLE_APPLICATION_CREDENTIALS is not set.\n" +
      "  export GOOGLE_APPLICATION_CREDENTIALS=~/secrets/pickems-sa.json"
  );
  process.exit(1);
}

initializeApp({ credential: applicationDefault() });

try {
  const usersSnap = await getFirestore().collection("users").select("fcmToken").get();
  const tokens = collectFcmTokens(usersSnap.docs.map((doc) => doc.data()));
  const payload = buildBroadcastMulticastPayload({ title, body, deepLink });

  if (args.dryRun) {
    console.log("Dry run — would multicast to devices:");
    console.log(`  tokenCount: ${tokens.length}`);
    console.log(`  batchCount: ${chunkTokens(tokens).length}`);
    console.log("  payload:");
    console.log(JSON.stringify(payload, null, 2));
    process.exit(0);
  }

  if (tokens.length === 0) {
    console.log("No FCM tokens found — nothing to send.");
    process.exit(0);
  }

  const messaging = getMessaging();
  const batches = chunkTokens(tokens);
  let totalSent = 0;
  let totalFailed = 0;
  let totalInvalidToken = 0;

  console.log(`Broadcasting to ${tokens.length} device(s) in ${batches.length} batch(es)…`);

  for (let i = 0; i < batches.length; i += 1) {
    const batchTokens = batches[i];
    const result = await messaging.sendEachForMulticast({
      ...payload,
      tokens: batchTokens,
    });
    const summary = summarizeMulticastResponses(result.responses);
    totalSent += summary.sent;
    totalFailed += summary.failed;
    totalInvalidToken += summary.invalidToken;
    console.log(
      `  batch ${i + 1}/${batches.length}: sent=${summary.sent} failed=${summary.failed} invalidToken=${summary.invalidToken}`
    );
  }

  console.log("Broadcast complete");
  console.log(`  sent:         ${totalSent}`);
  console.log(`  failed:       ${totalFailed}`);
  console.log(`  invalidToken: ${totalInvalidToken}`);
  console.log(`  title:        ${title}`);
} catch (error) {
  console.error(error?.message ?? error);
  process.exit(1);
}