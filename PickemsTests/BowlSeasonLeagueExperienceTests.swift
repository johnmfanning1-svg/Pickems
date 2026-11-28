import Foundation
import Testing
@testable import Pickems

struct BowlSeasonLeagueExperienceTests {
  private func bowlWeek(id: String = "2026-BOWL") -> WeekSummary {
    WeekSummary(
      id: id,
      seasonYear: 2026,
      weekNumber: 1,
      status: .selection,
      slateSize: 1,
      selectionMode: .commissioner,
      selectionsPerMember: 1,
      nominationCount: 0,
      seasonType: CFBBowlSeason.postseasonSeasonType,
      bowlSlot: CFBBowlSeason.Slot.bowlAll.rawValue
    )
  }

  @Test func bowlOnlyHidesSplitBowlLeaderboardSegment() {
    let rules = GroupRules.bowlSeasonOnly()
    #expect(!BowlSeasonLeagueExperience.showsBowlLeaderboardSegment(rules: rules))
    #expect(!LeaderboardScope.showsBowlScope(rules: rules))
  }

  @Test func fullSeasonModeBStillShowsBowlSegmentWhenConfigured() {
    var rules = GroupRules.default
    rules.bowlSeason = .modeBEveryBowlGame
    #expect(BowlSeasonLeagueExperience.showsBowlLeaderboardSegment(rules: rules))
  }

  @Test func memberWeekChipsDropBowl1AndBowl2ForBowlOnly() {
    let rules = GroupRules.bowlSeasonOnly()
  let weeks = [
      bowlWeek(),
      bowlWeek(id: "2026-BOWL1").changingBowlSlot("BOWL1"),
      bowlWeek(id: "2026-W7").changingWeekNumber(7)
    ]
    let filtered = BowlSeasonLeagueExperience.memberWeekChips(from: weeks, rules: rules)
    #expect(filtered.map(\.id) == ["2026-BOWL"])
  }

  @Test func memberWeekChipsUnchangedForFullSeason() {
    let rules = GroupRules.default
    let weeks = [bowlWeek(id: "2026-W7").changingWeekNumber(7)]
    #expect(BowlSeasonLeagueExperience.memberWeekChips(from: weeks, rules: rules) == weeks)
  }

  @Test func pickModeBowlOnlyFooterDoesNotAssumeSpreadOnEveryGame() {
    let ats = BowlSeasonLeagueExperience.pickModeCreateFooter(
      pickMode: .ats,
      bowlSeasonOnly: true
    )
    #expect(!ats.localizedCaseInsensitiveContains("point spread."))
    #expect(ats.localizedCaseInsensitiveContains("when a line"))
    #expect(!BowlSeasonLeagueExperience.pickModeCreateFooter(pickMode: .ats, bowlSeasonOnly: false).contains("when a line"))
  }

  @Test func lateJoinBannerAfterCatalogOpens() {
    let rules = GroupRules.bowlSeasonOnly()
    var eastern = Calendar(identifier: .gregorian)
    eastern.timeZone = TimeZone(identifier: "America/New_York")!
    let afterCatalog = eastern.date(from: DateComponents(year: 2026, month: 12, day: 7))!
    #expect(
      BowlSeasonLeagueExperience.showsLateJoinBanner(
        rules: rules,
        week: bowlWeek(),
        now: afterCatalog
      )
    )
  }

  @Test func januaryBowlOnlyWeekLabelsUseBowlBonanza() {
    let rules = GroupRules.bowlSeasonOnly()
    let week = bowlWeek()
    #expect(BowlSeasonLeagueExperience.heroSubtitleWeekFragment(week: week, rules: rules) == "Bowl Bonanza")
    #expect(BowlSeasonLeagueExperience.seasonStandingsSubtitle(rules: rules, showBowlSegment: false) == "Bowl Bonanza standings")
  }
}

private extension WeekSummary {
  func changingWeekNumber(_ number: Int) -> WeekSummary {
    var copy = self
    copy.id = "2026-W\(number)"
    copy.weekNumber = number
    copy.seasonType = 2
    copy.bowlSlot = nil
    return copy
  }

  func changingBowlSlot(_ slot: String) -> WeekSummary {
    var copy = self
    copy.bowlSlot = slot
    return copy
  }
}