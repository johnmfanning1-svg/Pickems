import Foundation
import Testing
@testable import Pickems

struct CFBRegularSeasonSpecialWeekTests {
    private func week(number: Int) -> WeekSummary {
        WeekSummary(
            id: "2026-W\(number)",
            seasonYear: 2026,
            weekNumber: number,
            status: .selection,
            slateSize: 20,
            selectionMode: .member,
            selectionsPerMember: 3,
            lockedAt: nil,
            pickDeadline: nil,
            nominationCount: 0,
            selectionDeadline: nil,
            seasonType: 2
        )
    }

    @Test func specialDisplayNamesFromWeekNumber() {
        #expect(
            CFBRegularSeasonSpecialWeek.specialUserFacingName(weekNumber: 14, seasonType: 2)
                == "Conference Championships"
        )
        #expect(
            CFBRegularSeasonSpecialWeek.specialUserFacingName(weekNumber: 15, seasonType: 2)
                == "Army vs Navy"
        )
        #expect(CFBRegularSeasonSpecialWeek.specialUserFacingName(weekNumber: 7, seasonType: 2) == nil)
        #expect(CFBBowlSeason.userFacingWeekName(for: week(number: 14)) == "Conference Championships")
    }

    @Test func armyNavyDefaultsPickAllConferenceOffersChoice() {
        #expect(CFBRegularSeasonSpecialWeek.defaultsToPickAllEligibleSlate(week(number: 15)))
        #expect(!CFBRegularSeasonSpecialWeek.defaultsToPickAllEligibleSlate(week(number: 14)))
        #expect(CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week(number: 14)))
        #expect(CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week(number: 15)))
        #expect(!CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week(number: 7)))
    }

    @Test func pickAllSkipsSelectionsAfterOpen() {
        var army = week(number: 15)
        army.pickAllEligibleSlate = true
        army.status = .picking
        #expect(army.skipsSelection)
        army.status = .selection
        #expect(!army.skipsSelection)
    }
}