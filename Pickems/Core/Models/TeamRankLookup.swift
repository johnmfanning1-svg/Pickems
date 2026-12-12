import Foundation

/// Week-scoped map of ESPN team id → curated Top 25 rank (1...25).
/// Built from the scoreboard; not persisted to Firestore.
struct TeamRankLookup: Equatable, Sendable {
    private let ranksByTeamId: [String: Int]

    static let empty = TeamRankLookup(ranksByTeamId: [:])

    init(ranksByTeamId: [String: Int] = [:]) {
        self.ranksByTeamId = ranksByTeamId.filter { id, _ in
            !ShortSlateCap.isPlaceholderTeamId(id)
        }
    }

    init(games: [ESPNGame]) {
        var map: [String: Int] = [:]
        for game in games {
            if let rank = Self.rankIfEligible(
                teamId: game.homeTeamId,
                teamName: game.homeTeamName,
                curatedRank: game.homeCuratedRank
            ) {
                map[game.homeTeamId] = rank
            }
            if let rank = Self.rankIfEligible(
                teamId: game.awayTeamId,
                teamName: game.awayTeamName,
                curatedRank: game.awayCuratedRank
            ) {
                map[game.awayTeamId] = rank
            }
        }
        self.ranksByTeamId = map
    }

    init(cards: [ESPNLiveGameCard]) {
        var map: [String: Int] = [:]
        for card in cards {
            if let id = card.homeTeamId,
               let rank = Self.rankIfEligible(
                   teamId: id,
                   teamName: card.homeTeamName,
                   curatedRank: card.homeCuratedRank
               ) {
                map[id] = rank
            }
            if let id = card.awayTeamId,
               let rank = Self.rankIfEligible(
                   teamId: id,
                   teamName: card.awayTeamName,
                   curatedRank: card.awayCuratedRank
               ) {
                map[id] = rank
            }
        }
        self.ranksByTeamId = map
    }

    /// Curated Top-25 rank for UI and lookup storage; nil for TBD / ESPN placeholder opponents (-1, -2).
    static func rankIfEligible(teamId: String, teamName: String, curatedRank: Int?) -> Int? {
        guard ShortSlateCap.isNamedTeam(id: teamId, name: teamName) else { return nil }
        return TeamDisplay.top25Rank(curatedRank)
    }

    /// Prefer the better (lower) rank if the same team appears twice.
    func merging(_ other: TeamRankLookup) -> TeamRankLookup {
        var merged = ranksByTeamId
        for (teamId, rank) in other.ranksByTeamId where !ShortSlateCap.isPlaceholderTeamId(teamId) {
            if let existing = merged[teamId] {
                merged[teamId] = min(existing, rank)
            } else {
                merged[teamId] = rank
            }
        }
        return TeamRankLookup(ranksByTeamId: merged)
    }

    func rank(for teamId: String) -> Int? {
        guard !ShortSlateCap.isPlaceholderTeamId(teamId) else { return nil }
        return ranksByTeamId[teamId]
    }

    var isEmpty: Bool { ranksByTeamId.isEmpty }
}

enum TeamDisplay {
    /// ESPN curated poll rank shown on logos and labels. `nil` when unranked.
    static func top25Rank(_ rank: Int?) -> Int? {
        guard let rank, (1...25).contains(rank) else { return nil }
        return rank
    }

    /// ESPN scores-list rank beside a logo (`14`). No `#`; `nil` when unranked.
    static func logoRankText(_ rank: Int?) -> String? {
        top25Rank(rank).map(String.init)
    }

    /// Ranked abbreviation for text-only surfaces (`#5 ALA`). Unranked stays plain.
    static func rankedLabel(abbreviation: String, rank: Int?) -> String {
        guard let rank = top25Rank(rank) else { return abbreviation }
        return "#\(rank) \(abbreviation)"
    }

    enum FavoredSide: Equatable {
        case away
        case home
    }

    /// Matchup line with ranks only on ranked sides.
    /// When `favoredSide` is set, that team's abbreviation gets a trailing `*`.
    static func matchupLabel(
        awayAbbreviation: String,
        awayRank: Int?,
        homeAbbreviation: String,
        homeRank: Int?,
        separator: String = "@",
        favoredSide: FavoredSide? = nil
    ) -> String {
        let away = marked(
            rankedLabel(abbreviation: awayAbbreviation, rank: awayRank),
            favored: favoredSide == .away
        )
        let home = marked(
            rankedLabel(abbreviation: homeAbbreviation, rank: homeRank),
            favored: favoredSide == .home
        )
        return "\(away) \(separator) \(home)"
    }

    private static func marked(_ label: String, favored: Bool) -> String {
        favored ? "\(label)*" : label
    }

    /// ESPN `logo` href when present; otherwise the NCAA CDN URL for a positive numeric team id.
    /// Keep in sync with `resolveEspnTeamLogoUrl` in `firebase/functions/src/espn.ts`.
    static func resolvedEspnTeamLogoURL(logoURL: String?, teamId: String?) -> String? {
        if let logoURL, !logoURL.isEmpty {
            return logoURL
        }
        guard let raw = teamId?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        guard let value = Int(raw), value > 0 else {
            return nil
        }
        return "https://a.espncdn.com/i/teamlogos/ncaa/500/\(raw).png"
    }
}
