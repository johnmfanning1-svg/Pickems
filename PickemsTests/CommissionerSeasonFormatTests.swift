import Foundation
import Testing
@testable import Pickems

private func sampleBowlWeek(
    id: String,
    slot: String,
    status: WeekStatus,
    lockedAt: Date? = nil
) -> WeekSummary {
    var week = WeekSummary(
        id: id,
        seasonYear: 2026,
        weekNumber: 1,
        status: status,
        slateSize: 1,
        selectionMode: .commissioner,
        selectionsPerMember: 1,
        nominationCount: 0,
        seasonType: CFBBowlSeason.postseasonSeasonType,
        bowlSlot: slot
    )
    week.lockedAt = lockedAt
    return week
}

struct CommissionerSeasonFormatSupportTests {
    @Test func hubSummaryBowlOnlyUsesBonanzaCopy() {
        let rules = GroupRules.bowlSeasonOnly()
        #expect(
            CommissionerSeasonFormatSupport.hubBowlSeasonSummary(rules: rules)
                == "Bowl season only · Every bowl game"
        )
        #expect(
            CommissionerSettingsHubCopy.bowlSeasonSummary(rules: rules)
                == "Bowl season only · Every bowl game"
        )
    }

    @Test func normalizedSavePreservesStandingsToggle() {
        var rules = GroupRules.bowlSeasonOnly()
        rules.bowlSeason?.countsTowardSeasonStandings = true
        let normalized = CommissionerSeasonFormatSupport.normalizedRulesForSave(rules)
        #expect(normalized.isBowlSeasonOnly)
        #expect(normalized.effectiveBowlSeason.isModeB)
        #expect(normalized.bowlSeason?.countsTowardSeasonStandings == true)
    }

    @Test func seasonScopeChangeToBowlOnlyAppliesModeB() {
        var draft = GroupRules.default
        draft.vetoEnabled = true
        let next = CommissionerSeasonFormatSupport.rulesApplyingSeasonScopeChange(
            from: .fullSeason,
            to: .bowlSeasonOnly,
            draftRules: draft
        )
        #expect(next.isBowlSeasonOnly)
        #expect(next.vetoEnabled)
        #expect(next.effectiveBowlSeason.isModeB)
    }

    @Test func commissionerCopyAvoidsModeLabels() {
        #expect(!SeasonScope.bowlSeasonOnly.commissionerReadOnlyDetail.localizedCaseInsensitiveContains("Mode"))
        #expect(!SeasonScope.bowlSeasonOnly.commissionerReadOnlyDetail.contains("Bowl 1"))
    }

    @Test func seasonScopeSwitchAllowedBeforeBowlContestStarts() {
        let selectionWeek = sampleBowlWeek(id: "2026-BOWL1", slot: "BOWL1", status: .selection)
        #expect(!CommissionerSeasonFormatSupport.bowlContestHasStarted(in: [selectionWeek]))
        #expect(
            CommissionerSeasonFormatSupport.seasonScopeSwitchGate(
                live: .fullSeason,
                draft: .bowlSeasonOnly,
                weeks: [selectionWeek]
            ) == .requiresConfirmation
        )
    }

    @Test func seasonScopeSwitchBlockedWhenBowlWeekPicking() {
        let picking = sampleBowlWeek(id: "2026-BOWL", slot: "BOWL", status: .picking)
        #expect(CommissionerSeasonFormatSupport.bowlContestHasStarted(in: [picking]))
        #expect(
            CommissionerSeasonFormatSupport.seasonScopeSwitchGate(
                live: .fullSeason,
                draft: .bowlSeasonOnly,
                weeks: [picking]
            ) == .blockedBecauseBowlContestStarted
        )
    }

    @Test func seasonScopeSwitchBlockedWhenBowl2Locked() {
        let locked = sampleBowlWeek(id: "2026-BOWL2", slot: "BOWL2", status: .locked)
        #expect(CommissionerSeasonFormatSupport.bowlContestHasStarted(in: [locked]))
    }
}

struct CommissionerSeasonFormatSaveTests {
    private func group(rules: GroupRules) -> PickemGroup {
        PickemGroup(
            id: "g1",
            name: "PPP",
            inviteCode: "ABCD12",
            commissionerId: "c1",
            memberIds: ["c1"],
            rules: rules,
            createdAt: Date(timeIntervalSince1970: 0),
            isPublic: false,
            commissionerOnlyInvites: nil,
            coordinators: nil
        )
    }

    @Test func vetoSaveKeepsBowlOnlyScope() {
        var liveRules = GroupRules.bowlSeasonOnly()
        let live = group(rules: liveRules)
        let baseline = CommissionerRulesSave.snapshot(from: live)
        var draft = baseline
        draft.rules.vetoEnabled = true

        let plan = CommissionerRulesSave.writePlan(live: live, baseline: baseline, draft: draft)
        #expect(plan?.rulesPayload?.isBowlSeasonOnly == true)
        #expect(plan?.rulesPayload?.vetoEnabled == true)
        #expect(plan?.rulesPayload?.effectiveBowlSeason.isModeB == true)
    }

    @Test func seasonScopeDirtyWritesBowlOnlyRules() {
        let live = group(rules: .default)
        let baseline = CommissionerRulesSave.snapshot(from: live)
        var draft = baseline
        draft.rules = CommissionerSeasonFormatSupport.rulesApplyingSeasonScopeChange(
            from: .fullSeason,
            to: .bowlSeasonOnly,
            draftRules: draft.rules
        )

        let plan = CommissionerRulesSave.writePlan(live: live, baseline: baseline, draft: draft)
        #expect(plan?.rulesPayload?.isBowlSeasonOnly == true)
        #expect(plan?.rulesPayload?.effectiveBowlSeason.isModeB == true)
    }

    @Test func seasonScopeSaveOmitsChangeWhenBowlContestStarted() {
        let live = group(rules: .default)
        let baseline = CommissionerRulesSave.snapshot(from: live)
        var draft = baseline
        draft.rules = CommissionerSeasonFormatSupport.rulesApplyingSeasonScopeChange(
            from: .fullSeason,
            to: .bowlSeasonOnly,
            draftRules: draft.rules
        )
        let pickingWeek = sampleBowlWeek(id: "2026-BOWL1", slot: "BOWL1", status: .picking)

        let plan = CommissionerRulesSave.writePlan(
            live: live,
            baseline: baseline,
            draft: draft,
            weeks: [pickingWeek]
        )
        #expect(plan?.rulesPayload?.isBowlSeasonOnly != true)
    }

    @Test func seasonScopeSwitchGateRequiresConfirmationNotImmediateSave() {
        #expect(
            CommissionerSeasonFormatSupport.seasonScopeSwitchGate(
                live: .fullSeason,
                draft: .bowlSeasonOnly,
                weeks: []
            ) == .requiresConfirmation
        )
    }

    @Test func effectiveBowlSeasonDrivesResolvedSettings() {
        var rules = GroupRules.default
        rules.seasonScope = .bowlSeasonOnly
        rules.bowlSeason = nil
        #expect(CFBBowlSeason.Settings.resolved(from: rules).isModeB)
        #expect(CFBBowlSeason.Settings.resolved(from: rules).isConfigured)
    }
}

struct CommissionerSeasonFormatSearchTests {
    @Test func seasonFormatQueryLandsInLeague() {
        let hit = CommissionerSettingsSearchIndex.results(query: "season format", isCommissioner: true)
            .first { $0.rowID == .leagueSeasonFormat }
        #expect(hit != nil)
        #expect(hit?.destination == .category(.league))
        #expect(hit?.breadcrumb == "League › Season format")
    }
}