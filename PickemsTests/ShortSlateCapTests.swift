import Foundation
import Testing
@testable import Pickems

struct ShortSlateCapTests {
    @Test func capsEffectiveSlateAtEligibleGames() {
        let effective = SelectionSlateReconcile.effectiveSlateSize(
            weekSlateSize: 20,
            expected: 20,
            eligibleGameCount: 10
        )
        #expect(effective == 10)
        #expect(
            SelectionSlateReconcile.effectiveSlateSize(
                weekSlateSize: 20,
                expected: 20,
                eligibleGameCount: nil
            ) == 20
        )
    }

    @Test func scalesMemberQuotaForShortConferenceWeek() {
        #expect(ShortSlateCap.scaledSelectionsPerMember(selectionsPerMember: 3, cappedSlate: 10, memberCount: 4) == 2)
        #expect(ShortSlateCap.scaledSelectionsPerMember(selectionsPerMember: 3, cappedSlate: 20, memberCount: 4) == 3)
    }

    @Test func oneGameWeekArmyNavy() {
        #expect(ShortSlateCap.cappedSlateSize(configured: 16, eligibleGameCount: 1) == 1)
        #expect(ShortSlateCap.scaledSelectionsPerMember(selectionsPerMember: 3, cappedSlate: 1, memberCount: 4) == 1)
    }

    @Test func teamsPendingFromSidesMatchesNamedTeams() {
        #expect(
            ShortSlateCap.teamsPendingFromSides(
                homeTeamId: "10",
                homeTeamName: "Alabama",
                awayTeamId: "11",
                awayTeamName: "Georgia"
            ) == false
        )
        #expect(
            ShortSlateCap.teamsPendingFromSides(
                homeTeamId: "-1",
                homeTeamName: "TBD",
                awayTeamId: "11",
                awayTeamName: "Georgia"
            )
        )
    }

    @Test func hidesTBDFromEligibleBoardGames() {
        let kickoff = Date().addingTimeInterval(86_400)
        let named = ESPNGame(
            id: "1",
            espnEventId: "1",
            competitionId: "c1",
            homeTeamId: "10",
            homeTeamName: "Alabama",
            homeTeamAbbreviation: "ALA",
            homeTeamLogoURL: nil,
            awayTeamId: "11",
            awayTeamName: "Georgia",
            awayTeamAbbreviation: "UGA",
            awayTeamLogoURL: nil,
            kickoff: kickoff,
            spread: nil,
            spreadTeamId: nil,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            homeCuratedRank: nil,
            awayCuratedRank: nil,
            homeConferenceId: nil,
            awayConferenceId: nil
        )
        let tbd = ESPNGame(
            id: "2",
            espnEventId: "2",
            competitionId: "c2",
            homeTeamId: "-1",
            homeTeamName: "TBD",
            homeTeamAbbreviation: "TBD",
            homeTeamLogoURL: nil,
            awayTeamId: "12",
            awayTeamName: "Ohio State",
            awayTeamAbbreviation: "OSU",
            awayTeamLogoURL: nil,
            kickoff: kickoff,
            spread: nil,
            spreadTeamId: nil,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            homeCuratedRank: nil,
            awayCuratedRank: nil,
            homeConferenceId: nil,
            awayConferenceId: nil
        )
        #expect(ShortSlateCap.isEligibleSelectionGame(named))
        #expect(!ShortSlateCap.isEligibleSelectionGame(tbd))
        #expect(ShortSlateCap.eligibleGameCount(from: [named, tbd]) == 1)
    }

    @Test func memberCompletionHonorsCappedSlate() {
        let complete = ScoringEngine.isMemberNominationRoundComplete(
            nominationsByUser: ["a": 2, "b": 2],
            memberIds: ["a", "b"],
            selectionsPerMember: 3,
            uniqueNominationCount: 10,
            slateSize: 20,
            eligibleGameCount: 10,
            shortSlateCapEnabled: true
        )
        #expect(complete)
    }

    @Test func memberCompletionIgnoresSlateFillWithoutShortCap() {
        let complete = ScoringEngine.isMemberNominationRoundComplete(
            nominationsByUser: ["a": 1, "b": 1],
            memberIds: ["a", "b"],
            selectionsPerMember: 3,
            uniqueNominationCount: 15,
            slateSize: 20,
            eligibleGameCount: 20
        )
        #expect(!complete)
    }

    @Test func memberCompletionIgnoresEligibleCountWhenCapDisabled() {
        let complete = ScoringEngine.isMemberNominationRoundComplete(
            nominationsByUser: ["a": 1, "b": 1],
            memberIds: ["a", "b"],
            selectionsPerMember: 3,
            uniqueNominationCount: 10,
            slateSize: 20,
            eligibleGameCount: 10,
            shortSlateCapEnabled: false
        )
        #expect(!complete)
    }
}