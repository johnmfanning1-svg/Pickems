import Foundation
import Testing
@testable import Pickems

struct CommissionerBowlPoolSupportTests {
    private func espnGame(
        id: String,
        headline: String? = "Boca Raton Bowl",
        kickoff: Date = Date(timeIntervalSince1970: 1_735_300_000),
        homeId: String = "h1",
        awayId: String = "a1"
    ) -> ESPNGame {
        ESPNGame(
            id: id,
            espnEventId: id,
            competitionId: "c",
            homeTeamId: homeId,
            homeTeamName: "Home",
            homeTeamAbbreviation: "HOM",
            homeTeamLogoURL: nil,
            awayTeamId: awayId,
            awayTeamName: "Away",
            awayTeamAbbreviation: "AWY",
            awayTeamLogoURL: nil,
            kickoff: kickoff,
            spread: nil,
            spreadTeamId: nil,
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

    @Test func showsPoolForModeBOnly() {
        var full = CFBBowlSeason.Settings.default
        full.mode = .modeA
        full.isEnabled = true
        #expect(!CommissionerBowlPoolSupport.showsPoolConfiguration(settings: full, isBowlSeasonOnly: false))

        var modeB = CFBBowlSeason.Settings.default
        modeB.mode = .modeB
        modeB.isEnabled = true
        #expect(CommissionerBowlPoolSupport.showsPoolConfiguration(settings: modeB, isBowlSeasonOnly: false))

        #expect(CommissionerBowlPoolSupport.showsPoolConfiguration(settings: .modeBEveryBowlGame, isBowlSeasonOnly: true))
    }

    @Test func catalogRowsExcludePlayoffs() {
        let cfp = espnGame(id: "cfp", headline: "College Football Playoff Quarterfinal")
        let boca = espnGame(id: "boca", headline: "Boca Raton Bowl")
        let rows = CommissionerBowlPoolSupport.catalogRows(
            games: [cfp, boca],
            playoffEventIds: ["cfp"]
        )
        #expect(rows.count == 1)
        #expect(rows[0].espnEventId == "boca")
    }

    @Test func toggleSelectionOrderPreserved() {
        let first = CommissionerBowlPoolSupport.toggleSelection(
            eventId: "a",
            selected: true,
            pool: nil
        )
        let second = CommissionerBowlPoolSupport.toggleSelection(
            eventId: "b",
            selected: true,
            pool: first
        )
        #expect(second.nonPlayoffEventIds == ["a", "b"])
        let off = CommissionerBowlPoolSupport.toggleSelection(
            eventId: "a",
            selected: false,
            pool: second
        )
        #expect(off.nonPlayoffEventIds == ["b"])
    }

    @Test func bowlSeasonForRulesWriteClearsPoolWhenDisabled() {
        var settings = CFBBowlSeason.Settings.modeBEveryBowlGame
        settings.bowlPoolEnabled = false
        settings.pool = CFBBowlPlayoff.PoolRules(nonPlayoffEventIds: ["stale"], playoffInclusion: .all)
        let written = CommissionerBowlPoolSupport.bowlSeasonForRulesWrite(settings)
        #expect(!written.bowlPoolEnabled)
        #expect(written.pool == nil)
    }

    @Test func editGateBlocksAfterKickoff() {
        let week = CFBBowlSeason.makeWeekSummary(
            id: "2026-BOWL",
            slot: .bowlAll,
            rules: .default,
            memberCount: 4
        )
        let kicked = SlateGame(
            id: "g1",
            espnEventId: "g1",
            homeTeamId: "1",
            homeTeamName: "H",
            homeTeamAbbreviation: "H",
            homeTeamLogoURL: nil,
            awayTeamId: "2",
            awayTeamName: "A",
            awayTeamAbbreviation: "A",
            awayTeamLogoURL: nil,
            spread: 0,
            spreadTeamId: "1",
            kickoff: Date(timeIntervalSince1970: 0),
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil
        )
        let gate = CommissionerBowlPoolSupport.editGate(
            weeks: [week],
            slateGames: [kicked],
            anyMemberPickOnBowlWeek: false,
            bowlWeekDataObserved: true,
            now: Date(timeIntervalSince1970: 10)
        )
        #expect(gate == .lockedAfterFirstKickoff)
    }

    @Test func editGateBlocksWhenMemberPicked() {
        let week = CFBBowlSeason.makeWeekSummary(
            id: "2026-BOWL",
            slot: .bowlAll,
            rules: .default,
            memberCount: 4
        )
        var w = week
        w.status = .picking
        let gate = CommissionerBowlPoolSupport.editGate(
            weeks: [w],
            slateGames: [],
            anyMemberPickOnBowlWeek: true,
            bowlWeekDataObserved: true
        )
        #expect(gate == .lockedMemberPicksExist)
    }

    @Test func editGateFailsClosedWhenBowlWeekNotObserved() {
        let week = CFBBowlSeason.makeWeekSummary(
            id: "2026-BOWL",
            slot: .bowlAll,
            rules: .default,
            memberCount: 4
        )
        var picking = week
        picking.status = .picking
        let gate = CommissionerBowlPoolSupport.editGate(
            weeks: [picking],
            slateGames: [],
            anyMemberPickOnBowlWeek: false,
            bowlWeekDataObserved: false
        )
        #expect(gate == .lockedBowlWeekNotObserved)
        #expect(CommissionerBowlPoolSupport.editLockFooter(gate)?.contains("Open Bowl Bonanza") == true)
    }

    @Test func poolControlsEditableBeforeBowlWeekExists() {
        let gate = CommissionerBowlPoolSupport.editGate(
            weeks: [],
            slateGames: [],
            anyMemberPickOnBowlWeek: false,
            bowlWeekDataObserved: true
        )
        #expect(gate == .lockedNoBowlWeekYet)
        #expect(CommissionerBowlPoolSupport.poolControlsEditable(editGate: gate, canEdit: true))
        #expect(CommissionerBowlPoolSupport.editLockFooter(gate) != nil)
    }

    @Test func customPoolSaveRejectsEmptyContest() {
        var settings = CFBBowlSeason.Settings.modeBEveryBowlGame
        settings.bowlPoolEnabled = true
        settings.pool = CFBBowlPlayoff.PoolRules(nonPlayoffEventIds: [], playoffInclusion: .none)
        #expect(CommissionerBowlPoolSupport.customPoolSaveError(settings: settings) != nil)
        settings.pool?.playoffInclusion = .all
        #expect(CommissionerBowlPoolSupport.customPoolSaveError(settings: settings) == nil)
        settings.pool = CFBBowlPlayoff.PoolRules(nonPlayoffEventIds: ["boca"], playoffInclusion: .none)
        #expect(CommissionerBowlPoolSupport.customPoolSaveError(settings: settings) == nil)
    }

    @Test func inferredSeasonYearUsesBowlWeek() {
        let week = CFBBowlSeason.makeWeekSummary(
            id: "2026-BOWL",
            slot: .bowlAll,
            rules: .default,
            memberCount: 2
        )
        #expect(CommissionerBowlPoolSupport.inferredSeasonYear(in: [week]) == week.seasonYear)
    }

    @Test func hubPoolFragmentWhenCustom() {
        var settings = CFBBowlSeason.Settings.modeBEveryBowlGame
        settings.bowlPoolEnabled = true
        settings.pool = CFBBowlPlayoff.PoolRules(
            nonPlayoffEventIds: ["a", "b"],
            playoffInclusion: .none
        )
        #expect(CommissionerBowlPoolSupport.hubPoolFragment(settings: settings) == "2 bowls · No CFP")
    }

    @Test func effectiveBowlSeasonKeepsPoolOnBowlOnly() {
        var rules = GroupRules.bowlSeasonOnly()
        rules.bowlSeason = CFBBowlSeason.Settings.modeBEveryBowlGame
        rules.bowlSeason?.bowlPoolEnabled = true
        rules.bowlSeason?.pool = CFBBowlPlayoff.PoolRules(nonPlayoffEventIds: ["boca"], playoffInclusion: .all)
        #expect(rules.effectiveBowlSeason.bowlPoolEnabled)
        #expect(rules.effectiveBowlSeason.pool?.nonPlayoffEventIds == ["boca"])
    }

    @Test func rulesSaveUsesFullBowlSeasonPayload() {
        var liveRules = GroupRules.default
        var liveBowl = CFBBowlSeason.Settings.modeBEveryBowlGame
        liveBowl.bowlPoolEnabled = false
        liveRules.bowlSeason = liveBowl

        var draftRules = liveRules
        draftRules.bowlSeason = CommissionerBowlPoolSupport.enablingCustomPool(from: liveBowl)
        draftRules.bowlSeason?.pool?.nonPlayoffEventIds = ["boca"]

        let dirty = CommissionerRulesSave.Dirty(
            groupName: false,
            isPublic: false,
            commissionerOnlyInvites: false,
            selectionMode: false,
            selectionsPerMember: false,
            slateSize: false,
            vetoEnabled: false,
            vetoVotesNeeded: false,
            defaultSelectionLock: false,
            allowLatePicks: false,
            latePickPenaltyWins: false,
            tieBreaker: false,
            allowConfidencePick: false,
            bowlSeason: true,
            seasonScope: false
        )
        let merged = CommissionerRulesSave.mergedRulesForSave(
            liveRules: liveRules,
            draftRules: draftRules,
            dirty: dirty
        )
        #expect(merged.bowlSeason?.bowlPoolEnabled == true)
        #expect(merged.bowlSeason?.pool?.nonPlayoffEventIds == ["boca"])
    }

    @Test func searchIndexFindsPoolKeywords() {
        let hits = CommissionerSettingsSearchIndex.results(query: "playoff", isCommissioner: true)
        #expect(hits.contains { $0.rowID == .bowlPlayoff })
        let poolHits = CommissionerSettingsSearchIndex.results(query: "choose bowls", isCommissioner: true)
        #expect(poolHits.contains { $0.rowID == .bowlPoolScope })
        let allBowlsHits = CommissionerSettingsSearchIndex.results(query: "all bowls", isCommissioner: true)
        #expect(allBowlsHits.contains { $0.rowID == .bowlPoolScope })
    }

    @Test func catalogRowToggleEnabledOnlyWhenPoolEditable() {
        #expect(!CommissionerBowlPoolSupport.catalogRowToggleDisabled(poolEditable: true))
        #expect(CommissionerBowlPoolSupport.catalogRowToggleDisabled(poolEditable: false))
        #expect(CommissionerBowlPoolSupport.catalogRowOpacity(teamsPending: true) > 0.85)
        #expect(CommissionerBowlPoolSupport.catalogRowOpacity(teamsPending: false) == 1)
    }

    @Test func teamsPendingBowlCanBeStoredInCustomPool() {
        let tbd = espnGame(
            id: "tbd-bowl",
            homeId: "-1",
            awayId: "-2"
        )
        var home = tbd
        home.homeTeamName = "TBD"
        home.awayTeamName = "TBD"
        let rows = CommissionerBowlPoolSupport.catalogRows(games: [home], playoffEventIds: [])
        #expect(rows.count == 1)
        #expect(rows[0].teamsPending)

        let pool = CommissionerBowlPoolSupport.toggleSelection(
            eventId: "tbd-bowl",
            selected: true,
            pool: CFBBowlPlayoff.PoolRules(nonPlayoffEventIds: [], playoffInclusion: .all)
        )
        var settings = CommissionerBowlPoolSupport.enablingCustomPool(from: .modeBEveryBowlGame)
        settings.pool = pool
        let written = CommissionerBowlPoolSupport.bowlSeasonForRulesWrite(settings)
        #expect(written.pool?.nonPlayoffEventIds == ["tbd-bowl"])
    }

    @Test func customPoolPendingBowlDoesNotAffectShortSlateEligibleCount() {
        let named = espnGame(id: "named")
        let tbd = espnGame(id: "tbd", homeId: "-1", awayId: "a1")
        var pending = tbd
        pending.homeTeamName = "TBD"
        #expect(ShortSlateCap.eligibleGameCount(from: [named, pending]) == 1)

        var settings = CommissionerBowlPoolSupport.enablingCustomPool(from: .modeBEveryBowlGame)
        settings.pool = CommissionerBowlPoolSupport.toggleSelection(
            eventId: "tbd",
            selected: true,
            pool: settings.pool
        )
        #expect(settings.pool?.nonPlayoffEventIds.contains("tbd") == true)
        #expect(ShortSlateCap.eligibleGameCount(from: [named, pending]) == 1)
    }

    @Test func explainerPreviewStacksOnCommissionerSettingsWithoutReplacingAppSheet() {
        #expect(!CommissionerBowlPoolSupport.showsBowlExplainerPreviewButton(isCommissioner: false))
        #expect(CommissionerBowlPoolSupport.showsBowlExplainerPreviewButton(isCommissioner: true))
        #expect(!CommissionerBowlPoolSupport.bowlExplainerPreviewMarksSeenOnDismiss)

        let openSettings: AppSheet? = .commissionerSettings
        #expect(
            CommissionerBowlPoolSupport.appSheetAfterExplainerPreviewTap(from: openSettings)
                == .commissionerSettings
        )
        #expect(
            CommissionerDeadlinePresentation.route(
                for: CommissionerBowlPoolSupport.bowlExplainerPreviewRequest,
                settingsGroupId: "league",
                selectedGroupId: "league"
            ) == .bowlSeasonExplainerPreview
        )
        #expect(
            AppSheetRouting.nextPresented(
                current: .commissionerSettings,
                incoming: .bowlSeasonExplainer(markSeenOnDismiss: false),
                policy: .replace
            ) != .commissionerSettings
        )
    }
}