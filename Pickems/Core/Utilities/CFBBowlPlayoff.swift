import Foundation

/// CFP + bowl pool helpers — keep in sync with `firebase/functions/src/bowlWeek.ts` and `espn.ts`.
enum CFBBowlPlayoff {
    enum Round: String, Equatable {
        case firstRound
        case quarterfinal
        case semifinal
        case championship
    }

    enum PlayoffInclusion: String, Codable, CaseIterable, Equatable, Hashable {
        case all
        case none

        var commissionerLabel: String {
            switch self {
            case .all: return "All playoff games"
            case .none: return "No playoff games"
            }
        }
    }

    struct PoolRules: Codable, Equatable {
        var nonPlayoffEventIds: [String]
        var playoffInclusion: PlayoffInclusion

        init(nonPlayoffEventIds: [String] = [], playoffInclusion: PlayoffInclusion = .all) {
            self.nonPlayoffEventIds = nonPlayoffEventIds
            self.playoffInclusion = playoffInclusion
        }
    }

  struct ResolvedPool: Equatable {
        var nonPlayoffEventIds: [String]
        var playoffInclusion: PlayoffInclusion
    }

    struct Info: Equatable {
        let isPlayoff: Bool
        let playoffRound: Round?
        let eventNote: String?
    }

    /// Primary postseason headline (bowl title or CFP round).
    static func competitionEventNote(from headlines: [String]) -> String? {
        for raw in headlines {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    static func competitionEventNote(headline: String?) -> String? {
        guard let headline else { return nil }
        let trimmed = headline.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func playoffRound(from headline: String?) -> Round? {
        guard let headline else { return nil }
        let lower = headline.lowercased()
        if lower.contains("national championship") { return .championship }
        if lower.contains("semifinal") { return .semifinal }
        if lower.contains("quarterfinal") { return .quarterfinal }
        if lower.contains("first round") { return .firstRound }
        return nil
    }

    static func playoffInfo(
        eventNote: String?,
        espnEventId: String,
        playoffEventIds: Set<String> = []
    ) -> Info {
        let headlinePlayoff =
            eventNote?.lowercased().contains("college football playoff") == true
        let idPlayoff = playoffEventIds.contains(espnEventId)
        let isPlayoff = headlinePlayoff || idPlayoff
        return Info(
            isPlayoff: isPlayoff,
            playoffRound: isPlayoff ? playoffRound(from: eventNote) : nil,
            eventNote: eventNote
        )
    }

    /// Match `resolveBowlPool` in `bowlWeek.ts`: drop empty ids, dedupe keeping first-seen order.
    static func normalizedNonPlayoffEventIds(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for id in ids {
            if id.isEmpty { continue }
            if seen.insert(id).inserted {
                out.append(id)
            }
        }
        return out
    }

    static func resolveBowlPool(settings: CFBBowlSeason.Settings) -> ResolvedPool? {
        guard settings.bowlPoolEnabled, let pool = settings.pool else { return nil }
        let ids = normalizedNonPlayoffEventIds(pool.nonPlayoffEventIds)
        return ResolvedPool(nonPlayoffEventIds: ids, playoffInclusion: pool.playoffInclusion)
    }

    static func resolveBowlPool(rules: GroupRules) -> ResolvedPool? {
        resolveBowlPool(settings: rules.effectiveBowlSeason)
    }

    static func eventInBowlPool(
        espnEventId: String,
        playoffInfo info: Info,
        pool: ResolvedPool?
    ) -> Bool {
        guard let pool else { return true }
        if info.isPlayoff { return pool.playoffInclusion == .all }
        return pool.nonPlayoffEventIds.contains(espnEventId)
    }
}