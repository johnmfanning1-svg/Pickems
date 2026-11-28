import Foundation
import Testing
@testable import Pickems

@MainActor
struct SkipSelectionsViewModelTests {
    private func commissionerAppState() -> AppState {
        let appState = AppState()
        let group = PickemGroup(
            id: "league-a",
            name: "League A",
            inviteCode: "ABC123",
            commissionerId: "u1",
            memberIds: ["u1"],
            rules: .default,
            createdAt: Date()
        )
        appState.groupService.groups = [group]
        appState.groupService.selectedGroup = group
        appState.authService.currentUser = UserProfile(
            id: "u1",
            displayName: "Commissioner",
            avatarColorHex: "FF0000",
            createdAt: Date()
        )
        return appState
    }

    @Test func rejectsNonSelectionWeekWithoutUsingCurrentWeek() async {
        let vm = PicksViewModel()
        let appState = commissionerAppState()
        let current = WeekSummary(
            id: "2026-W10",
            seasonYear: 2026,
            weekNumber: 10,
            status: .selection,
            slateSize: 12,
            selectionMode: .member,
            selectionsPerMember: 2,
            nominationCount: 0
        )
        appState.groupService.currentWeek = current
        let browsingWeek = WeekSummary(
            id: "2026-W12",
            seasonYear: 2026,
            weekNumber: 12,
            status: .picking,
            slateSize: 12,
            selectionMode: .member,
            selectionsPerMember: 2,
            nominationCount: 0
        )

        do {
            try await vm.skipSelectionsPickAllEligible(
                groupId: "league-a",
                week: browsingWeek,
                appState: appState
            )
            Issue.record("Expected PickService.PickError.unauthorized")
        } catch let error as PickService.PickError {
            guard case .unauthorized = error else {
                Issue.record("Expected unauthorized, got \(error)")
                return
            }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
        #expect(!vm.isSkippingSelections)
    }

    @Test func secondCallWhileInFlightIsIgnored() async {
        let vm = PicksViewModel()
        vm.isSkippingSelections = true
        let appState = commissionerAppState()
        let week = WeekSummary(
            id: "2026-W14",
            seasonYear: 2026,
            weekNumber: 14,
            status: .selection,
            slateSize: 12,
            selectionMode: .member,
            selectionsPerMember: 2,
            nominationCount: 0
        )

        do {
            try await vm.skipSelectionsPickAllEligible(groupId: "league-a", week: week, appState: appState)
        } catch {
            Issue.record("Unexpected throw while skip is in flight: \(error)")
        }

        #expect(vm.isSkippingSelections)
    }
}