import Foundation
import Testing
@testable import Pickems

/// Pick UI blocks bowl rows while teams are still TBD.
@MainActor
struct BowlPickGuardTests {
    @Test func viewModelRejectsTeamsPendingRows() {
        let viewModel = PicksViewModel()
        let kickoff = Date().addingTimeInterval(3_600)
        let pending = SlateGame(
            id: "bowl-tbd",
            espnEventId: "bowl-tbd",
            homeTeamId: "-1",
            homeTeamName: "TBD",
            homeTeamAbbreviation: "TBD",
            homeTeamLogoURL: nil,
            awayTeamId: "261",
            awayTeamName: "Iowa",
            awayTeamAbbreviation: "IOWA",
            awayTeamLogoURL: nil,
            spread: 0,
            spreadTeamId: "261",
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil,
            teamsPending: true
        )
        #expect(!viewModel.allowsPicks(pending))
        #expect(viewModel.pickBlockCaption(pending) == "Teams not set yet")

        var ready = pending
        ready.homeTeamId = "245"
        ready.homeTeamName = "Miami"
        ready.homeTeamAbbreviation = "MIA"
        ready.teamsPending = false
        #expect(viewModel.allowsPicks(ready))
    }
}