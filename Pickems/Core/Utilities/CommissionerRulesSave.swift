import Foundation

/// Hybrid Save for Commissioner Settings: only Save-owned fields may be written;
/// `pickMode` and `pickDeadline` always come from the live group at save time.
enum CommissionerRulesSave {
    struct Snapshot: Equatable {
        var groupName: String
        var isPublic: Bool
        var commissionerOnlyInvites: Bool
        var rules: GroupRules
    }

    struct Dirty: Equatable {
        var groupName: Bool
        var isPublic: Bool
        var commissionerOnlyInvites: Bool
        var selectionMode: Bool
        var selectionsPerMember: Bool
        var slateSize: Bool
        var vetoEnabled: Bool
        var vetoVotesNeeded: Bool
        var defaultSelectionLock: Bool
        var allowLatePicks: Bool
        var latePickPenaltyWins: Bool
        var tieBreaker: Bool
        var allowConfidencePick: Bool
        var bowlSeason: Bool
        var seasonScope: Bool

        var hasAny: Bool {
            groupName || isPublic || commissionerOnlyInvites
                || selectionMode || selectionsPerMember || slateSize
                || vetoEnabled || vetoVotesNeeded || defaultSelectionLock
                || allowLatePicks || latePickPenaltyWins
                || tieBreaker || allowConfidencePick || bowlSeason
                || seasonScope
        }
    }

    static func dirty(baseline: Snapshot, draft: Snapshot) -> Dirty {
        let baseRules = baseline.rules
        let draftRules = draft.rules
        return Dirty(
            groupName: trimmed(baseline.groupName) != trimmed(draft.groupName),
            isPublic: baseline.isPublic != draft.isPublic,
            commissionerOnlyInvites: baseline.commissionerOnlyInvites != draft.commissionerOnlyInvites,
            selectionMode: baseRules.selectionMode != draftRules.selectionMode,
            selectionsPerMember: baseRules.selectionsPerMember != draftRules.selectionsPerMember,
            slateSize: baseRules.slateSize != draftRules.slateSize,
            vetoEnabled: baseRules.vetoEnabled != draftRules.vetoEnabled,
            vetoVotesNeeded: baseRules.vetoVotesNeeded != draftRules.vetoVotesNeeded,
            defaultSelectionLock: baseRules.defaultSelectionLock != draftRules.defaultSelectionLock,
            allowLatePicks: baseRules.allowLatePicks != draftRules.allowLatePicks,
            latePickPenaltyWins: baseRules.latePickPenaltyWins != draftRules.latePickPenaltyWins,
            tieBreaker: baseRules.tieBreaker != draftRules.tieBreaker,
            allowConfidencePick: baseRules.allowConfidencePick != draftRules.allowConfidencePick,
            bowlSeason: baseRules.bowlSeason != draftRules.bowlSeason,
            seasonScope: baseRules.seasonScope != draftRules.seasonScope
        )
    }

    static func snapshot(from group: PickemGroup) -> Snapshot {
        Snapshot(
            groupName: group.name,
            isPublic: group.isPublic,
            commissionerOnlyInvites: group.commissionerOnlyInvites == true,
            rules: group.rules
        )
    }

    /// Overlay dirty Save-owned rule fields onto `liveRules`. Immediate fields never come from `draftRules`.
    static func mergedRulesForSave(
        liveRules: GroupRules,
        draftRules: GroupRules,
        dirty: Dirty
    ) -> GroupRules {
        var merged = liveRules
        if dirty.selectionMode { merged.selectionMode = draftRules.selectionMode }
        if dirty.selectionsPerMember { merged.selectionsPerMember = draftRules.selectionsPerMember }
        if dirty.slateSize { merged.slateSize = draftRules.slateSize }
        if dirty.vetoEnabled { merged.vetoEnabled = draftRules.vetoEnabled }
        if dirty.vetoVotesNeeded { merged.vetoVotesNeeded = draftRules.vetoVotesNeeded }
        if dirty.defaultSelectionLock { merged.defaultSelectionLock = draftRules.defaultSelectionLock }
        if dirty.allowLatePicks { merged.allowLatePicks = draftRules.allowLatePicks }
        if dirty.latePickPenaltyWins { merged.latePickPenaltyWins = draftRules.latePickPenaltyWins }
        if dirty.tieBreaker { merged.tieBreaker = draftRules.tieBreaker }
        if dirty.allowConfidencePick { merged.allowConfidencePick = draftRules.allowConfidencePick }
        if dirty.bowlSeason {
            merged.bowlSeason = CommissionerBowlPoolSupport.bowlSeasonForRulesWrite(
                draftRules.effectiveBowlSeason
            )
        }
        if dirty.seasonScope {
            merged = CommissionerSeasonFormatSupport.rulesApplyingSeasonScopeChange(
                from: liveRules.seasonScope,
                to: draftRules.seasonScope,
                draftRules: merged
            )
        }
        // Immediate fields always from live — never draft.
        merged.pickMode = liveRules.pickMode
        merged.pickDeadline = liveRules.pickDeadline
        return CommissionerSeasonFormatSupport.normalizedRulesForSave(merged)
    }

    struct WritePlan: Equatable {
        var renameTo: String?
        var rulesPayload: GroupRules?
        var setPublic: Bool?
        var setCommissionerOnlyInvites: Bool?
    }

    static func writePlan(
        live: PickemGroup,
        baseline: Snapshot,
        draft: Snapshot,
        weeks: [WeekSummary] = []
    ) -> WritePlan? {
        var dirtyFlags = dirty(baseline: baseline, draft: draft)
        guard dirtyFlags.hasAny else { return nil }

        if dirtyFlags.seasonScope,
           CommissionerSeasonFormatSupport.seasonScopeSwitchGate(
               live: live.rules.seasonScope,
               draft: draft.rules.seasonScope,
               weeks: weeks
           ) == .blockedBecauseBowlContestStarted {
            dirtyFlags.seasonScope = false
        }

        var plan = WritePlan()
        let trimmed = trimmed(draft.groupName)
        if dirtyFlags.groupName, trimmed != live.name {
            plan.renameTo = trimmed
        }
        if dirtyFlags.isPublic {
            plan.setPublic = draft.isPublic
        }
        if dirtyFlags.commissionerOnlyInvites {
            plan.setCommissionerOnlyInvites = draft.commissionerOnlyInvites
        }
        let ruleDirty = dirtyFlags.hasRuleDirty
        if ruleDirty {
            plan.rulesPayload = mergedRulesForSave(
                liveRules: live.rules,
                draftRules: draft.rules,
                dirty: dirtyFlags
            )
        }
        if plan.renameTo == nil, plan.rulesPayload == nil,
           plan.setPublic == nil, plan.setCommissionerOnlyInvites == nil {
            return nil
        }
        return plan
    }

    private static func trimmed(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Keeps unsaved draft aligned with live immediate fields after a server write.
    static func syncImmediateFieldsFromLive(draft: inout GroupRules, live: GroupRules) {
        draft.pickMode = live.pickMode
        draft.pickDeadline = live.pickDeadline
        if live.pickDeadline.isRolling {
            draft.allowLatePicks = false
        }
    }
}

private extension CommissionerRulesSave.Dirty {
    var hasRuleDirty: Bool {
        selectionMode || selectionsPerMember || slateSize
            || vetoEnabled || vetoVotesNeeded || defaultSelectionLock
            || allowLatePicks || latePickPenaltyWins
            || tieBreaker || allowConfidencePick || bowlSeason
            || seasonScope
    }
}