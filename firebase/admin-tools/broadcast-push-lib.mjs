/**
 * Pure helpers for send-broadcast-push.mjs (unit-tested).
 */

export const MULTICAST_BATCH_SIZE = 500;

const UNIVERSAL_LINK_HOSTS = new Set([
  "pickems.app",
  "www.pickems.app",
  "pickems-fb.web.app",
  "pickems-fb.firebaseapp.com",
]);

/** @param {string[]} argv */
export function parseBroadcastPushArgs(argv) {
  function readArg(name) {
    const idx = argv.indexOf(name);
    if (idx === -1 || idx === argv.length - 1) {
      return undefined;
    }
    return argv[idx + 1];
  }

  return {
    title: readArg("--title"),
    body: readArg("--body"),
    deepLink: readArg("--deep-link"),
    dryRun: argv.includes("--dry-run"),
    confirm: argv.includes("--confirm"),
  };
}

/**
 * @param {{
 *   title?: string;
 *   body?: string;
 *   deepLink?: string;
 *   dryRun?: boolean;
 *   confirm?: boolean;
 * }}
 * @returns {{ ok: true, title: string, body: string, deepLink?: string } | { ok: false, message: string }}
 */
export function validateBroadcastPushInput(input) {
  const title = input.title?.trim() ?? "";
  const body = input.body?.trim() ?? "";
  if (!title || !body) {
    return { ok: false, message: "--title and --body are required non-empty strings" };
  }

  const deepLinkRaw = input.deepLink?.trim();
  if (deepLinkRaw) {
    if (!isValidAnnouncementDeepLink(deepLinkRaw)) {
      return {
        ok: false,
        message:
          `--deep-link is not a supported Pickems route: ${deepLinkRaw}\n` +
          "  Use pickems:// or https://pickems.app/ links the app can open (e.g. pickems://discover, pickems://league/<id>/week/<week>/pickems).\n" +
          "  Routes like pickems://home are rejected.",
      };
    }
    return { ok: true, title, body, deepLink: deepLinkRaw };
  }

  return { ok: true, title, body };
}

/** Mirrors iOS DeepLinkRouter.parse — rejects routes the app cannot open from a URL. */
export function isValidAnnouncementDeepLink(urlString) {
  let url;
  try {
    url = new URL(urlString.trim());
  } catch {
    return false;
  }

  if (url.protocol === "pickems:") {
    const host = (url.hostname ?? "").toLowerCase();
    if (host === "league") {
      return parseLeaguePath(url.pathname) !== null;
    }
    if (host === "l") {
      return parseSharedLeagueId(url.pathname) !== null;
    }
    return parseHost(host, url.searchParams) !== null;
  }

  const host = (url.hostname ?? "").toLowerCase();
  if (!UNIVERSAL_LINK_HOSTS.has(host)) {
    return false;
  }

  const path = url.pathname.replace(/^\/+|\/+$/g, "");
  if (parseSharedLeagueLink(path)) {
    return true;
  }
  const lower = path.toLowerCase();
  if (lower.startsWith("league/") || lower === "league") {
    return parseLeaguePath(path) !== null;
  }
  return parseHost(path, url.searchParams) !== null;
}

/**
 * @param {Array<{ fcmToken?: unknown }>} userRecords
 */
export function collectFcmTokens(userRecords) {
  const seen = new Set();
  /** @type {string[]} */
  const tokens = [];
  for (const record of userRecords) {
    const raw = record?.fcmToken;
    if (typeof raw !== "string") {
      continue;
    }
    const token = raw.trim();
    if (!token || seen.has(token)) {
      continue;
    }
    seen.add(token);
    tokens.push(token);
  }
  return tokens;
}

/**
 * @param {string[]} tokens
 * @param {number} [size]
 */
export function chunkTokens(tokens, size = MULTICAST_BATCH_SIZE) {
  if (size < 1) {
    throw new Error("chunk size must be positive");
  }
  /** @type {string[][]} */
  const chunks = [];
  for (let i = 0; i < tokens.length; i += size) {
    chunks.push(tokens.slice(i, i + size));
  }
  return chunks;
}

/**
 * @param {{ title: string; body: string; deepLink?: string }}
 */
export function buildBroadcastMulticastPayload({ title, body, deepLink }) {
  /** @type {Record<string, string>} */
  const data = { type: "announcement" };
  if (deepLink) {
    data.deepLink = deepLink;
  }
  return {
    notification: { title, body },
    data,
    apns: {
      headers: {
        "apns-push-type": "alert",
        "apns-priority": "10",
      },
      payload: {
        aps: {
          alert: { title, body },
          sound: "default",
        },
      },
    },
  };
}

/**
 * @param {Array<{ success?: boolean; error?: { code?: string } }>} responses
 */
export function summarizeMulticastResponses(responses) {
  let sent = 0;
  let failed = 0;
  let invalidToken = 0;
  for (const response of responses) {
    if (response.success) {
      sent += 1;
      continue;
    }
    failed += 1;
    const code = response.error?.code ?? "";
    if (
      code === "messaging/registration-token-not-registered" ||
      code === "messaging/invalid-registration-token"
    ) {
      invalidToken += 1;
    }
  }
  return { sent, failed, invalidToken };
}

function parseSharedLeagueLink(path) {
  const parts = splitPath(path);
  if (parts.length === 0) {
    return null;
  }
  const head = parts[0].toLowerCase();
  if (head !== "l" && head !== "league") {
    return null;
  }
  parts.shift();
  if (parts.length !== 1) {
    return null;
  }
  return parts[0] ? parts[0] : null;
}

function parseSharedLeagueId(rawPath) {
  const groupId = rawPath.replace(/^\/+|\/+$/g, "");
  return groupId ? groupId : null;
}

function parseLeaguePath(rawPath) {
  const parts = splitPath(rawPath);
  if (parts[0]?.toLowerCase() === "league") {
    parts.shift();
  }
  if (parts.length === 1) {
    return parts[0] ? parts[0] : null;
  }
  if (parts.length < 3 || parts[1].toLowerCase() !== "week") {
    return null;
  }
  const groupId = parts[0];
  const weekId = parts[2];
  if (!groupId || !weekId) {
    return null;
  }
  if (parts.length >= 4 && parts[3].toLowerCase() === "game") {
    if (parts.length >= 5 && parts[4]) {
      return { groupId, weekId, gameId: parts[4] };
    }
    return { groupId, weekId };
  }
  if (parts.length >= 4 && parts[3].toLowerCase() === "leaderboard") {
    return { groupId, weekId, leaderboard: true };
  }
  if (parts.length === 3 || (parts.length >= 4 && parts[3].toLowerCase() === "pickems")) {
    return { groupId, weekId };
  }
  return null;
}

/**
 * @param {string} path
 * @param {URLSearchParams} searchParams
 */
function parseHost(path, searchParams) {
  const groupId = searchParams.get("group") ?? undefined;
  switch (path.toLowerCase()) {
    case "join": {
      const code = searchParams.get("code");
      return code && code.trim() ? code : null;
    }
    case "picks":
    case "pickems":
      return groupId ?? true;
    case "selections":
    case "slate":
      return groupId ?? true;
    case "live":
      return groupId ?? true;
    case "groups":
    case "leagues":
      return groupId ?? true;
    case "discover":
      return true;
    default:
      return null;
  }
}

function splitPath(rawPath) {
  return rawPath
    .split("/")
    .filter((segment) => segment.length > 0)
    .map((segment) => {
      try {
        return decodeURIComponent(segment);
      } catch {
        return segment;
      }
    });
}