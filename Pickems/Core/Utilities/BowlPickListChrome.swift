import Foundation

/// Bowl Bonanza pick-list chrome: kickoff day sections and live side tallies on `PicksView`.
enum BowlPickListChrome {
    struct KickoffDaySection: Equatable, Identifiable {
        var id: String { dayKey }
        let dayKey: String
        let title: String
        let games: [SlateGame]
    }

    struct LiveSideTally: Equatable {
        let awayAbbreviation: String
        let homeAbbreviation: String
        let awayCount: Int
        let homeCount: Int

        var total: Int { awayCount + homeCount }

        var line: String {
            "\(awayAbbreviation) \(awayCount) · \(homeAbbreviation) \(homeCount)"
        }
    }

    static var easternTimeZone: TimeZone {
        TimeZone(identifier: "America/New_York") ?? .current
    }

    static func easternCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = easternTimeZone
        return calendar
    }

    // MARK: - Eligibility

    static func showsPickListChrome(week: WeekSummary, rules: GroupRules) -> Bool {
        guard CFBBowlSeason.isBowlWeek(week) else { return false }
        return rules.effectiveBowlSeason.isConfigured || rules.isBowlSeasonOnly
    }

    // MARK: - Kickoff day headers

    static func kickoffDaySections(
        games: [SlateGame],
        calendar: Calendar = easternCalendar()
    ) -> [KickoffDaySection] {
        guard !games.isEmpty else { return [] }
        let sorted = games.sorted { $0.kickoff < $1.kickoff }
        var sections: [KickoffDaySection] = []
        var currentKey: String?
        var bucket: [SlateGame] = []

        func flush() {
            guard let key = currentKey, !bucket.isEmpty else { return }
            let title = dayHeaderTitle(for: bucket[0].kickoff, calendar: calendar)
            sections.append(KickoffDaySection(dayKey: key, title: title, games: bucket))
            bucket = []
        }

        for game in sorted {
            let key = easternDayKey(for: game.kickoff, calendar: calendar)
            if currentKey != key {
                flush()
                currentKey = key
            }
            bucket.append(game)
        }
        flush()
        return sections
    }

    static func easternDayKey(for kickoff: Date, calendar: Calendar = easternCalendar()) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: kickoff)
        let y = parts.year ?? 0
        let m = parts.month ?? 0
        let d = parts.day ?? 0
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    static func dayHeaderTitle(for kickoff: Date, calendar: Calendar = easternCalendar()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        return formatter.string(from: kickoff)
    }

    // MARK: - Live tallies

    static func shouldShowLiveTally(
        game: SlateGame,
        week: WeekSummary,
        revealed: RevealedGamePicks?,
        now: Date = Date()
    ) -> Bool {
        guard WeekTransition.isGameLocked(game, week: week, now: now)
            || revealed != nil
            || WeekTransition.pickemsAreFullyPublic(week, now: now) else {
            return false
        }
        return liveSideTally(
            game: game,
            revealed: revealed,
            allPicks: [],
            week: week,
            now: now
        ) != nil
    }

    static func liveSideTally(
        game: SlateGame,
        revealed: RevealedGamePicks?,
        allPicks: [UserPick],
        week: WeekSummary,
        now: Date = Date()
    ) -> LiveSideTally? {
        guard shouldExposeTallies(game: game, week: week, revealed: revealed, now: now) else {
            return nil
        }

        var teamCounts: [String: Int] = [:]
        if let revealed, !revealed.picks.isEmpty {
            for teamId in revealed.picks.values {
                teamCounts[teamId, default: 0] += 1
            }
        } else if WeekTransition.pickemsAreFullyPublic(week, now: now) {
            for pick in allPicks {
                guard let teamId = pick.picks[game.id] else { continue }
                teamCounts[teamId, default: 0] += 1
            }
        } else {
            return nil
        }

        let away = teamCounts[game.awayTeamId, default: 0]
        let home = teamCounts[game.homeTeamId, default: 0]
        guard away + home > 0 else { return nil }

        let awayAbbrev = abbrev(game.awayTeamAbbreviation, fallback: game.awayTeamName)
        let homeAbbrev = abbrev(game.homeTeamAbbreviation, fallback: game.homeTeamName)
        return LiveSideTally(
            awayAbbreviation: awayAbbrev,
            homeAbbreviation: homeAbbrev,
            awayCount: away,
            homeCount: home
        )
    }

    static func accessibilityLabel(for tally: LiveSideTally) -> String {
        "League picks: \(tally.awayAbbreviation) \(tally.awayCount), \(tally.homeAbbreviation) \(tally.homeCount)"
    }

    private static func shouldExposeTallies(
        game: SlateGame,
        week: WeekSummary,
        revealed: RevealedGamePicks?,
        now: Date
    ) -> Bool {
        if revealed != nil { return true }
        if WeekTransition.pickemsAreFullyPublic(week, now: now) { return true }
        return WeekTransition.isGameLocked(game, week: week, now: now)
    }

    private static func abbrev(_ value: String?, fallback: String) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { return trimmed }
        let name = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "TBD" : String(name.prefix(4)).uppercased()
    }
}