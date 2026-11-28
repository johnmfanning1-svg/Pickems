import Foundation
import Testing
@testable import Pickems

@Suite struct CommissionerSettingsSearchTests {
    @Test func deadlineQueryIncludesWeeklyDefaultAndThisWeek() {
        let hits = CommissionerSettingsSearchIndex.results(query: "deadline", isCommissioner: true)
        let rowIDs = Set(hits.map(\.rowID))
        #expect(rowIDs.contains(.weeklyDefaultSelectionDeadline))
        #expect(rowIDs.contains(.thisWeekSelectionDeadline))
        #expect(rowIDs.contains(.thisWeekPickemsDeadline))
        let weeklyDefault = hits.first { $0.rowID == .weeklyDefaultSelectionDeadline }
        #expect(weeklyDefault?.destination == .category(.weeklyDefaults))
        #expect(weeklyDefault?.breadcrumb == "Weekly defaults › Default Selection deadline")
    }

    @Test func inviteLandsInLeague() {
        let hits = CommissionerSettingsSearchIndex.results(query: "invite", isCommissioner: true)
        #expect(hits.contains { $0.rowID == .leagueInviteCode })
        #expect(hits.contains { $0.destination == .category(.league) })
    }

    @Test func closeSeasonLandsInDangerZone() {
        let hit = CommissionerSettingsSearchIndex.results(query: "close season", isCommissioner: true)
            .first { $0.rowID == .dangerCloseSeason }
        #expect(hit != nil)
        #expect(hit?.destination == .dangerZone)
    }

    @Test func vetoWeeklyDefaultsOnly() {
        let hit = CommissionerSettingsSearchIndex.results(query: "veto", isCommissioner: true).first
        #expect(hit?.rowID == .weeklyVeto)
        #expect(hit?.destination == .category(.weeklyDefaults))
    }

    @Test func atsScoringAndPicks() {
        let hit = CommissionerSettingsSearchIndex.results(query: "ATS", isCommissioner: true).first
        #expect(hit?.rowID == .scoringLeagueType)
        #expect(hit?.destination == .category(.scoringAndPicks))
    }

    @Test func rollingIncludesLockModeForBothRoles() {
        let commissioner = CommissionerSettingsSearchIndex.results(query: "rolling", isCommissioner: true)
        let coordinator = CommissionerSettingsSearchIndex.coordinatorResults(query: "rolling")
        #expect(commissioner.contains { $0.rowID == .weeklyLockMode })
        #expect(coordinator.contains { $0.rowID == .weeklyLockMode })
    }

    @Test func highlightRowMatchesResult() {
        let sample = CommissionerSettingsSearchIndex.Result(
            title: "Default Selection deadline",
            breadcrumb: "Weekly defaults › Default Selection deadline",
            rowID: .weeklyDefaultSelectionDeadline,
            destination: .category(.weeklyDefaults),
            visibleToCoordinator: false
        )
        #expect(CommissionerSettingsSearchIndex.highlightRow(for: sample) == .weeklyDefaultSelectionDeadline)
    }

    @Test func coordinatorFilterExcludesLeagueSettings() {
        let queries = ["bowl", "close season", "invite", "ATS", "veto", "public"]
        for query in queries {
            let coordinatorHits = CommissionerSettingsSearchIndex.coordinatorResults(query: query)
            #expect(coordinatorHits.allSatisfy { hit in
                !CommissionerSettingsSearchIndex.leagueOnlyRowIDs.contains(hit.rowID)
            })
        }
        let commissionerBowl = CommissionerSettingsSearchIndex.results(query: "bowl", isCommissioner: true)
        #expect(commissionerBowl.contains { $0.rowID == .bowlSeason })
    }

    @Test func coordinatorStillGetsWeekDeadlines() {
        let hits = CommissionerSettingsSearchIndex.coordinatorResults(query: "deadline")
        #expect(!hits.isEmpty)
        #expect(hits.allSatisfy { $0.visibleToCoordinator })
    }

    @Test func weekAvailabilityOmitsSkipWhenNotEligible() {
        let pickingWeek = WeekSummary(
            id: "w1",
            seasonYear: 2026,
            weekNumber: 10,
            status: .picking,
            slateSize: 12,
            selectionMode: .member,
            selectionsPerMember: 2,
            nominationCount: 0
        )
        let context = CommissionerSettingsSearchWeekAvailability.makeContext(
            week: pickingWeek,
            group: PickemGroup(
                id: "g1",
                name: "T",
                inviteCode: "ABCD",
                commissionerId: "c1",
                memberIds: ["c1"],
                rules: .default,
                createdAt: .distantPast,
                isPublic: false
            ),
            adminWeekReadyForWrites: true,
            canOperateWeek: true,
            skipSelectionsVisible: false,
            canManageSelections: false,
            canShowSlate: false,
            resolveTiesVisible: false
        )
        let available = CommissionerSettingsSearchWeekAvailability.availableThisWeekRows(context)
        #expect(!available.contains(.thisWeekSkipSelections))
    }

    @Test func searchFiltersUnavailableThisWeekRows() {
        let pickemsHit = CommissionerSettingsSearchIndex.results(query: "skip", isCommissioner: true).first {
            $0.rowID == .thisWeekSkipSelections
        }
        #expect(pickemsHit != nil)
        let filtered = CommissionerSettingsSearchWeekAvailability.filterResults(
            [pickemsHit!],
            availableThisWeekRows: []
        )
        #expect(filtered.isEmpty)
    }

    @Test func matchingTightensSpuriousSubstrings() {
        let hits = CommissionerSettingsSearchIndex.results(query: "mode", isCommissioner: true)
        #expect(!hits.contains { $0.rowID == .membersCoordinators })
    }
}