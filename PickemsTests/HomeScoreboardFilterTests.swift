import Foundation
import Testing
@testable import Pickems

struct HomeScoreboardFilterTests {
    @Test func homeScoreboardDefaultsToTop25ThenMyPicksGroupAllPower4() {
        #expect(HomeScoreboardFilter.default == .top25)
        #expect(HomeScoreboardFilter.primaryChips == [
            .top25, .playoff, .bowls, .myPicks, .groupSlate, .all, .power4
        ])
    }

    @Test func playoffFilterMatchesEveryCFPRoundHeadline() {
        let rounds = [
            "College Football Playoff First Round",
            "College Football Playoff Quarterfinal",
            "College Football Playoff Semifinal",
            "College Football Playoff National Championship"
        ]
        for (index, note) in rounds.enumerated() {
            let card = makeCard(id: "cfp-\(index)", competitionEventNote: note)
            #expect(card.matches(.playoff))
            #expect(!card.matches(.bowls))
        }
    }

    @Test func bowlsFilterMatchesNonCFPBowlsAndExcludesPlayoff() {
        let bowl = makeCard(id: "boca", competitionEventNote: "Boca Raton Bowl")
        let cfp = makeCard(id: "cfp", competitionEventNote: "College Football Playoff Semifinal")
        #expect(bowl.matches(.bowls))
        #expect(!bowl.matches(.playoff))
        #expect(!cfp.matches(.bowls))
        #expect(cfp.matches(.playoff))
    }

    @Test func playoffAndBowlsFiltersDoNotOverlap() {
        let games = [
            makeCard(id: "reg", competitionEventNote: nil),
            makeCard(id: "bowl", competitionEventNote: "Citrus Bowl"),
            makeCard(id: "cfp", competitionEventNote: "College Football Playoff First Round")
        ]
        for game in games {
            #expect(!(game.matches(.playoff) && game.matches(.bowls)))
        }
    }

    @Test func postseasonChipsHideWithoutMatchingGames() {
        let regularSeason = [
            makeCard(id: "a", isTop25: true),
            makeCard(id: "b", homeConferenceId: "8")
        ]
        #expect(!HomeScoreboardFilter.playoff.isVisible(for: regularSeason))
        #expect(!HomeScoreboardFilter.bowls.isVisible(for: regularSeason))
        let visible = HomeScoreboardFilter.visiblePrimaryChips(for: regularSeason)
        #expect(!visible.contains(.playoff))
        #expect(!visible.contains(.bowls))
    }

    @Test func reconciledFilterFallsBackToTop25WhenPostseasonChipVanishes() {
        let postseason = [
            makeCard(id: "bowl", competitionEventNote: "Pop-Tarts Bowl")
        ]
        let regular = [makeCard(id: "reg")]
        #expect(HomeScoreboardFilter.reconciled(.bowls, for: postseason) == .bowls)
        #expect(HomeScoreboardFilter.reconciled(.bowls, for: regular) == .top25)
        #expect(HomeScoreboardFilter.reconciled(.playoff, for: regular) == .top25)
        #expect(HomeScoreboardFilter.reconciled(.top25, for: regular) == .top25)
    }

    @Test func power4IdsMatchCatalogHead() {
        #expect(ESPNConferenceCatalog.power4Ids == Set(["8", "5", "4", "1"]))
        #expect(ESPNConferenceCatalog.isPower4("8"))
        #expect(ESPNConferenceCatalog.isPower4("5"))
        #expect(!ESPNConferenceCatalog.isPower4("151"))
        #expect(!ESPNConferenceCatalog.isPower4(nil))
    }

    @Test func cardMatchesPower4WhenEitherSideIsPower4() {
        let sec = makeCard(homeConferenceId: "8", awayConferenceId: "151")
        let g5 = makeCard(homeConferenceId: "151", awayConferenceId: "17")
        #expect(sec.matches(.power4))
        #expect(!g5.matches(.power4))
    }

    @Test func cardMatchesTop25MyPicksAndGroupSlate() {
        var card = makeCard(isTop25: true, isSlateGame: true, pickAbbr: "ALA")
        #expect(card.matches(.top25))
        #expect(card.matches(.myPicks))
        #expect(card.matches(.groupSlate))
        #expect(card.matches(.all))

        card = makeCard(isTop25: false, isSlateGame: false, pickAbbr: nil)
        #expect(!card.matches(.top25))
        #expect(!card.matches(.myPicks))
        #expect(!card.matches(.groupSlate))
        #expect(card.matches(.all))
    }

    @Test func cardMatchesConferenceFilter() {
        let card = makeCard(homeConferenceId: "1", awayConferenceId: "9")
        #expect(card.matches(.conference(id: "1")))
        #expect(card.matches(.conference(id: "9")))
        #expect(!card.matches(.conference(id: "8")))
    }

    @Test func myPicksAndGroupNeedTheFullScoreboardNotOtherGames() {
        let slatePick = makeCard(id: "slate", isSlateGame: true, pickAbbr: "ALA")
        let other = makeCard(id: "other", isSlateGame: false, pickAbbr: nil)
        let all = [slatePick, other]
        #expect(all.filter { $0.matches(.myPicks) }.map(\.id) == ["slate"])
        #expect(all.filter { $0.matches(.groupSlate) }.map(\.id) == ["slate"])

        // The previous Home layout fed filters "Other Games" (non-slate only),
        // which made My Picks and Group look empty after making Pickems.
        let otherGamesOnly = all.filter { !$0.isSlateGame }
        #expect(otherGamesOnly.filter { $0.matches(.myPicks) }.isEmpty)
        #expect(otherGamesOnly.filter { $0.matches(.groupSlate) }.isEmpty)
    }

    @Test func displayKeepsAllMyPicksAndGroupGames() {
        let games = (0..<15).map { makeCard(id: "g\($0)", isSlateGame: true, pickAbbr: "ALA") }
        #expect(HomeScoreboardDisplay.games(games, filter: .power4).count == HomeScoreboardDisplay.previewLimit)
        #expect(HomeScoreboardDisplay.games(games, filter: .all).count == HomeScoreboardDisplay.previewLimit)
        #expect(HomeScoreboardDisplay.games(games, filter: .myPicks).count == 15)
        #expect(HomeScoreboardDisplay.games(games, filter: .groupSlate).count == 15)
    }

    @Test func myPicksMatchesWhenPickResultExistsWithoutAbbreviation() {
        var card = makeCard(id: "pending", isSlateGame: true, pickAbbr: nil)
        card.pickResult = .pending
        #expect(card.hasUserPick)
        #expect(card.matches(.myPicks))
    }

    private func makeCard(
        id: String = "evt-1",
        homeConferenceId: String? = "8",
        awayConferenceId: String? = "5",
        isTop25: Bool = false,
        isSlateGame: Bool = false,
        pickAbbr: String? = nil,
        competitionEventNote: String? = nil
    ) -> ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: id,
            espnEventId: id,
            awayTeamId: "away",
            awayTeamName: "Away",
            awayTeamAbbreviation: "AWY",
            awayTeamLogoURL: nil,
            homeTeamId: "home",
            homeTeamName: "Home",
            homeTeamAbbreviation: "HOM",
            homeTeamLogoURL: nil,
            awayScore: nil,
            homeScore: nil,
            spreadLabel: nil,
            status: .scheduled,
            statusDetail: "Upcoming",
            kickoff: Date(),
            isSlateGame: isSlateGame,
            homeCuratedRank: isTop25 ? 5 : nil,
            awayCuratedRank: nil,
            homeConferenceId: homeConferenceId,
            awayConferenceId: awayConferenceId,
            userPickTeamAbbreviation: pickAbbr,
            pickResult: nil,
            competitionEventNote: competitionEventNote
        )
    }
}

