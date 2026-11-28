import Foundation

/// Commissioner Settings season-format copy and rules normalization.
enum CommissionerSeasonFormatSupport {
    static func hubBowlSeasonSummary(rules: GroupRules) -> String {
        if rules.isBowlSeasonOnly {
            return "\(SeasonScope.bowlSeasonOnly.commissionerSummaryLabel) · \(CFBBowlSeason.Mode.modeB.commissionerLabel)"
        }
        let settings = rules.effectiveBowlSeason
        guard settings.isConfigured else { return "Off" }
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
        var bowl = normalized.bowlSeason ?? .modeBEveryBowlGame
        bowl.countsTowardSeasonStandings = rules.bowlSeason?.countsTowardSeasonStandings
            ?? rules.effectiveBowlSeason.countsTowardSeasonStandings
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