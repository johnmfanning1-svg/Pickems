import Foundation

/// Regular-season weeks that use custom labels and optional pick-all-eligible slate flow.
/// Derived from `weekNumber` + postseason flag — not from hardcoded `2026-W14` ids.
enum CFBRegularSeasonSpecialWeek {
    static let conferenceChampionshipWeekNumber = 14
    static let armyNavyWeekNumber = 15

    static func specialUserFacingName(weekNumber: Int, seasonType: Int) -> String? {
        guard seasonType == 2 else { return nil }
        switch weekNumber {
        case conferenceChampionshipWeekNumber:
            return "Conference Championships"
        case armyNavyWeekNumber:
            return "Army vs Navy"
        default:
            return nil
        }
    }

    static func isRegularSeasonWeek(_ week: WeekSummary) -> Bool {
        week.resolvedSeasonType == 2 && !CFBBowlSeason.isBowlWeek(week)
    }

    static func isConferenceChampionshipWeek(_ week: WeekSummary) -> Bool {
        isRegularSeasonWeek(week) && week.weekNumber == conferenceChampionshipWeekNumber
    }

    static func isArmyNavyWeek(_ week: WeekSummary) -> Bool {
        isRegularSeasonWeek(week) && week.weekNumber == armyNavyWeekNumber
    }

    static func offersPickAllEligibleSlate(_ week: WeekSummary) -> Bool {
        isConferenceChampionshipWeek(week) || isArmyNavyWeek(week)
    }

    /// Army vs Navy defaults to pick-all (one game). Conference week offers the choice.
    static func defaultsToPickAllEligibleSlate(_ week: WeekSummary) -> Bool {
        isArmyNavyWeek(week)
    }

    static func shouldAutoPickAllEligibleSlate(_ week: WeekSummary) -> Bool {
        defaultsToPickAllEligibleSlate(week)
            && week.status == .selection
            && week.pickAllEligibleSlate != true
    }

    static func pickAllEligibleSlateSource: String { "eligibleScoreboard" }
}