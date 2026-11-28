import Foundation
import Testing
@testable import Pickems

struct SeasonScopeTests {
    @Test func missingSeasonScopeDecodesAsFullSeason() throws {
        let rules = try JSONDecoder().decode(GroupRules.self, from: Data(#"""
        {
          "selectionMode": "member",
          "selectionsPerMember": 3,
          "slateSize": 12,
          "pickDeadline": "firstKickoff",
          "tieBreaker": "commissionerOverride"
        }
        """#.utf8))
        #expect(rules.seasonScope == .fullSeason)
        #expect(!rules.isBowlSeasonOnly)
    }

    @Test func bowlSeasonOnlyEncodesScope() throws {
        let rules = GroupRules.bowlSeasonOnly()
        #expect(rules.isBowlSeasonOnly)
        #expect(rules.effectiveBowlSeason.isModeB)
        let encoded = try JSONEncoder().encode(rules)
        let decoded = try JSONDecoder().decode(GroupRules.self, from: encoded)
        #expect(decoded.seasonScope == .bowlSeasonOnly)
        #expect(decoded.effectiveBowlSeason.mode == .modeB)
    }

    @Test func bowlSeasonOnlyPreservesScoringKnobsFromBase() {
        var base = GroupRules.default
        base.pickMode = .straightUp
        base.slateSize = 9
        let rules = GroupRules.bowlSeasonOnly(base: base)
        #expect(rules.pickMode == .straightUp)
        #expect(rules.slateSize == 9)
        #expect(rules.resolvesPostseasonToFullBowlWeek)
    }

    @Test func fullSeasonModeADoesNotResolveToBowlAll() {
        var rules = GroupRules.default
        rules.bowlSeason = CFBBowlSeason.Settings(
            mode: .modeA,
            isEnabled: true,
            pickCount: 8,
            countsTowardSeasonStandings: false,
            includesSecondWeek: false,
            suggestedRollingLock: true
        )
        #expect(!rules.resolvesPostseasonToFullBowlWeek)
    }

    @Test func modeBCommissionerLeagueResolvesPostseasonToBowl() {
        var rules = GroupRules.default
        rules.bowlSeason = CFBBowlSeason.Settings(
            mode: .modeB,
            isEnabled: true,
            pickCount: nil,
            countsTowardSeasonStandings: false,
            includesSecondWeek: false,
            suggestedRollingLock: true
        )
        let info = CFBWeekInfo(seasonYear: 2026, weekNumber: 1, seasonType: 3, label: "")
        #expect(CFBWeekCalendar.documentWeekId(for: info, rules: rules) == "2026-BOWL")
        #expect(CFBWeekSync.weekId(for: info, rules: rules) == "2026-BOWL")
        #expect(CFBWeekCalendar.resolve(espn: info, rules: rules).id == "2026-BOWL")
        #expect(GroupService.activeWeekId(rules: rules, espn: info) == "2026-BOWL")
    }

    @Test func bowlOnlyResolvesToBowlWeekInJanuary() {
        let rules = GroupRules.bowlSeasonOnly()
        let info = CFBWeekInfo(seasonYear: 2026, weekNumber: 1, seasonType: 3, label: "")
        var eastern = Calendar(identifier: .gregorian)
        eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let january = eastern.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 12))!
        #expect(CFBWeekCalendar.documentWeekId(for: info, rules: rules, now: january) == "2026-BOWL")
        #expect(CFBWeekSync.weekId(for: info, rules: rules, now: january) == "2026-BOWL")
        #expect(CFBWeekCalendar.resolve(espn: info, rules: rules, now: january).id == "2026-BOWL")
        #expect(GroupService.activeWeekId(rules: rules, espn: info, now: january) == "2026-BOWL")
    }

    @Test func bowlOnlyMidNovemberRegularSeasonMapsToBowlWeek() {
        let rules = GroupRules.bowlSeasonOnly()
        let info = CFBWeekInfo(seasonYear: 2026, weekNumber: 14, seasonType: 2, label: "")
        var eastern = Calendar(identifier: .gregorian)
        eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let midNovember = eastern.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 12))!
        #expect(CFBWeekCalendar.documentWeekId(for: info, rules: rules, now: midNovember) == "2026-BOWL")
        #expect(CFBWeekSync.weekId(for: info, rules: rules, now: midNovember) == "2026-BOWL")
        #expect(CFBWeekCalendar.resolve(espn: info, rules: rules, now: midNovember).id == "2026-BOWL")
        #expect(GroupService.activeWeekId(rules: rules, espn: info, now: midNovember) == "2026-BOWL")
    }

    @Test func bowlOnlyShortCircuitsRegardlessOfEspnSeasonType() {
        let rules = GroupRules.bowlSeasonOnly()
        let info = CFBWeekInfo(seasonYear: 2026, weekNumber: 14, seasonType: 2, label: "")
        #expect(CFBWeekSync.weekId(for: info, rules: rules) == "2026-BOWL")
        #expect(CFBWeekCalendar.resolve(espn: info, rules: rules).id == "2026-BOWL")
    }

    @Test func modeBEspnPostseasonWeek999MapsToBowl() {
        var rules = GroupRules.bowlSeasonOnly()
        let info = CFBWeekInfo(seasonYear: 2026, weekNumber: 999, seasonType: 3, label: "")
        #expect(CFBWeekCalendar.documentWeekId(for: info, rules: rules) == "2026-BOWL")
        #expect(CFBWeekSync.weekId(for: info, rules: rules) == "2026-BOWL")
    }

    @Test func bowlOnlyCalendarSlotsSkipRegularSeasonShape() {
        let rules = GroupRules.bowlSeasonOnly()
        let slots = CFBBowlSeason.calendarSlots(seasonYear: 2026, settings: rules.effectiveBowlSeason)
        #expect(slots.map(\.id) == ["2026-BOWL"])
        #expect(slots.allSatisfy { $0.isBowlChipSlot })
    }
}