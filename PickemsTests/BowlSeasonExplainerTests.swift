import Foundation
import Testing
@testable import Pickems

struct BowlSeasonExplainerTests {
  private func isolatedDefaults() -> UserDefaults {
    let suite = "BowlSeasonExplainerTests.\(UUID().uuidString)"
    return UserDefaults(suiteName: suite)!
  }

  private func bowlWeek(id: String = "2026-BOWL") -> WeekSummary {
    WeekSummary(
      id: id,
      seasonYear: 2026,
      weekNumber: 1,
      status: .picking,
      slateSize: 1,
      selectionMode: .commissioner,
      selectionsPerMember: 1,
      nominationCount: 0,
      seasonType: CFBBowlSeason.postseasonSeasonType,
      bowlSlot: CFBBowlSeason.Slot.bowlAll.rawValue
    )
  }

  private func regularWeek() -> WeekSummary {
    WeekSummary(
      id: "2026-W7",
      seasonYear: 2026,
      weekNumber: 7,
      status: .picking,
      slateSize: 8,
      selectionMode: .member,
      selectionsPerMember: 1,
      nominationCount: 0
    )
  }

  private var catalogOpenDay: Date {
    var eastern = Calendar(identifier: .gregorian)
    eastern.timeZone = TimeZone(identifier: "America/New_York")!
    return eastern.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 16))!
  }

  private var beforeCatalog: Date {
    var eastern = Calendar(identifier: .gregorian)
    eastern.timeZone = TimeZone(identifier: "America/New_York")!
    return eastern.date(from: DateComponents(year: 2026, month: 10, day: 1))!
  }

  private var afterBowlSeasonWindow: Date {
    CFBBowlSeason.Slot.bowlAll.catalogEndExclusive.addingTimeInterval(86_400)
  }

  private func autoContext(
    userId: String? = "u1",
    rules: GroupRules? = .bowlSeasonOnly(),
    referenceWeek: WeekSummary? = nil,
    currentWeek: WeekSummary? = nil,
    now: Date = Date(),
    groupsLoaded: Bool = true,
    needsOnboarding: Bool = false
  ) -> BowlSeasonExplainer.AutoPresentContext {
    BowlSeasonExplainer.AutoPresentContext(
      userId: userId,
      needsOnboarding: needsOnboarding,
      groupsLoaded: groupsLoaded,
      rules: rules,
      referenceWeek: referenceWeek,
      currentWeek: currentWeek,
      now: now
    )
  }

  @Test func seenKeyIsPerUserAndSeasonYear() {
    let defaults = isolatedDefaults()
    #expect(BowlSeasonExplainer.seenKey(userId: "u1", seasonYear: 2026) != BowlSeasonExplainer.seenKey(userId: "u2", seasonYear: 2026))
    #expect(BowlSeasonExplainer.seenKey(userId: "u1", seasonYear: 2026) != BowlSeasonExplainer.seenKey(userId: "u1", seasonYear: 2025))
    BowlSeasonExplainer.markSeen(userId: "u1", seasonYear: 2026, defaults: defaults)
    #expect(BowlSeasonExplainer.isSeen(userId: "u1", seasonYear: 2026, defaults: defaults))
    #expect(!BowlSeasonExplainer.isSeen(userId: "u2", seasonYear: 2026, defaults: defaults))
  }

  @Test func shouldAutoPresentFalseWhenSeen() {
    let defaults = isolatedDefaults()
    let now = catalogOpenDay
    let seasonYear = CFBBowlSeason.canonicalSeasonYear(containing: now)
    BowlSeasonExplainer.markSeen(userId: "u1", seasonYear: seasonYear, defaults: defaults)
    #expect(!BowlSeasonExplainer.shouldAutoPresent(autoContext(now: now), defaults: defaults))
  }

  @Test func shouldAutoPresentFalseWithoutUserOrGroup() {
    let defaults = isolatedDefaults()
    #expect(!BowlSeasonExplainer.shouldAutoPresent(autoContext(userId: nil), defaults: defaults))
    #expect(!BowlSeasonExplainer.shouldAutoPresent(autoContext(rules: nil), defaults: defaults))
    #expect(!BowlSeasonExplainer.shouldAutoPresent(autoContext(groupsLoaded: false), defaults: defaults))
    #expect(!BowlSeasonExplainer.shouldAutoPresent(autoContext(needsOnboarding: true), defaults: defaults))
  }

  @Test func shouldAutoPresentFalseWhenBowlSeasonOff() {
    let defaults = isolatedDefaults()
    var rules = GroupRules.default
    rules.bowlSeason = CFBBowlSeason.Settings(
      mode: .modeA,
      isEnabled: false,
      pickCount: nil,
      countsTowardSeasonStandings: false,
      includesSecondWeek: false,
      suggestedRollingLock: true
    )
    #expect(!BowlSeasonExplainer.shouldAutoPresent(autoContext(rules: rules), defaults: defaults))
  }

  @Test func shouldAutoPresentFalseFullSeasonBeforeCatalog() {
    let defaults = isolatedDefaults()
    var rules = GroupRules.default
    rules.bowlSeason = .modeBEveryBowlGame
    let context = autoContext(
      rules: rules,
      currentWeek: regularWeek(),
      now: beforeCatalog
    )
    #expect(!BowlSeasonExplainer.shouldAutoPresent(context, defaults: defaults))
  }

  @Test func shouldAutoPresentTrueBowlOnlyBeforeCatalog() {
    let defaults = isolatedDefaults()
    #expect(BowlSeasonExplainer.shouldAutoPresent(autoContext(now: beforeCatalog), defaults: defaults))
  }

  @Test func shouldAutoPresentTrueWhenCatalogOpen() {
    let defaults = isolatedDefaults()
    var rules = GroupRules.default
    rules.bowlSeason = .modeBEveryBowlGame
    let context = autoContext(rules: rules, currentWeek: regularWeek(), now: catalogOpenDay)
    #expect(BowlSeasonExplainer.shouldAutoPresent(context, defaults: defaults))
  }

  @Test func shouldAutoPresentTrueOnBowlWeek() {
    let defaults = isolatedDefaults()
    var rules = GroupRules.default
    rules.bowlSeason = .modeBEveryBowlGame
    let context = autoContext(
      rules: rules,
      currentWeek: bowlWeek(),
      now: beforeCatalog
    )
    #expect(BowlSeasonExplainer.shouldAutoPresent(context, defaults: defaults))
  }

  @Test func copyBowlOnlyUsesBonanzaName() {
    let content = BowlSeasonExplainer.makeContent(rules: .bowlSeasonOnly(), pickMode: .ats)
    #expect(content.contestCards.count == 1)
    #expect(content.contestCards[0].title == CFBBowlSeason.userFacingBowlWeekName)
    #expect(content.intro.localizedCaseInsensitiveContains("Bowl Bonanza"))
  }

  @Test func copyModeBNoPoolMentionsEveryFBSBowl() {
    var rules = GroupRules.default
    rules.bowlSeason = .modeBEveryBowlGame
    let body = BowlSeasonExplainer.makeContent(rules: rules, pickMode: .ats).contestCards[0].body
    #expect(body.localizedCaseInsensitiveContains("Every FBS bowl"))
  }

  @Test func copyModeBPoolAllAndNone() {
    var rules = GroupRules.default
    rules.bowlSeason = .modeBEveryBowlGame
    rules.bowlSeason?.bowlPoolEnabled = true
    rules.bowlSeason?.pool = CFBBowlPlayoff.PoolRules(nonPlayoffEventIds: ["e1"], playoffInclusion: .all)
    let allBody = BowlSeasonExplainer.makeContent(rules: rules, pickMode: .ats).contestCards[0].body
    #expect(allBody.localizedCaseInsensitiveContains("Your commissioner chose which bowls"))
    #expect(allBody.localizedCaseInsensitiveContains("CFP games are included"))

    rules.bowlSeason?.pool?.playoffInclusion = .none
    let noneBody = BowlSeasonExplainer.makeContent(rules: rules, pickMode: .ats).contestCards[0].body
    #expect(noneBody.localizedCaseInsensitiveContains("CFP games are not part of this league"))
  }

  @Test func copyModeAWithAndWithoutSecondWeek() {
    var modeA = GroupRules.default
    modeA.bowlSeason = CFBBowlSeason.Settings(
      mode: .modeA,
      isEnabled: true,
      pickCount: 10,
      countsTowardSeasonStandings: false,
      includesSecondWeek: false,
      suggestedRollingLock: true
    )
    let single = BowlSeasonExplainer.makeContent(rules: modeA, pickMode: .ats)
    #expect(single.contestCards.count == 1)
    #expect(single.contestCards[0].title == CFBBowlSeason.userFacingBowlWeekName)

    modeA.bowlSeason?.includesSecondWeek = true
    let split = BowlSeasonExplainer.makeContent(rules: modeA, pickMode: .ats)
    #expect(split.contestCards.count == 2)
    #expect(split.contestCards[1].title == CFBBowlSeason.userFacingBowl2WeekName)
    #expect(split.intro.localizedCaseInsensitiveContains("two contests"))
  }

  @Test func copyATSAndStraightUpPickLines() {
    let rules = GroupRules.bowlSeasonOnly()
    let ats = BowlSeasonExplainer.makeContent(rules: rules, pickMode: .ats).picksCardBody
    let straight = BowlSeasonExplainer.makeContent(rules: rules, pickMode: .straightUp).picksCardBody
    #expect(ats.localizedCaseInsensitiveContains("covers the posted line"))
    #expect(straight.localizedCaseInsensitiveContains("outright winner"))
    #expect(straight.localizedCaseInsensitiveContains("Spreads stay hidden"))
  }

  @Test func copyStandingsOnAndOff() {
    let bowlOnly = BowlSeasonExplainer.makeContent(rules: .bowlSeasonOnly(), pickMode: .ats)
    #expect(bowlOnly.standingsLine.localizedCaseInsensitiveContains("full Bowl Bonanza record"))

    var modeB = GroupRules.default
    modeB.bowlSeason = .modeBEveryBowlGame
    let separate = BowlSeasonExplainer.makeContent(rules: modeB, pickMode: .ats)
    #expect(separate.standingsLine.localizedCaseInsensitiveContains("does not count toward the regular-season"))

    modeB.bowlSeason?.countsTowardSeasonStandings = true
    let included = BowlSeasonExplainer.makeContent(rules: modeB, pickMode: .ats)
    #expect(included.standingsLine.localizedCaseInsensitiveContains("count toward season standings"))
  }

  @Test func forbiddenStringsNeverAppear() {
    let forbidden = ["Mode A", "Mode B", "ESPN", "Bowl Mania", "BowlMania"]
    let corpus = BowlSeasonExplainer.allSampleCopyStrings().joined(separator: "\n")
    for word in forbidden {
      #expect(!corpus.contains(word))
    }
  }

  @Test func dismissMarksSeenSuppressesAutoPresent() {
    let defaults = isolatedDefaults()
    let now = catalogOpenDay
    BowlSeasonExplainer.markSeenForCurrentSeason(userId: "u1", now: now, defaults: defaults)
    #expect(BowlSeasonExplainer.isSeen(userId: "u1", seasonYear: CFBBowlSeason.canonicalSeasonYear(containing: now), defaults: defaults))
    #expect(!BowlSeasonExplainer.shouldAutoPresent(autoContext(now: now), defaults: defaults))
  }

  @Test func relevanceFalseAfterBowlEducationWindow() {
    let rules = GroupRules.bowlSeasonOnly()
    #expect(!BowlSeasonExplainer.isBowlContextRelevant(
      rules: rules,
      referenceWeek: nil,
      currentWeek: nil,
      now: afterBowlSeasonWindow
    ))
    #expect(!BowlSeasonExplainer.showsReopenControl(
      rules: rules,
      referenceWeek: nil,
      currentWeek: nil,
      now: afterBowlSeasonWindow
    ))
  }

  @Test func shouldAutoPresentFalseAfterBowlEducationWindow() {
    let defaults = isolatedDefaults()
    let context = autoContext(now: afterBowlSeasonWindow)
    #expect(!BowlSeasonExplainer.shouldAutoPresent(context, defaults: defaults))
  }

  @Test func copyFirstKickoffMentionsEarliestKickoff() {
    var rules = GroupRules.bowlSeasonOnly()
    rules.pickDeadline = .firstKickoff
    let body = BowlSeasonExplainer.makeContent(rules: rules, pickMode: .ats).picksCardBody
    #expect(body.localizedCaseInsensitiveContains("earliest kickoff on the week"))
    #expect(!body.localizedCaseInsensitiveContains("Other members' picks"))
  }

  @Test func copyRollingMentionsOtherMembersHiddenPicks() {
    var rules = GroupRules.bowlSeasonOnly()
    rules.pickDeadline = .rolling
    let body = BowlSeasonExplainer.makeContent(rules: rules, pickMode: .ats).picksCardBody
    #expect(body.localizedCaseInsensitiveContains("Other members' picks"))
  }

  @Test func catalogSelectionShowDayMatchesCatalogOpens() {
    let now = catalogOpenDay
    let label = BowlSeasonExplainer.catalogSelectionShowDayLabel(containing: now)
    let body = BowlSeasonExplainer.makeContent(rules: .bowlSeasonOnly(), pickMode: .ats, now: now)
      .contestCards[0].body
    #expect(body.contains(label))
    #expect(label.localizedCaseInsensitiveContains("December"))
  }
}