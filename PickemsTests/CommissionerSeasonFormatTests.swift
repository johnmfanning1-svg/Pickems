import Foundation
import Testing
@testable import Pickems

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