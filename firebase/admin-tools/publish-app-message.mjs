#!/usr/bin/env node
/**
 * Publish an in-app App Message (Alert Center announcements).
 *
 *   export GOOGLE_APPLICATION_CREDENTIALS=~/secrets/pickems-sa.json
 *   node firebase/admin-tools/publish-app-message.mjs \
 *     --title "What's new" \
 *     --body "Bowl Bonanza is in the app. Open Home to see how your league works." \
 *     [--min-build 10061] [--max-build 10100] \
 *     [--deep-link "pickems://home"] \
 *     [--expires 2027-02-01] \
 *     [--dry-run]
 *
 * Never commit the service-account JSON. See set-admin.mjs.
 */
import { initializeApp, applicationDefault } from "firebase-admin/app";
import { getFirestore, FieldValue, Timestamp } from "firebase-admin/firestore";

function usage() {
  console.error(`Usage:
  node firebase/admin-tools/publish-app-message.mjs \\
    --title "Short title" \\
    --body "Plain-text body" \\
    [--min-build N] [--max-build N] \\
    [--deep-link "pickems://..."] \\
    [--expires YYYY-MM-DD] \\
    [--dry-run]`);
  process.exit(1);
}

function readArg(name) {
  const idx = process.argv.indexOf(name);
  if (idx === -1 || idx === process.argv.length - 1) {
    return undefined;
  }
  return process.argv[idx + 1];
}

const title = readArg("--title");
const body = readArg("--body");
const dryRun = process.argv.includes("--dry-run");
const minBuildRaw = readArg("--min-build");
const maxBuildRaw = readArg("--max-build");
const deepLink = readArg("--deep-link");
const expiresRaw = readArg("--expires");

if (!title?.trim() || !body?.trim()) {
  usage();
}

if (!process.env.GOOGLE_APPLICATION_CREDENTIALS && !process.env.FIREBASE_CONFIG) {
  console.error(
    "GOOGLE_APPLICATION_CREDENTIALS is not set.\n" +
      "  export GOOGLE_APPLICATION_CREDENTIALS=~/secrets/pickems-sa.json"
  );
  process.exit(1);
}

const payload = {
  title: title.trim(),
  body: body.trim(),
  published: true,
  createdAt: FieldValue.serverTimestamp(),
  publishedAt: FieldValue.serverTimestamp(),
};

if (minBuildRaw !== undefined) {
  const minBuild = Number.parseInt(minBuildRaw, 10);
  if (!Number.isFinite(minBuild) || minBuild < 1) {
    console.error("--min-build must be a positive integer");
    process.exit(1);
  }
  payload.minBuild = minBuild;
}
if (maxBuildRaw !== undefined) {
  const maxBuild = Number.parseInt(maxBuildRaw, 10);
  if (!Number.isFinite(maxBuild) || maxBuild < 1) {
    console.error("--max-build must be a positive integer");
    process.exit(1);
  }
  payload.maxBuild = maxBuild;
}
if (deepLink?.trim()) {
  payload.deepLink = deepLink.trim();
}
if (expiresRaw) {
  const expires = new Date(`${expiresRaw}T23:59:59.000Z`);
  if (Number.isNaN(expires.getTime())) {
    console.error("--expires must be YYYY-MM-DD");
    process.exit(1);
  }
  payload.expiresAt = Timestamp.fromDate(expires);
}

if (dryRun) {
  console.log("Dry run — would write appMessages document:");
  console.log(JSON.stringify({ ...payload, createdAt: "<serverTimestamp>", publishedAt: "<serverTimestamp>" }, null, 2));
  process.exit(0);
}

initializeApp({ credential: applicationDefault() });

try {
  const ref = await getFirestore().collection("appMessages").doc();
  await ref.set(payload);
  console.log("Published app message");
  console.log(`  id:    ${ref.id}`);
  console.log(`  title: ${payload.title}`);
} catch (error) {
  console.error(error?.message ?? error);
  process.exit(1);
}