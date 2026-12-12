import Foundation
import Testing
@testable import Pickems

struct PicksDisplayedWeekTests {
    @Test func selectionsKeepsPinnedFutureWeek() {
        let week0 = week(id: "2026-W0", number: 0)
        let week1 = week(id: "2026-W1", number: 1)
        let shown = PicksDisplayedWeek.resolve(
            current: week1,
            hideFuture: false,
            available: [week0, week1],
            activeWeekId: "2026-W0",
            isFuture: { $0.weekNumber > 0 }
        )
        #expect(shown?.id == "2026-W1")
    }

    @Test func pickemsSubstitutesActiveWeekForFuturePin() {
        let week0 = week(id: "2026-W0", number: 0)
        let week1 = week(id: "2026-W1", number: 1)
        let shown = PicksDisplayedWeek.resolve(
            current: week1,
            hideFuture: true,
            available: [week0, week1],
            activeWeekId: "2026-W0",
            isFuture: { $0.weekNumber > 0 }
        )
        #expect(shown?.id == "2026-W0")
    }

    @Test func pickemsFallsBackToLastNonFutureWhenActiveMissing() {
        let week0 = week(id: "2026-W0", number: 0)
        let week1 = week(id: "2026-W1", number: 1)
        let shown = PicksDisplayedWeek.resolve(
            current: week1,
            hideFuture: true,
            available: [week0, week1],
            activeWeekId: nil,
            isFuture: { $0.weekNumber > 0 }
        )
        #expect(shown?.id == "2026-W0")
    }

    @Test func pickemsKeepsFutureBowlWeekWhenPicking() {
        let w15 = week(id: "2026-W15", number: 15, status: .picking)
        let bowl = bowlWeek(id: "2026-BOWL", status: .picking)
        let shown = PicksDisplayedWeek.resolve(
            current: bowl,
            hideFuture: true,
            available: [w15, bowl],
            activeWeekId: "2026-W15",
            isFuture: {
                PicksDisplayedWeek.isHiddenOnPickems(week: $0, isFuture: $0.id != "2026-W15")
            }
        )
        #expect(shown?.id == "2026-BOWL")
    }

    @Test func isHiddenOnPickemsHidesFutureRegularAndSelectionBowl() {
        let futureRegular = week(id: "2026-W16", number: 16)
        let futureBowlSelection = bowlWeek(status: .selection)
        let futureBowlPicking = bowlWeek(status: .picking)
        #expect(PicksDisplayedWeek.isHiddenOnPickems(week: futureRegular, isFuture: true))
        #expect(PicksDisplayedWeek.isHiddenOnPickems(week: futureBowlSelection, isFuture: true))
        #expect(!PicksDisplayedWeek.isHiddenOnPickems(week: futureBowlPicking, isFuture: true))
        #expect(!PicksDisplayedWeek.isHiddenOnPickems(week: futureRegular, isFuture: false))
    }

    @Test func selectionsSkipMessageForOpenBowlWeek() {
        let open = bowlWeek(status: .picking)
        let message = PicksDisplayedWeek.selectionsSkipSelectionMessage(for: open)
        #expect(message.localizedCaseInsensitiveContains("Bowl Bonanza"))
        #expect(message.localizedCaseInsensitiveContains("Head to Pickems"))
        for forbidden in ["ESPN", "Bowl Mania", "BowlMania", "CFP"] {
            #expect(!message.localizedCaseInsensitiveContains(forbidden))
        }
    }

    @Test func selectionsSkipMessageForBowlStillInSelection() {
        let selecting = bowlWeek(status: .selection)
        let message = PicksDisplayedWeek.selectionsSkipSelectionMessage(for: selecting)
        #expect(message.localizedCaseInsensitiveContains("commissioner slate"))
        #expect(message.localizedCaseInsensitiveContains("once the slate is ready"))
    }

    @Test func canCarryOpenBowlToPickemsNotSelectionPlaceholder() {
        let open = bowlWeek(status: .picking)
        let selecting = bowlWeek(status: .selection)
        #expect(
            PicksDisplayedWeek.canCarryWeekFromSelectionsToPickems(week: open, isFuture: true)
        )
        #expect(
            !PicksDisplayedWeek.canCarryWeekFromSelectionsToPickems(week: selecting, isFuture: true)
        )
    }

    @Test func selectionsSkipBowlInSelectionUsesComingSoonEmptyState() {
        let selecting = bowlWeek(status: .selection)
        #expect(PicksDisplayedWeek.selectionsSkipSelectionTitle(for: selecting) == "Bowl Bonanza slate coming soon")
        #expect(PicksDisplayedWeek.selectionsSkipSelectionIcon(for: selecting) == "hourglass")
        #expect(!PicksDisplayedWeek.showsMakePickemsFromSelectionsSkip(week: selecting, isFuture: true))
    }

    @Test func selectionsSkipOpenBowlStillOffersMakePickems() {
        let open = bowlWeek(status: .picking)
        #expect(PicksDisplayedWeek.selectionsSkipSelectionTitle(for: open) == "Slate is set")
        #expect(PicksDisplayedWeek.showsMakePickemsFromSelectionsSkip(week: open, isFuture: true))
    }

    private func bowlWeek(id: String = "2026-BOWL", status: WeekStatus = .picking) -> WeekSummary {
        WeekSummary(
            id: id,
            seasonYear: 2026,
            weekNumber: 1,
            status: status,
            slateSize: 8,
            selectionMode: .commissioner,
            selectionsPerMember: 1,
            lockedAt: nil,
            pickDeadline: nil,
            nominationCount: 0,
            slateSource: CFBBowlSeason.bowlCatalogSlateSource,
            bowlFullSlate: true,
            seasonType: CFBBowlSeason.postseasonSeasonType,
            bowlSlot: CFBBowlSeason.Slot.bowlAll.rawValue
        )
    }

    private func week(id: String, number: Int) -> WeekSummary {
        week(id: id, number: number, status: number == 0 ? .picking : .selection)
    }

    private func week(id: String, number: Int, status: WeekStatus) -> WeekSummary {
        WeekSummary(
            id: id,
            seasonYear: 2026,
            weekNumber: number,
            status: status,
            slateSize: 8,
            selectionMode: .member,
            selectionsPerMember: 1,
            lockedAt: nil,
            pickDeadline: nil,
            nominationCount: 0
        )
    }
}