@MainActor
struct PicksDraftSyncTests {
    @Test func syncDraftFromServerClearsEmptyPicks() {
        let vm = PicksViewModel()
        vm.draftPicks = ["game-1": "team-a", "game-2": "team-b"]
        vm.confidenceGameId = "game-1"

        vm.syncDraftFromServer([:], confidenceGameId: nil)

        #expect(vm.draftPicks.isEmpty)
        #expect(vm.confidenceGameId == nil)
    }

    @Test func syncDraftFromServerClearsNilPicks() {
        let vm = PicksViewModel()
        vm.draftPicks = ["game-1": "team-a"]
        vm.confidenceGameId = "game-1"

        vm.syncDraftFromServer(nil, confidenceGameId: nil)

        #expect(vm.draftPicks.isEmpty)
        #expect(vm.confidenceGameId == nil)
    }

    @Test func syncDraftFromServerReplacesWithServerMap() {
        let vm = PicksViewModel()
        vm.draftPicks = ["stale": "old"]

        vm.syncDraftFromServer(["game-1": "team-a"], confidenceGameId: "game-1")

        #expect(vm.draftPicks == ["game-1": "team-a"])
        #expect(vm.confidenceGameId == "game-1")
    }

    @Test func syncDraftFromServerDropsBlankTeamIds() {
        let vm = PicksViewModel()
        vm.draftPicks = ["game-1": "team-a"]
        vm.confidenceGameId = "game-1"

        vm.syncDraftFromServer(["game-1": "", "game-2": "team-b"], confidenceGameId: "game-1")

        #expect(vm.draftPicks == ["game-2": "team-b"])
        #expect(vm.confidenceGameId == nil)
    }

