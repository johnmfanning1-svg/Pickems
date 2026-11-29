import Foundation

/// Client-side Mode B bowl catalog seed — keep pool + slate fields aligned with `bowlCatalogSync.ts`.
enum BowlCatalogClientSeed {
    static func playoffEventIds(fromWeek999 games: [ESPNGame]) -> Set<String> {
        Set(games.map(\.espnEventId))
    }

    static func filteredCatalogGames(
        games: [ESPNGame],
        rules: GroupRules,
        playoffEventIds: Set<String>
    ) -> [ESPNGame] {
        guard let pool = CFBBowlPlayoff.resolveBowlPool(rules: rules) else {
            return games
        }
        return games.filter { game in
            let info = playoffInfo(for: game, playoffEventIds: playoffEventIds)
            return CFBBowlPlayoff.eventInBowlPool(
                espnEventId: game.espnEventId,
                playoffInfo: info,
                pool: pool
            )
        }
    }

    static func slateGame(from game: ESPNGame, playoffEventIds: Set<String>) -> SlateGame? {
        let info = playoffInfo(for: game, playoffEventIds: playoffEventIds)
        let pending = ShortSlateCap.teamsPendingFromSides(
            homeTeamId: game.homeTeamId,
            homeTeamName: game.homeTeamName,
            awayTeamId: game.awayTeamId,
            awayTeamName: game.awayTeamName
        )
        var slate = game.toSlateGame()
        slate.teamsPending = pending
        slate.isPlayoff = info.isPlayoff
        slate.playoffRound = info.playoffRound?.rawValue
        slate.eventNote = info.eventNote
        if pending {
            slate.liveSpread = nil
            slate.liveSpreadTeamId = nil
        }
        return slate
    }

    static func teamsPending(_ game: SlateGame) -> Bool {
        if game.teamsPending == true { return true }
        return ShortSlateCap.teamsPendingFromSides(
            homeTeamId: game.homeTeamId,
            homeTeamName: game.homeTeamName,
            awayTeamId: game.awayTeamId,
            awayTeamName: game.awayTeamName
        )
    }

  /// Firestore merge fields when refreshing an open catalog row (TBD→real, lines, metadata).
    static func refreshPatch(
        existing: SlateGame,
        incoming: SlateGame,
        spreadLocked: Bool
    ) -> [String: Any] {
        var patch: [String: Any] = [:]
        if existing.homeTeamId != incoming.homeTeamId { patch["homeTeamId"] = incoming.homeTeamId }
        if existing.homeTeamName != incoming.homeTeamName { patch["homeTeamName"] = incoming.homeTeamName }
        if existing.homeTeamAbbreviation != incoming.homeTeamAbbreviation {
            patch["homeTeamAbbreviation"] = incoming.homeTeamAbbreviation
        }
        if existing.homeTeamLogoURL != incoming.homeTeamLogoURL {
            patch["homeTeamLogoURL"] = incoming.homeTeamLogoURL as Any
        }
        if existing.awayTeamId != incoming.awayTeamId { patch["awayTeamId"] = incoming.awayTeamId }
        if existing.awayTeamName != incoming.awayTeamName { patch["awayTeamName"] = incoming.awayTeamName }
        if existing.awayTeamAbbreviation != incoming.awayTeamAbbreviation {
            patch["awayTeamAbbreviation"] = incoming.awayTeamAbbreviation
        }
        if existing.awayTeamLogoURL != incoming.awayTeamLogoURL {
            patch["awayTeamLogoURL"] = incoming.awayTeamLogoURL as Any
        }
        if existing.teamsPending != incoming.teamsPending {
            patch["teamsPending"] = incoming.teamsPending as Any
        }
        if existing.isPlayoff != incoming.isPlayoff { patch["isPlayoff"] = incoming.isPlayoff as Any }
        if existing.playoffRound != incoming.playoffRound {
            patch["playoffRound"] = incoming.playoffRound as Any
        }
        if existing.eventNote != incoming.eventNote { patch["eventNote"] = incoming.eventNote as Any }
        if !spreadLocked, !teamsPending(incoming),
           let repair = SlateGameDecoding.spreadRepair(existing: existing, espn: incoming, spreadLocked: spreadLocked) {
            patch[FirestoreField.spread] = repair.spread
            patch[FirestoreField.spreadTeamId] = repair.spreadTeamId
        }
        if teamsPending(incoming) {
            patch[FirestoreField.liveSpread] = NSNull()
            patch[FirestoreField.liveSpreadTeamId] = NSNull()
        } else if let live = SlateGameDecoding.liveSpreadUpdate(existing: existing, espn: incoming) {
            patch[FirestoreField.liveSpread] = live.liveSpread
            patch[FirestoreField.liveSpreadTeamId] = live.liveSpreadTeamId
        }
        return patch
    }

    private static func playoffInfo(for game: ESPNGame, playoffEventIds: Set<String>) -> CFBBowlPlayoff.Info {
        CFBBowlPlayoff.playoffInfo(
            eventNote: game.competitionEventNote,
            espnEventId: game.espnEventId,
            playoffEventIds: playoffEventIds
        )
    }
}