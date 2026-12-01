import Foundation

/// Commissioner Settings season-format copy and rules normalization.
enum CommissionerSeasonFormatSupport {
    enum SeasonScopeSwitchGate: Equatable {
        case allowed
        case requiresConfirmation
        case blockedBecauseBowlContestStarted
    }

    static let seasonScopeSwitchConfirmTitle = "Switch to bowl season only?"
    static let seasonScopeSwitchConfirmMessage =
        "This can't be undone. Members will only see bowl-season weeks and Bowl Bonanza pickems — not the regular-season week list."

    static let bowlContestStartedFooter =
        "Bowl pickems have already started. Season format can't be switched to bowl season only."

    /// True when any bowl contest week (BOWL1, BOWL2, or bowl-only `YEAR-BOWL`) is picking, locked, or scored.
    static func bowlContestHasStarted(in weeks: [WeekSummary]) -> Bool {
        weeks.contains { week in
            guard isBowlContestWeek(week) else { return false }
            switch week.status {
            case .picking, .locked, .scored:
                return true
            case .selection:
                return false
            }
        }
    }

    static func seasonScopeSwitchGate(
        live: SeasonScope,
        draft: SeasonScope,
        weeks: [WeekSummary]
    ) -> SeasonScopeSwitchGate {
        guard live != draft else { return .allowed }
        guard live == .fullSeason, draft == .bowlSeasonOnly else { return .allowed }
        if bowlContestHasStarted(in: weeks) {
            return .blockedBecauseBowlContestStarted
        }
        return .requiresConfirmation
    }

    private static func isBowlContestWeek(_ week: WeekSummary) -> Bool {
        guard let slot = CFBBowlSeason.slot(for: week) else { return false }
        switch slot {
        case .bowl1, .bowl2, .bowlAll:
            return true
        }
    }
    static func hubBowlSeasonSummary(rules: GroupRules) -> String {
        if rules.isBowlSeasonOnly {
            return "\(SeasonScope.bowlSeasonOnly.commissionerSummaryLabel) · \(CFBBowlSeason.Mode.modeB.commissionerLabel)"
        }
        let settings = rules.effectiveBowlSeason
        guard settings.isConfigured else { return "Off" }
        if let poolLine = CommissionerBowlPoolSupport.hubPoolFragment(settings: settings) {
            return "\(CFBBowlSeason.userFacingBowlWeekName) · \(poolLine)"
        }
        let mode = settings.mode.commissionerLabel
        if settings.mode == .modeA, settings.includesSecondWeek {
            return "\(mode) · \(CFBBowlSeason.userFacingBowl2WeekName)"
        }
        return mode
    }

    /// Ensures bowl-only leagues always write Mode B bowl settings with `seasonScope` intact.
    static func normalizedRulesForSave(_ rules: GroupRules) -> GroupRules {
        guard rules.isBowlSeasonOnly else { return rules }
        var normalized = GroupRules.bowlSeasonOnly(base: rules)
        var bowl = rules.bowlSeason ?? .modeBEveryBowlGame
        bowl.mode = .modeB
        bowl.isEnabled = true
        bowl.countsTowardSeasonStandings = rules.bowlSeason?.countsTowardSeasonStandings
            ?? rules.effectiveBowlSeason.countsTowardSeasonStandings
        bowl = CommissionerBowlPoolSupport.bowlSeasonForRulesWrite(bowl)
        normalized.bowlSeason = bowl
        return normalized
    }

    /// Rules after commissioner changes season format (D4 window only).
    static func rulesApplyingSeasonScopeChange(
        from baseline: SeasonScope,
        to draft: SeasonScope,
        draftRules: GroupRules
    ) -> GroupRules {
        guard baseline != draft else { return draftRules }
        switch draft {
        case .bowlSeasonOnly:
            return GroupRules.bowlSeasonOnly(base: draftRules)
        case .fullSeason:
            var rules = draftRules
            rules.seasonScope = .fullSeason
            return rules
        }
    }
}

extension SeasonScope {
    var commissionerSummaryLabel: String { createOptionTitle }

    var commissionerReadOnlyDetail: String {
        switch self {
        case .fullSeason:
            return "Weekly college football through the regular season. Turn on Bowl Bonanza under Bowl Season when you are ready for bowls."
        case .bowlSeasonOnly:
            return "This league started at Bowl Bonanza with every bowl game. Season format cannot be changed after creation."
        }
    }
}