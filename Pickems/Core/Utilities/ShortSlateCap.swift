import Foundation

/// Conference short weeks (e.g. 2026 W14/W15): cap effective slate at eligible FBS
/// games without rewriting stored `week.slateSize` in Firestore.
enum ShortSlateCap {
    static func isPlaceholderTeamId(_ teamId: String) -> Bool {
        let trimmed = teamId.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "-1" || trimmed == "-2"
    }

    static func isNamedTeam(id: String, name: String) -> Bool {
        guard !isPlaceholderTeamId(id) else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.caseInsensitiveCompare("TBD") != .orderedSame
    }

    static func hasBothTeamsNamed(
        homeTeamId: String,
        homeTeamName: String,
        awayTeamId: String,
        awayTeamName: String
    ) -> Bool {
        isNamedTeam(id: homeTeamId, name: homeTeamName)
            && isNamedTeam(id: awayTeamId, name: awayTeamName)
    }

    static func isEligibleSelectionGame(_ game: ESPNGame, now: Date = Date()) -> Bool {
        guard hasBothTeamsNamed(
            homeTeamId: game.homeTeamId,
            homeTeamName: game.homeTeamName,
            awayTeamId: game.awayTeamId,
            awayTeamName: game.awayTeamName
        ) else { return false }
        guard ScheduledGameEligibility.isUpcoming(status: game.status, statusLabel: game.statusLabel) else {
            return false
        }
        return !SelectionKickoffGate.hasKickedOff(game, now: now)
    }

    static func eligibleGameCount(from games: [ESPNGame], now: Date = Date()) -> Int {
        games.filter { isEligibleSelectionGame($0, now: now) }.count
    }

    static func cappedSlateSize(configured: Int, eligibleGameCount: Int) -> Int {
        let base = max(configured, 1)
        guard eligibleGameCount > 0 else { return base }
        return min(base, eligibleGameCount)
    }

    static func isShortSlateCapActive(configured: Int, eligibleGameCount: Int?) -> Bool {
        let base = max(configured, 1)
        guard let eligible = eligibleGameCount, eligible > 0 else { return false }
        return cappedSlateSize(configured: base, eligibleGameCount: eligible) < base
    }

    /// When the capped slate cannot fit every member at full quota, lower the
    /// per-member requirement for completion and progress UI.
    static func scaledSelectionsPerMember(
        selectionsPerMember: Int,
        cappedSlate: Int,
        memberCount: Int
    ) -> Int {
        let per = max(selectionsPerMember, 1)
        let members = max(memberCount, 1)
        let slate = max(cappedSlate, 1)
        let ceiling = max(1, slate / members)
        return min(per, ceiling)
    }

    /// Keep in sync with `teamsPendingFromSides` in `firebase/functions/src/bowlCatalogSync.ts`.
    static func teamsPendingFromSides(
        homeTeamId: String,
        homeTeamName: String,
        awayTeamId: String,
        awayTeamName: String
    ) -> Bool {
        !hasBothTeamsNamed(
            homeTeamId: homeTeamId,
            homeTeamName: homeTeamName,
            awayTeamId: awayTeamId,
            awayTeamName: awayTeamName
        )
    }

    static func bothTeamsNamed(game: SlateGame) -> Bool {
        hasBothTeamsNamed(
            homeTeamId: game.homeTeamId,
            homeTeamName: game.homeTeamName,
            awayTeamId: game.awayTeamId,
            awayTeamName: game.awayTeamName
        )
    }

    static func bothTeamsNamed(nomination: Nomination) -> Bool {
        hasBothTeamsNamed(
            homeTeamId: nomination.homeTeamId ?? "",
            homeTeamName: nomination.homeTeamName,
            awayTeamId: nomination.awayTeamId ?? "",
            awayTeamName: nomination.awayTeamName
        )
    }

    /// During Selections, hide TBD placeholders until ESPN names both teams.
    static func visibleNominationsForSelections(_ nominations: [Nomination]) -> [Nomination] {
        nominations.filter(bothTeamsNamed)
    }

    static func visibleSlateGamesForSelections(_ games: [SlateGame]) -> [SlateGame] {
        games.filter(bothTeamsNamed)
    }
}