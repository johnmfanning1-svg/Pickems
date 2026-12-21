import Foundation

/// Client-side Mode B bowl catalog seed — keep pool + slate fields aligned with `bowlCatalogSync.ts`.
/// Team/metadata refresh on existing rows is server-owned (`syncBowlCatalogSlate`); clients may only
/// touch spread fields allowed by `commissionerGameUpdate` in `firestore.rules`.
enum BowlCatalogClientSeed {
    static let liveSpreadPatchKeys: Set<String> = ["liveSpread", "liveSpreadTeamId"]
    static let leagueSpreadPatchKeys: Set<String> = ["spread", "spreadTeamId"]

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

    /// `liveSpreadKeysOnly` in Firestore rules — null lines while teams are still TBD.
    static func liveSpreadRefreshPatch(existing: SlateGame, incoming: SlateGame) -> [String: Any] {
        var patch: [String: Any] = [:]
        if teamsPending(incoming) {
            if existing.liveSpread != nil || existing.liveSpreadTeamId != nil {
                patch[FirestoreField.liveSpread] = NSNull()
                patch[FirestoreField.liveSpreadTeamId] = NSNull()
            }
        } else if let live = SlateGameDecoding.liveSpreadUpdate(existing: existing, espn: incoming) {
            patch[FirestoreField.liveSpread] = live.liveSpread
            patch[FirestoreField.liveSpreadTeamId] = live.liveSpreadTeamId
        }
        return patch
    }

    /// `leagueSpreadKeysOnly` when spread is still editable. Fills only unset lines; never overwrites commissioner values.
    static func leagueSpreadRefreshPatch(
        existing: SlateGame,
        incoming: SlateGame,
        spreadLocked: Bool,
        storedSpreadTeamId: Any?
    ) -> [String: Any] {
        guard !spreadLocked, !teamsPending(incoming),
              let repair = SlateGameDecoding.spreadRepair(
                  existing: existing,
                  espn: incoming,
                  spreadLocked: spreadLocked,
                  storedSpreadTeamId: storedSpreadTeamId
              ) else { return [:] }
        return [
            FirestoreField.spread: repair.spread,
            FirestoreField.spreadTeamId: repair.spreadTeamId,
        ]
    }

    private static func playoffInfo(for game: ESPNGame, playoffEventIds: Set<String>) -> CFBBowlPlayoff.Info {
        CFBBowlPlayoff.playoffInfo(
            eventNote: game.competitionEventNote,
            espnEventId: game.espnEventId,
            playoffEventIds: playoffEventIds
        )
    }
}