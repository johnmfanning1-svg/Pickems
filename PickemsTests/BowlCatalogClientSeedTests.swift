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

    @Test func liveSpreadRefreshPatchOnlyTouchesLiveSpreadKeys() {
        let kickoff = Date().addingTimeInterval(86_400)
        let existing = SlateGame(
            id: "g1",
            espnEventId: "g1",
            homeTeamId: "10",
            homeTeamName: "Home",
            homeTeamAbbreviation: "HOME",
            homeTeamLogoURL: nil,
            awayTeamId: "11",
            awayTeamName: "Away",
            awayTeamAbbreviation: "AWAY",
            awayTeamLogoURL: nil,
            spread: 3,
            spreadTeamId: "10",
            liveSpread: 2.5,
            liveSpreadTeamId: "10",
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil
        )
        var incoming = existing
        incoming.spread = 4
        incoming.spreadTeamId = "11"
        incoming.liveSpread = 3.5
        incoming.liveSpreadTeamId = "11"
        let patch = BowlCatalogClientSeed.liveSpreadRefreshPatch(existing: existing, incoming: incoming)
        #expect(Set(patch.keys).isSubset(of: BowlCatalogClientSeed.liveSpreadPatchKeys))
        #expect(!Set(patch.keys).contains("spread"))
        #expect(!Set(patch.keys).contains("homeTeamId"))
    }

    @Test func leagueSpreadRefreshPatchOnlyTouchesLeagueSpreadKeysWhenUnset() {
        let kickoff = Date().addingTimeInterval(86_400)
        let existing = SlateGame(
            id: "g1",
            espnEventId: "g1",
            homeTeamId: "10",
            homeTeamName: "Home",
            homeTeamAbbreviation: "HOME",
            homeTeamLogoURL: nil,
            awayTeamId: "11",
            awayTeamName: "Away",
            awayTeamAbbreviation: "AWAY",
            awayTeamLogoURL: nil,
            spread: 3,
            spreadTeamId: "10",
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil
        )
        var incoming = existing
        incoming.spread = 4.5
        incoming.spreadTeamId = "11"
        let patch = BowlCatalogClientSeed.leagueSpreadRefreshPatch(
            existing: existing,
            incoming: incoming,
            spreadLocked: false,
            storedSpreadTeamId: "10"
        )
        #expect(patch.isEmpty)
    }

    @Test func leagueSpreadRefreshPatchFillsUnsetCommissionerLine() {
        let kickoff = Date().addingTimeInterval(86_400)
        let existing = SlateGame(
            id: "g1",
            espnEventId: "g1",
            homeTeamId: "10",
            homeTeamName: "Home",
            homeTeamAbbreviation: "HOME",
            homeTeamLogoURL: nil,
            awayTeamId: "11",
            awayTeamName: "Away",
            awayTeamAbbreviation: "AWAY",
            awayTeamLogoURL: nil,
            spread: 0,
            spreadTeamId: "-1",
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil
        )
        var incoming = existing
        incoming.spread = 3.5
        incoming.spreadTeamId = "10"
        let patch = BowlCatalogClientSeed.leagueSpreadRefreshPatch(
            existing: existing,
            incoming: incoming,
            spreadLocked: false,
            storedSpreadTeamId: "-1"
        )
        #expect(Set(patch.keys).isSubset(of: BowlCatalogClientSeed.leagueSpreadPatchKeys))
        #expect(patch["spread"] as? Double == 3.5)
        #expect(patch["spreadTeamId"] as? String == "10")
    }

    @Test func leagueSpreadRefreshPatchWritesNothingWhenSpreadLockedEvenIfUnset() {
        let kickoff = Date().addingTimeInterval(86_400)
        let existing = SlateGame(
            id: "g1",
            espnEventId: "g1",
            homeTeamId: "10",
            homeTeamName: "Home",
            homeTeamAbbreviation: "HOME",
            homeTeamLogoURL: nil,
            awayTeamId: "11",
            awayTeamName: "Away",
            awayTeamAbbreviation: "AWAY",
            awayTeamLogoURL: nil,
            spread: 0,
            spreadTeamId: "-1",
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil
        )
        var incoming = existing
        incoming.spread = 4
        incoming.spreadTeamId = "10"
        let patch = BowlCatalogClientSeed.leagueSpreadRefreshPatch(
            existing: existing,
            incoming: incoming,
            spreadLocked: true,
            storedSpreadTeamId: "-1"
        )
        #expect(patch.isEmpty)
    }

    @Test func commissionerSpreadPreservedWhileLiveSpreadRefreshes() {
        let kickoff = Date().addingTimeInterval(86_400)
        let existing = SlateGame(
            id: "g1",
            espnEventId: "g1",
            homeTeamId: "10",
            homeTeamName: "Home",
            homeTeamAbbreviation: "HOME",
            homeTeamLogoURL: nil,
            awayTeamId: "11",
            awayTeamName: "Away",
            awayTeamAbbreviation: "AWAY",
            awayTeamLogoURL: nil,
            spread: 3.5,
            spreadTeamId: "10",
            liveSpread: 3,
            liveSpreadTeamId: "10",
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil
        )
        var incoming = existing
        incoming.spread = 6.5
        incoming.spreadTeamId = "11"
        let league = BowlCatalogClientSeed.leagueSpreadRefreshPatch(
            existing: existing,
            incoming: incoming,
            spreadLocked: false,
            storedSpreadTeamId: "10"
        )
        let live = BowlCatalogClientSeed.liveSpreadRefreshPatch(existing: existing, incoming: incoming)
        #expect(league.isEmpty)
        #expect(live["liveSpread"] as? Double == 6.5)
        #expect(live["liveSpreadTeamId"] as? String == "11")
    }

    @Test func mixedSpreadPatchesStaySeparableForRules() {
        let kickoff = Date().addingTimeInterval(86_400)
        let existing = SlateGame(
            id: "g1",
            espnEventId: "g1",
            homeTeamId: "10",
            homeTeamName: "Home",
            homeTeamAbbreviation: "HOME",
            homeTeamLogoURL: nil,
            awayTeamId: "11",
            awayTeamName: "Away",
            awayTeamAbbreviation: "AWAY",
            awayTeamLogoURL: nil,
            spread: 3,
            spreadTeamId: "10",
            liveSpread: 2.5,
            liveSpreadTeamId: "10",
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil
        )
        var incoming = existing
        incoming.spread = 4
        incoming.spreadTeamId = "11"
        incoming.liveSpread = 3.5
        incoming.liveSpreadTeamId = "11"
        let league = BowlCatalogClientSeed.leagueSpreadRefreshPatch(
            existing: existing,
            incoming: incoming,
            spreadLocked: false,
            storedSpreadTeamId: "10"
        )
        let live = BowlCatalogClientSeed.liveSpreadRefreshPatch(existing: existing, incoming: incoming)
        #expect(league.isEmpty)
        #expect(!live.isEmpty)
        #expect(Set(league.keys).isDisjoint(with: Set(live.keys)))
    }
}