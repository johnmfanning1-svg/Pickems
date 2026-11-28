import Foundation

/// Create-league wizard helpers (season format, D4 window, rules assembly).
enum CreateLeagueWizardSupport {
    /// D4: offer bowl-only from ~Nov 1 of the Pickems season year through Jan 25 of the following year.
    static func offersBowlSeasonOnly(at date: Date = Date()) -> Bool {
        let seasonYear = CFBSeasonCalendar.seasonYear(containing: date)
        guard
            let windowStart = easternStartOfDay(year: seasonYear, month: 11, day: 1),
            let windowEndExclusive = easternStartOfDay(year: seasonYear + 1, month: 1, day: 26)
        else { return false }
        return date >= windowStart && date < windowEndExclusive
    }

    static func stepCount(for seasonScope: SeasonScope) -> Int {
        seasonScope == .bowlSeasonOnly ? 2 : 3
    }

    static func reviewStepIndex(for seasonScope: SeasonScope) -> Int {
        stepCount(for: seasonScope) - 1
    }

    /// Maps a wizard step index to its kind for navigation and review checks.
    static func stepKind(seasonScope: SeasonScope, step: Int) -> StepKind {
        switch (seasonScope, step) {
        case (_, 0): return .name
        case (.fullSeason, 1): return .rules
        case (.fullSeason, 2): return .review
        case (.bowlSeasonOnly, 1): return .review
        default: return .name
        }
    }

    enum StepKind {
        case name
        case rules
        case review
    }

    /// Rules written on create. Bowl-only forces Mode B (`bowlSeasonOnly(base:)`).
    static func resolvedRules(seasonScope: SeasonScope, draft: GroupRules) -> GroupRules {
        if seasonScope == .bowlSeasonOnly {
            return GroupRules.bowlSeasonOnly(base: draft)
        }
        var rules = draft
        rules.seasonScope = .fullSeason
        rules.pickDeadline = .firstKickoff
        return rules
    }

    static func seasonScopeAnalyticsValue(_ scope: SeasonScope) -> String {
        scope.rawValue
    }

    private static func easternStartOfDay(year: Int, month: Int, day: Int) -> Date? {
        var eastern = Calendar(identifier: .gregorian)
        eastern.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return eastern.date(from: DateComponents(year: year, month: month, day: day))
    }
}

extension SeasonScope {
    var createOptionTitle: String {
        switch self {
        case .fullSeason: return "Full season"
        case .bowlSeasonOnly: return "Bowl season only"
        }
    }

    var createOptionDetail: String {
        switch self {
        case .fullSeason:
            return "Weekly college football through the regular season. Add Bowl Bonanza later in commissioner settings if you want."
        case .bowlSeasonOnly:
            return "Jump straight into Bowl Bonanza — every bowl game from the postseason catalog. Pickems still lock at the earliest kickoff unless you change lock mode later."
        }
    }

    var createBowlSlateLabel: String {
        CFBBowlSeason.userFacingBowlWeekName
    }

    var createBowlModeLabel: String {
        CFBBowlSeason.Mode.modeB.commissionerLabel
    }

    var createReviewSeasonLabel: String { createOptionTitle }
}