import Foundation
import Testing
@testable import Pickems

struct CommissionerRulesSaveTests {
    private func group(named: String = "PPP", rules: GroupRules = .default) -> PickemGroup {
        PickemGroup(
            id: "g1",
            name: named,
            inviteCode: "ABCD12",
            commissionerId: "c1",
            memberIds: ["c1", "m2"],
            rules: rules,
            createdAt: Date(timeIntervalSince1970: 0),
            isPublic: false,
            commissionerOnlyInvites: nil,
            coordinators: nil
        )
    }

    @Test func cleanDraftProducesNoWritePlan() {
        let live = group()
        let snapshot = CommissionerRulesSave.snapshot(from: live)
        #expect(CommissionerRulesSave.writePlan(live: live, baseline: snapshot, draft: snapshot) == nil)
    }

    @Test func dirtyVetoIncludesSaveOwnedFieldsOnly() {
        var liveRules = GroupRules.default
        liveRules.pickMode = .straightUp
        liveRules.pickDeadline = .rolling
        let live = group(rules: liveRules)
        let baseline = CommissionerRulesSave.snapshot(from: live)
        var draft = baseline
        draft.rules.vetoEnabled = true

        let plan = CommissionerRulesSave.writePlan(live: live, baseline: baseline, draft: draft)
        #expect(plan?.rulesPayload != nil)
        #expect(plan?.rulesPayload?.vetoEnabled == true)
        #expect(plan?.rulesPayload?.pickMode == .straightUp)
        #expect(plan?.rulesPayload?.pickDeadline == .rolling)
    }

    @Test func mergedRulesNeverTakesStalePickModeFromDraft() {
        var liveRules = GroupRules.default
        liveRules.pickMode = .straightUp
        var draftRules = liveRules
        draftRules.pickMode = .ats
        draftRules.vetoEnabled = true

        let dirty = CommissionerRulesSave.Dirty(
            groupName: false,
            isPublic: false,
            commissionerOnlyInvites: false,
            selectionMode: false,
            selectionsPerMember: false,
            slateSize: false,
            vetoEnabled: true,
            vetoVotesNeeded: false,
            defaultSelectionLock: false,
            allowLatePicks: false,
            latePickPenaltyWins: false,
            tieBreaker: false,
            allowConfidencePick: false,
            bowlSeason: false,
            seasonScope: false
        )
        let merged = CommissionerRulesSave.mergedRulesForSave(
            liveRules: liveRules,
            draftRules: draftRules,
            dirty: dirty
        )
        #expect(merged.pickMode == .straightUp)
        #expect(merged.vetoEnabled == true)
    }
}

struct CommissionerSettingsHubToolbarTests {
    @Test func toolbarModes() {
        #expect(
            CommissionerSettingsHubCopy.toolbarMode(isCommissioner: false, hasUnsavedEdits: true)
                == .coordinatorDone
        )
        #expect(
            CommissionerSettingsHubCopy.toolbarMode(isCommissioner: true, hasUnsavedEdits: false)
                == .commissionerDone
        )
        #expect(
            CommissionerSettingsHubCopy.toolbarMode(isCommissioner: true, hasUnsavedEdits: true)
                == .commissionerDirty
        )
    }
}

struct CommissionerWeekActionEligibilityTests {
    @Test func skipSelectionsMirrorsTitleAndCanOperate() {
        #expect(!CommissionerWeekActionEligibility.showsSkipSelections(buttonTitle: nil, canOperateWeek: true))
        #expect(!CommissionerWeekActionEligibility.showsSkipSelections(buttonTitle: "Skip", canOperateWeek: false))
        #expect(CommissionerWeekActionEligibility.showsSkipSelections(buttonTitle: "Skip", canOperateWeek: true))
    }
}