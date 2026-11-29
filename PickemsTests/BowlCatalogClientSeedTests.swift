import Foundation
import Testing
@testable import Pickems

struct BowlCatalogClientSeedTests {
    private func espnGame(
        id: String,
        headline: String?,
        homeId: String,
        homeName: String,
        awayId: String,
        awayName: String
    ) -> ESPNGame {
        ESPNGame(
            id: id,
            espnEventId: id,
            competitionId: "comp-\(id)",
            homeTeamId: homeId,
            homeTeamName: homeName,
            homeTeamAbbreviation: String(homeName.prefix(4)).uppercased(),
            homeTeamLogoURL: nil,
            awayTeamId: awayId,
            awayTeamName: awayName,
            awayTeamAbbreviation: String(awayName.prefix(4)).uppercased(),
            awayTeamLogoURL: nil,
            kickoff: Date().addingTimeInterval(86_400),
            spread: 3.5,
            spreadTeamId: homeId,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            homeCuratedRank: nil,
            awayCuratedRank: nil,
            homeConferenceId: nil,
            awayConferenceId: nil,
            competitionEventNote: headline
        )
    }

    @Test func poolFilterKeepsCommissionerBowlsAndPlayoffOverlay() {
        var rules = GroupRules.default
        rules.bowlSeason = CFBBowlSeason.Settings(
            mode: .modeB,
            isEnabled: true,
            pickCount: nil,
            countsTowardSeasonStandings: false,
            includesSecondWeek: false,
            suggestedRollingLock: true,
            bowlPoolEnabled: true,
            pool: CFBBowlPlayoff.PoolRules(
                nonPlayoffEventIds: ["boca"],
                playoffInclusion: .all
            )
        )
        let boca = espnGame(
            id: "boca",
            headline: "Boca Raton Bowl",
            homeId: "10",
            homeName: "FAU",
            awayId: "11",
            awayName: "Memphis"
        )
        let cfp = espnGame(
            id: "cfp",
            headline: "College Football Playoff Semifinal at the Orange Bowl",
            homeId: "12",
            homeName: "Ohio State",
            awayId: "13",
            awayName: "Texas"
        )
        let other = espnGame(
            id: "frisco",
            headline: "Frisco Bowl",
            homeId: "14",
            homeName: "Boise State",
            awayId: "15",
            awayName: "UNLV"
        )
        let filtered = BowlCatalogClientSeed.filteredCatalogGames(
            games: [boca, cfp, other],
            rules: rules,
            playoffEventIds: ["cfp"]
        )
        #expect(filtered.map(\.espnEventId) == ["boca", "cfp"])
    }

    @Test func slateGameMarksTeamsPendingForTBDOpponents() {
        let tbd = espnGame(
            id: "citrus",
            headline: "Citrus Bowl",
            homeId: "-1",
            homeName: "TBD",
            awayId: "20",
            awayName: "Illinois"
        )
        let slate = BowlCatalogClientSeed.slateGame(from: tbd, playoffEventIds: [])
        #expect(slate?.teamsPending == true)
        #expect(slate?.liveSpread == nil)
        #expect(BowlCatalogClientSeed.teamsPending(slate!))
    }

    @Test func teamsPendingDerivedFromPlaceholderIdsWhenFieldMissing() {
        var game = SlateGame(
            id: "g1",
            espnEventId: "g1",
            homeTeamId: "-2",
            homeTeamName: "TBD",
            homeTeamAbbreviation: "TBD",
            homeTeamLogoURL: nil,
            awayTeamId: "99",
            awayTeamName: "Iowa",
            awayTeamAbbreviation: "IOWA",
            awayTeamLogoURL: nil,
            spread: 0,
            spreadTeamId: "99",
            kickoff: Date(),
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil
        )
        #expect(BowlCatalogClientSeed.teamsPending(game))
        game.teamsPending = false
        game.homeTeamId = "88"
        game.homeTeamName = "Miami"
        #expect(!BowlCatalogClientSeed.teamsPending(game))
    }
}