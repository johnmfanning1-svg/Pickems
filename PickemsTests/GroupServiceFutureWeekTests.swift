import Foundation
import Testing
@testable import Pickems

struct GroupServiceFutureWeekTests {
    @Test func isFutureWeekUsesActiveWeekSeasonYearForRank() {
        let activeId = "2026-BOWL"
        let futureSeasonWeek = WeekSummary(
            id: "2027-W0",
            seasonYear: 2027,
            weekNumber: 0,
            status: .selection,
            slateSize: 12,
            selectionMode: .commissioner,
            selectionsPerMember: 3,
            nominationCount: 0
        )
        #expect(GroupService.isFutureWeek(futureSeasonWeek, comparedToActiveWeekId: activeId))
        let priorSeasonWeek = WeekSummary(
            id: "2026-W14",
            seasonYear: 2026,
            weekNumber: 14,
            status: .scored,
            slateSize: 12,
            selectionMode: .commissioner,
            selectionsPerMember: 3,
            nominationCount: 0
        )
        #expect(!GroupService.isFutureWeek(priorSeasonWeek, comparedToActiveWeekId: activeId))
    }
}