import Foundation
import Testing
@testable import Pickems

struct CFBBowlPlayoffTests {
    @Test func nationalChampionshipHeadline() {
        let note = "College Football Playoff National Championship Presented by AT&T"
        let info = CFBBowlPlayoff.playoffInfo(eventNote: note, espnEventId: "natty")
        #expect(info.isPlayoff)
        #expect(info.playoffRound == .championship)
        #expect(CFBBowlPlayoff.competitionEventNote(headline: note) == note)
    }

    @Test func nonPlayoffBowlHeadline() {
        let note = "Boca Raton Bowl"
        let info = CFBBowlPlayoff.playoffInfo(eventNote: note, espnEventId: "boca")
        #expect(!info.isPlayoff)
        #expect(info.playoffRound == nil)
    }

    @Test func week999PlayoffIdFallback() {
        let sparse = CFBBowlPlayoff.playoffInfo(
            eventNote: nil,
            espnEventId: "401874295",
            playoffEventIds: ["401874295"]
        )
        #expect(sparse.isPlayoff)
    }

    @Test func eventInPoolRespectsPlayoffToggle() {
        let boca = CFBBowlPlayoff.playoffInfo(eventNote: "Boca Raton Bowl", espnEventId: "boca")
        let cfp = CFBBowlPlayoff.playoffInfo(
            eventNote: "College Football Playoff Semifinal at the Allstate Sugar Bowl",
            espnEventId: "cfp"
        )
        let pool = CFBBowlPlayoff.ResolvedPool(nonPlayoffEventIds: ["boca"], playoffInclusion: .all)
        #expect(CFBBowlPlayoff.eventInBowlPool(espnEventId: "boca", playoffInfo: boca, pool: pool))
        #expect(CFBBowlPlayoff.eventInBowlPool(espnEventId: "cfp", playoffInfo: cfp, pool: pool))

        let noPlayoff = CFBBowlPlayoff.ResolvedPool(nonPlayoffEventIds: ["boca"], playoffInclusion: .none)
        #expect(!CFBBowlPlayoff.eventInBowlPool(espnEventId: "cfp", playoffInfo: cfp, pool: noPlayoff))
        #expect(!CFBBowlPlayoff.eventInBowlPool(espnEventId: "other", playoffInfo: boca, pool: pool))
    }

    @Test func resolveBowlPoolNilWhenDisabled() {
        var settings = CFBBowlSeason.Settings.modeBEveryBowlGame
        settings.pool = CFBBowlPlayoff.PoolRules(nonPlayoffEventIds: ["boca"], playoffInclusion: .all)
        #expect(CFBBowlPlayoff.resolveBowlPool(settings: settings) == nil)

        settings.bowlPoolEnabled = true
        let pool = CFBBowlPlayoff.resolveBowlPool(settings: settings)
        #expect(pool?.nonPlayoffEventIds == ["boca"])
        #expect(pool?.playoffInclusion == .all)
    }

    @Test func playoffInclusionLabels() {
        #expect(CFBBowlPlayoff.PlayoffInclusion.all.commissionerLabel.contains("All"))
        #expect(CFBBowlPlayoff.PlayoffInclusion.none.commissionerLabel.contains("No"))
    }

    @Test func normalizedEventIdsDedupesPreservingOrder() {
        let ids = ["boca", "", "frisco", "boca", "citrus", "frisco"]
        #expect(CFBBowlPlayoff.normalizedNonPlayoffEventIds(ids) == ["boca", "frisco", "citrus"])
        var settings = CFBBowlSeason.Settings.modeBEveryBowlGame
        settings.bowlPoolEnabled = true
        settings.pool = CFBBowlPlayoff.PoolRules(
            nonPlayoffEventIds: ["a", "b", "a", "c"],
            playoffInclusion: .all
        )
        #expect(CFBBowlPlayoff.resolveBowlPool(settings: settings)?.nonPlayoffEventIds == ["a", "b", "c"])
    }
}