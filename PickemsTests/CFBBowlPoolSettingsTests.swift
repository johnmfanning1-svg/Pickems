import Foundation
import Testing
@testable import Pickems

struct CFBBowlPoolSettingsTests {
    @Test func encodesBowlPoolWhenEnabled() throws {
        var settings = CFBBowlSeason.Settings.modeBEveryBowlGame
        settings.bowlPoolEnabled = true
        settings.pool = CFBBowlPlayoff.PoolRules(
            nonPlayoffEventIds: ["boca", "frisco"],
            playoffInclusion: .none
        )
        var rules = GroupRules.default
        rules.bowlSeason = settings

        let data = try JSONEncoder().encode(rules)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let bowl = json?["bowlSeason"] as? [String: Any]
        #expect(bowl?["bowlPoolEnabled"] as? Bool == true)
        let pool = bowl?["pool"] as? [String: Any]
        #expect(pool?["playoffInclusion"] as? String == "none")
        #expect((pool?["nonPlayoffEventIds"] as? [String])?.sorted() == ["boca", "frisco"])
    }

    @Test func decodesRoundTrip() throws {
        let payload = """
        {"selectionMode":"member","selectionsPerMember":3,"slateSize":12,"pickDeadline":"firstKickoff","tieBreaker":"commissionerOverride","customDeadlineHour":18,"customDeadlineMinute":0,"allowConfidencePick":false,"allowLatePicks":false,"latePickPenaltyWins":1,"pickMode":"ats","vetoEnabled":false,"vetoVotesNeeded":1,"bowlSeason":{"mode":"modeB","isEnabled":true,"countsTowardSeasonStandings":false,"includesSecondWeek":false,"suggestedRollingLock":true,"bowlPoolEnabled":true,"pool":{"nonPlayoffEventIds":["boca"],"playoffInclusion":"all"}}}
        """
        let rules = try JSONDecoder().decode(GroupRules.self, from: Data(payload.utf8))
        let settings = rules.effectiveBowlSeason
        #expect(settings.bowlPoolEnabled)
        #expect(settings.pool?.nonPlayoffEventIds == ["boca"])
        #expect(settings.pool?.playoffInclusion == .all)
        #expect(CFBBowlPlayoff.resolveBowlPool(settings: settings)?.nonPlayoffEventIds == ["boca"])
    }

    @Test func clearsBowlPoolOnEncodeWhenDisabled() throws {
        var settings = CFBBowlSeason.Settings.modeBEveryBowlGame
        settings.bowlPoolEnabled = false
        settings.pool = CFBBowlPlayoff.PoolRules(
            nonPlayoffEventIds: ["stale-bowl"],
            playoffInclusion: .all
        )

        let data = try JSONEncoder().encode(settings)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(json?["bowlPoolEnabled"] as? Bool == false)
        let pool = json?["pool"] as Any?
        #expect(pool == nil || pool is NSNull)

        var rules = GroupRules.default
        rules.bowlSeason = settings
        let rulesData = try JSONEncoder().encode(rules)
        let rulesJson = try JSONSerialization.jsonObject(with: rulesData) as? [String: Any]
        let bowl = rulesJson?["bowlSeason"] as? [String: Any]
        #expect(bowl?["bowlPoolEnabled"] as? Bool == false)
        let nestedPool = bowl?["pool"] as Any?
        #expect(nestedPool == nil || nestedPool is NSNull)
    }
}