import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { resolveEspnTeamLogoUrl, type EspnEvent } from "./espn";
import { isEligibleEspnSelectionEvent } from "./shortSlate";
import { PICK_ALL_ELIGIBLE_SLATE_SOURCE } from "./regularSeasonSpecialWeek";

/** Lazy — `initializeApp()` runs in index.ts after this module is loaded. */
function db(): Firestore {
  return getFirestore();
}

function parseSpread(event: EspnEvent): { spread: number; spreadTeamId: string } | null {
  const competition = event.competitions?.[0];
  const home = competition?.competitors?.find((c) => c.homeAway === "home");
  const away = competition?.competitors?.find((c) => c.homeAway === "away");
  if (!home?.team?.id || !away?.team?.id) return null;
  const odds = competition?.odds?.[0];
  const spread = typeof odds?.spread === "number" && Number.isFinite(odds.spread) ? Math.abs(odds.spread) : 0;
  const homeFav = odds?.homeTeamOdds?.favorite === true;
  const awayFav = odds?.awayTeamOdds?.favorite === true;
  let spreadTeamId = home.team.id;
  if (awayFav) spreadTeamId = away.team.id;
  else if (!homeFav && typeof odds?.spread === "number" && odds.spread > 0) {
    spreadTeamId = away.team.id;
  }
  return { spread, spreadTeamId };
}

export function eligibleEspnEvents(events: readonly EspnEvent[], nowMs: number): EspnEvent[] {
  return events.filter((event) => isEligibleEspnSelectionEvent(event, nowMs));
}

/** Materialize every currently eligible ESPN game onto the week slate. Returns count written. */
export async function materializePickAllEligibleGames(
  groupId: string,
  weekId: string,
  events: readonly EspnEvent[],
  nowMs: number
): Promise<number> {
  const eligible = eligibleEspnEvents(events, nowMs);
  if (eligible.length === 0) return 0;
  const weekRef = db().collection("groups").doc(groupId).collection("weeks").doc(weekId);
  const weekSnap = await weekRef.get();
  const week = weekSnap.data() ?? {};
  if (week.pickAllEligibleSlate === false) return 0;

  const gamesRef = weekRef.collection("games");
  const existing = await gamesRef.get();
  const existingIds = new Set(existing.docs.map((doc) => doc.id));
  let written = 0;
  for (const event of eligible) {
    const id = typeof event.id === "string" ? event.id.trim() : "";
    if (!id || existingIds.has(id)) continue;
    const competition = event.competitions?.[0];
    const home = competition?.competitors?.find((c) => c.homeAway === "home");
    const away = competition?.competitors?.find((c) => c.homeAway === "away");
    if (!home?.team || !away?.team) continue;
    const kickoffMs =
      typeof event.date === "string" && event.date.trim()
        ? Date.parse(event.date)
        : Number.NaN;
    if (!Number.isFinite(kickoffMs) || kickoffMs <= nowMs) continue;
    const line = parseSpread(event) ?? { spread: 0, spreadTeamId: home.team.id };
    await gamesRef.doc(id).set({
      id,
      espnEventId: id,
      homeTeamId: home.team.id,
      homeTeamName: home.team.displayName ?? "",
      homeTeamAbbreviation: home.team.abbreviation ?? "",
      homeTeamLogoURL: resolveEspnTeamLogoUrl(home.team),
      awayTeamId: away.team.id,
      awayTeamName: away.team.displayName ?? "",
      awayTeamAbbreviation: away.team.abbreviation ?? "",
      awayTeamLogoURL: resolveEspnTeamLogoUrl(away.team),
      spread: line.spread,
      spreadTeamId: line.spreadTeamId,
      kickoff: Timestamp.fromMillis(kickoffMs),
      status: "scheduled",
      homeScore: null,
      awayScore: null,
      winnerTeamId: null,
    });
    existingIds.add(id);
    written += 1;
  }

  const weekPatch: Record<string, unknown> = {};
  if (written > 0) {
    const post = await gamesRef.get();
    weekPatch.nominationCount = post.size;
  }
  const needsFlags =
    week.pickAllEligibleSlate !== true || week.slateSource !== PICK_ALL_ELIGIBLE_SLATE_SOURCE;
  if (needsFlags && week.pickAllEligibleSlate !== false) {
    weekPatch.pickAllEligibleSlate = true;
    weekPatch.slateSource = PICK_ALL_ELIGIBLE_SLATE_SOURCE;
  }
  if (Object.keys(weekPatch).length > 0) {
    await weekRef.set(weekPatch, { merge: true });
  }
  return written;
}