    @Test func sanitizedPicksDropsBlankEntries() {
        let cleaned = PickService.sanitizedPicks([
            "game-1": "team-a",
            "game-2": "",
            "": "team-b",
            "  ": "  ",
        ])
        #expect(cleaned == ["game-1": "team-a"])
    }

    @Test func syncDraftFromServerIgnoresStaleSnapshotWhileWritePending() {
        let vm = PicksViewModel()
        vm.draftPicks = ["game-1": "team-a"]
        vm.markPendingWrite(["game-1": "team-a"])

        vm.syncDraftFromServer([:], confidenceGameId: nil)

        #expect(vm.draftPicks == ["game-1": "team-a"])
    }

    @Test func syncDraftFromServerAppliesEchoOfPendingWrite() {
        let vm = PicksViewModel()
        vm.draftPicks = ["game-1": "team-a"]
        vm.markPendingWrite(["game-1": "team-a"])

        vm.syncDraftFromServer(["game-1": "team-a"], confidenceGameId: nil)

        #expect(vm.draftPicks == ["game-1": "team-a"])
        vm.syncDraftFromServer([:], confidenceGameId: nil)
        #expect(vm.draftPicks.isEmpty)
    }

    @Test func syncDraftFromServerForceAppliesEmptyOverPendingWrite() {
        let vm = PicksViewModel()
        vm.draftPicks = ["game-1": "team-a"]
        vm.markPendingWrite(["game-1": "team-a"], inFlight: true)

        vm.syncDraftFromServer([:], confidenceGameId: nil, force: true)

        #expect(vm.draftPicks.isEmpty)
        vm.syncDraftFromServer([:], confidenceGameId: nil)
        #expect(vm.draftPicks.isEmpty)
    }

    @Test func resyncWhenVisibleAppliesEmptyWhenWriteNotInFlight() {
        let vm = PicksViewModel()
        vm.draftPicks = ["game-1": "team-a"]
        vm.markPendingWrite(["game-1": "team-a"])

        vm.resyncDraftIfIdle(from: [:], confidenceGameId: nil)

        #expect(vm.draftPicks.isEmpty)
    }

    @Test func resyncWhenVisibleKeepsDraftWhileWriteInFlight() {
        let vm = PicksViewModel()
        vm.draftPicks = ["game-1": "team-a"]
        vm.markPendingWrite(["game-1": "team-a"], inFlight: true)

        vm.resyncDraftIfIdle(from: [:], confidenceGameId: nil)

        #expect(vm.draftPicks == ["game-1": "team-a"])
    }
}
