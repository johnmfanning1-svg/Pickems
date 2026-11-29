import Foundation
import Testing
@testable import Pickems

struct BowlSeasonLeagueExperienceTests {
  private func bowlSlotWeek(id: String, slot: String, weekNumber: Int) -> WeekSummary {
    var week = bowlWeek(id: id)
    week.weekNumber = weekNumber
    week.bowlSlot = slot
    return week
  }

  private func bowlWeek(id: String = "2026-BOWL", status: WeekStatus = .selection) -> WeekSummary {
    WeekSummary(
      id: id,
      seasonYear: 2026,
      weekNumber: 1,
      status: status,
      slateSize: 1,
      selectionMode: .commissioner,
      selectionsPerMember: 1,
      nominationCount: 0,
      seasonType: CFBBowlSeason.postseasonSeasonType,
      bowlSlot: CFBBowlSeason.Slot.bowlAll.rawValue
    )
  }

  private var catalogOpenDay: Date {
    var eastern = Calendar(identifier: .gregorian)
    eastern.timeZone = TimeZone(identifier: "America/New_York")!
    return eastern.date(from: DateComponents(year: 2026, month: 12, day: 7))!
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

  @Test func filtersBowlOnlyWeekChipsDropBowl1AndBowl2() {
    let rules = GroupRules.bowlSeasonOnly()
    let weeks = [
      bowlWeek(),
      bowlWeek(id: "2026-BOWL1").changingBowlSlot("BOWL1"),
      bowlWeek(id: "2026-W7").changingWeekNumber(7)
    ]
    let filtered = BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(weeks, rules: rules)
    #expect(filtered.map(\.id) == ["2026-BOWL"])
  }

  @Test func filtersBowlOnlyWeekChipsUnchangedForFullSeasonRegularWeeks() {
    let rules = GroupRules.default
    let weeks = [bowlWeek(id: "2026-W7").changingWeekNumber(7)]
    #expect(BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(weeks, rules: rules) == weeks)
  }

  @Test func filtersModeBLeftoverBowl1AndBowl2Docs() {
    var rules = GroupRules.default
    rules.bowlSeason = .modeBEveryBowlGame
    let w15 = bowlWeek(id: "2026-W15").changingWeekNumber(15)
    let weeks = [
      w15,
      bowlWeek(id: "2026-BOWL"),
      bowlWeek(id: "2026-BOWL1").changingBowlSlot("BOWL1"),
      bowlSlotWeek(id: "2026-BOWL2", slot: "BOWL2", weekNumber: 2),
    ]
    let filtered = BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(weeks, rules: rules)
    #expect(filtered.map(\.id) == ["2026-W15", "2026-BOWL"])
    #expect(CFBBowlSeason.parseWeekId("2026-BOWL")?.slot.chipDateRange == "Dec 13-Jan 25")
  }

  @Test func filtersModeAWithSecondWeekKeepsBothBowlChips() {
    var rules = GroupRules.default
    rules.bowlSeason = CFBBowlSeason.Settings(
      mode: .modeA,
      isEnabled: true,
      pickCount: nil,
      countsTowardSeasonStandings: false,
      includesSecondWeek: true,
      suggestedRollingLock: true
    )
    let weeks = [
      bowlWeek(id: "2026-W15").changingWeekNumber(15),
      bowlWeek(id: "2026-BOWL1").changingBowlSlot("BOWL1"),
      bowlSlotWeek(id: "2026-BOWL2", slot: "BOWL2", weekNumber: 2),
      bowlWeek(id: "2026-BOWL"),
    ]
    let filtered = BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(weeks, rules: rules)
    #expect(filtered.map(\.id) == ["2026-W15", "2026-BOWL1", "2026-BOWL2"])
    #expect(CFBBowlSeason.parseWeekId("2026-BOWL1")?.slot.chipDateRange == "Dec 12-Jan 1")
    #expect(CFBBowlSeason.parseWeekId("2026-BOWL2")?.slot.chipDateRange == "Jan 2-Jan 25")
  }

  @Test func filtersModeANoSecondWeekDropsBowl2AndFullBowl() {
    var rules = GroupRules.default
    rules.bowlSeason = .default
    let weeks = [
      bowlWeek(id: "2026-BOWL1").changingBowlSlot("BOWL1"),
      bowlSlotWeek(id: "2026-BOWL2", slot: "BOWL2", weekNumber: 2),
      bowlWeek(id: "2026-BOWL"),
    ]
    let filtered = BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(weeks, rules: rules)
    #expect(filtered.map(\.id) == ["2026-BOWL1"])
  }

  @Test func modeBLeftoverBowl1DropsInSelectionKeepsInPickingLockedScored() {
    var rules = GroupRules.default
    rules.bowlSeason = .modeBEveryBowlGame
    let bowl1Selection = bowlWeek(id: "2026-BOWL1", status: .selection).changingBowlSlot("BOWL1")
    let bowl1Picking = bowlWeek(id: "2026-BOWL1", status: .picking).changingBowlSlot("BOWL1")
    let bowl1Locked = bowlWeek(id: "2026-BOWL1", status: .locked).changingBowlSlot("BOWL1")
    let bowl1Scored = bowlWeek(id: "2026-BOWL1", status: .scored).changingBowlSlot("BOWL1")
    let weeksSelection = [bowlWeek(), bowl1Selection]
    #expect(
      BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(weeksSelection, rules: rules)
        .map(\.id) == ["2026-BOWL"]
    )
    let weeksActive = [bowlWeek(), bowl1Picking, bowl1Locked, bowl1Scored]
    #expect(
      BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(weeksActive, rules: rules)
        .map(\.id) == ["2026-BOWL", "2026-BOWL1", "2026-BOWL1", "2026-BOWL1"]
    )
  }

  @Test func filtersBowlSeasonDisabledDropsPostseasonChipsKeepsW15() {
    var rules = GroupRules.default
    rules.bowlSeason = CFBBowlSeason.Settings(
      mode: .modeA,
      isEnabled: false,
      pickCount: nil,
      countsTowardSeasonStandings: false,
      includesSecondWeek: false,
      suggestedRollingLock: true
    )
    let weeks = [
      bowlWeek(id: "2026-W15").changingWeekNumber(15),
      bowlWeek(id: "2026-BOWL1").changingBowlSlot("BOWL1"),
      bowlWeek(id: "2026-BOWL"),
    ]
    let filtered = BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(weeks, rules: rules)
    #expect(filtered.map(\.id) == ["2026-W15"])
  }

  @Test func bowlDisabledDropsBowlWeekInSelectionKeepsWhenPickingOrLocked() {
    var rules = GroupRules.default
    rules.bowlSeason = CFBBowlSeason.Settings(
      mode: .modeA,
      isEnabled: false,
      pickCount: nil,
      countsTowardSeasonStandings: false,
      includesSecondWeek: false,
      suggestedRollingLock: true
    )
    let bowlPicking = bowlWeek(id: "2026-BOWL1", status: .picking).changingBowlSlot("BOWL1")
    let bowlLocked = bowlWeek(id: "2026-BOWL", status: .locked)
    let dropped = [
      bowlWeek(id: "2026-W15").changingWeekNumber(15),
      bowlWeek(id: "2026-BOWL1", status: .selection).changingBowlSlot("BOWL1"),
    ]
    #expect(
      BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(dropped, rules: rules)
        .map(\.id) == ["2026-W15"]
    )
    let kept = [bowlPicking, bowlLocked]
    #expect(
      BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(kept, rules: rules).map(\.id)
        == ["2026-BOWL1", "2026-BOWL"]
    )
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

  @Test func lateJoinBannerHiddenForCommissionerAfterCatalog() {
    let rules = GroupRules.bowlSeasonOnly()
    let joinedLate = catalogOpenDay.addingTimeInterval(86_400)
    #expect(
      !BowlSeasonLeagueExperience.showsLateJoinBanner(
        rules: rules,
        week: bowlWeek(status: .picking),
        isCommissioner: true,
        memberJoinedAt: joinedLate,
        now: catalogOpenDay
      )
    )
  }

  @Test func lateJoinBannerHiddenForOnTimeMemberDuringSelection() {
    let rules = GroupRules.bowlSeasonOnly()
    let joinedOnTime = catalogOpenDay.addingTimeInterval(-86_400)
    #expect(
      !BowlSeasonLeagueExperience.showsLateJoinBanner(
        rules: rules,
        week: bowlWeek(status: .selection),
        isCommissioner: false,
        memberJoinedAt: joinedOnTime,
        now: catalogOpenDay
      )
    )
  }

  @Test func lateJoinBannerShownAfterFirstKickoff() {
    let rules = GroupRules.bowlSeasonOnly()
    let kickoff = catalogOpenDay.addingTimeInterval(3_600)
    let joinedAfterKick = kickoff.addingTimeInterval(60)
    var week = bowlWeek(status: .picking)
    week.gameKickoffs = ["g1": kickoff]
    #expect(
      BowlSeasonLeagueExperience.showsLateJoinBanner(
        rules: rules,
        week: week,
        isCommissioner: false,
        memberJoinedAt: joinedAfterKick,
        now: joinedAfterKick
      )
    )
  }

  @Test func lateJoinBannerShownWhenWeekLockedForLateJoiner() {
    let rules = GroupRules.bowlSeasonOnly()
    let lockedAt = catalogOpenDay.addingTimeInterval(86_400)
    let joinedAfterLock = lockedAt.addingTimeInterval(60)
    var week = bowlWeek(status: .locked)
    week.lockedAt = lockedAt
    #expect(
      BowlSeasonLeagueExperience.showsLateJoinBanner(
        rules: rules,
        week: week,
        isCommissioner: false,
        memberJoinedAt: joinedAfterLock,
        now: joinedAfterLock
      )
    )
  }

  @Test func lateJoinBannerHiddenWhenLockedButJoinedBeforeLockWithoutKickoffs() {
    let rules = GroupRules.bowlSeasonOnly()
    let lockedAt = catalogOpenDay.addingTimeInterval(86_400)
    let joinedOnTime = lockedAt.addingTimeInterval(-86_400)
    var week = bowlWeek(status: .locked)
    week.lockedAt = lockedAt
    #expect(
      !BowlSeasonLeagueExperience.showsLateJoinBanner(
        rules: rules,
        week: week,
        isCommissioner: false,
        memberJoinedAt: joinedOnTime,
        now: lockedAt.addingTimeInterval(120)
      )
    )
  }

  @Test func lateJoinBannerDismissKeyIsPerUserAndGroup() {
    let keyA = BowlSeasonLeagueExperience.lateJoinBannerDismissedKey(userId: "u1", groupId: "g1")
    let keyB = BowlSeasonLeagueExperience.lateJoinBannerDismissedKey(userId: "u2", groupId: "g1")
    #expect(keyA != keyB)
    BowlSeasonLeagueExperience.dismissLateJoinBanner(userId: "u1", groupId: "g1")
    #expect(BowlSeasonLeagueExperience.isLateJoinBannerDismissed(userId: "u1", groupId: "g1"))
    #expect(!BowlSeasonLeagueExperience.isLateJoinBannerDismissed(userId: "u2", groupId: "g1"))
    UserDefaults.standard.removeObject(forKey: keyA)
  }

  @Test func januaryBowlOnlyWeekLabelsUseBowlBonanza() {
    let rules = GroupRules.bowlSeasonOnly()
    let week = bowlWeek()
    #expect(BowlSeasonLeagueExperience.heroSubtitleWeekFragment(week: week, rules: rules) == "Bowl Bonanza")
    #expect(BowlSeasonLeagueExperience.seasonStandingsSubtitle(rules: rules, showBowlSegment: false) == "Bowl Bonanza standings")
  }

  @Test func bowlBonanzaLeaderboardSubtitleMatchesSeasonTone() {
    let rules = GroupRules.default
    #expect(
      BowlSeasonLeagueExperience.seasonStandingsSubtitle(rules: rules, showBowlSegment: true)
        == "Bowl season standings"
    )
    #expect(
      BowlSeasonLeagueExperience.seasonStandingsSubtitle(rules: rules, showBowlSegment: false)
        == "Season standings"
    )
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