import Foundation
import Testing
@testable import Pickems

struct CreateGroupWizardSupportTests {
    private static var eastern: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        return cal
    }

    private static func easternDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        eastern.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func offersBowlSeasonOnlyBeforeNovember() {
        #expect(!CreateLeagueWizardSupport.offersBowlSeasonOnly(at: Self.easternDate(year: 2026, month: 10, day: 31)))
    }

    @Test func offersBowlSeasonOnlyInsideD4Window() {
        #expect(CreateLeagueWizardSupport.offersBowlSeasonOnly(at: Self.easternDate(year: 2026, month: 11, day: 1)))
        #expect(CreateLeagueWizardSupport.offersBowlSeasonOnly(at: Self.easternDate(year: 2026, month: 12, day: 15)))
        #expect(CreateLeagueWizardSupport.offersBowlSeasonOnly(at: Self.easternDate(year: 2027, month: 1, day: 25, hour: 23)))
    }

    @Test func offersBowlSeasonOnlyAfterJan252027() {
        #expect(!CreateLeagueWizardSupport.offersBowlSeasonOnly(at: Self.easternDate(year: 2027, month: 1, day: 26, hour: 0)))
        #expect(!CreateLeagueWizardSupport.offersBowlSeasonOnly(at: Self.easternDate(year: 2027, month: 2, day: 1)))
    }

    @Test func stepCountSkipsRulesForBowlOnly() {
        #expect(CreateLeagueWizardSupport.stepCount(for: .fullSeason) == 3)
        #expect(CreateLeagueWizardSupport.stepCount(for: .bowlSeasonOnly) == 2)
        #expect(CreateLeagueWizardSupport.reviewStepIndex(for: .bowlSeasonOnly) == 1)
    }

    @Test func stepKindMapsBowlReviewWithoutRules() {
        #expect(CreateLeagueWizardSupport.stepKind(seasonScope: .bowlSeasonOnly, step: 0) == .name)
        #expect(CreateLeagueWizardSupport.stepKind(seasonScope: .bowlSeasonOnly, step: 1) == .review)
        #expect(CreateLeagueWizardSupport.stepKind(seasonScope: .fullSeason, step: 1) == .rules)
    }

    @Test func resolvedRulesBowlOnlyUsesFactory() {
        var draft = GroupRules.default
        draft.pickMode = .straightUp
        let rules = CreateLeagueWizardSupport.resolvedRules(seasonScope: .bowlSeasonOnly, draft: draft)
        #expect(rules.isBowlSeasonOnly)
        #expect(rules.pickMode == .straightUp)
        #expect(rules.effectiveBowlSeason.isModeB)
        #expect(rules.resolvesPostseasonToFullBowlWeek)
    }

    @Test func resolvedRulesFullSeasonMarksScopeAndLock() {
        var draft = GroupRules.default
        draft.pickDeadline = .rolling
        let rules = CreateLeagueWizardSupport.resolvedRules(seasonScope: .fullSeason, draft: draft)
        #expect(rules.seasonScope == .fullSeason)
        #expect(rules.pickDeadline == .firstKickoff)
    }

    @Test func seasonScopeCreateCopyUsesBowlBonanzaNames() {
        #expect(SeasonScope.bowlSeasonOnly.createBowlSlateLabel == "Bowl Bonanza")
        #expect(SeasonScope.bowlSeasonOnly.createBowlModeLabel == "Every bowl game")
        #expect(SeasonScope.createSectionTitle == "Season format")
        #expect(!SeasonScope.bowlSeasonOnly.createOptionDetail.contains("Mode B"))
        #expect(!SeasonScope.bowlSeasonOnly.createOptionDetail.localizedCaseInsensitiveContains("rolling lock suggested"))
    }

    @Test func seasonScopeAnalyticsUsesRawValue() {
        #expect(CreateLeagueWizardSupport.seasonScopeAnalyticsValue(.bowlSeasonOnly) == "bowlSeasonOnly")
        #expect(CreateLeagueWizardSupport.seasonScopeAnalyticsValue(.fullSeason) == "fullSeason")
    }
}