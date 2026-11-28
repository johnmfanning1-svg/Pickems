import Foundation

/// Hub category row summaries and toolbar mode — pure for unit tests.
enum CommissionerSettingsHubCopy {
    enum Category: String, Hashable, Identifiable {
        case league
        case scoringAndPicks
        case weeklyDefaults
        case membersAndRoles
        case bowlSeason

        var id: String { rawValue }

        var title: String {
            switch self {
            case .league: return "League"
            case .scoringAndPicks: return "Scoring & Picks"
            case .weeklyDefaults: return "Weekly defaults"
            case .membersAndRoles: return "Members & Roles"
            case .bowlSeason: return "Bowl Season"
            }
        }
    }

    enum ToolbarMode: Equatable {
        case coordinatorDone
        case commissionerDone
        case commissionerDirty
    }

    static func toolbarMode(isCommissioner: Bool, hasUnsavedEdits: Bool) -> ToolbarMode {
        if !isCommissioner { return .coordinatorDone }
        return hasUnsavedEdits ? .commissionerDirty : .commissionerDone
    }

    static func leagueSummary(group: PickemGroup) -> String {
        let visibility = group.isPublic ? "Public" : "Private"
        return "\(group.name) · \(visibility) · \(group.inviteCode)"
    }

    static func scoringSummary(rules: GroupRules) -> String {
        var parts = [rules.pickMode.displayName]
        if rules.allowConfidencePick {
            parts.append("Confidence")
        }
        return parts.joined(separator: " · ")
    }

    static func weeklyDefaultsSummary(rules: GroupRules) -> String {
        let who: String
        switch rules.selectionMode {
        case .member:
            who = "Members × \(rules.selectionsPerMember)"
        case .commissioner:
            who = "\(rules.slateSize) games/week"
        }
        let lock = rules.pickDeadline.isRolling ? "Rolling" : "First kickoff"
        return "\(who) · \(lock)"
    }

    static func membersAndRolesSummary(group: PickemGroup, members: [GroupMember]) -> String {
        let count = max(group.memberCount, members.count)
        let coordinators = LeagueRolePolicy.activeCoordinators(in: group)
        let oc = coordinatorName(coordinators.oc, members: members)
        let dc = coordinatorName(coordinators.dc, members: members)
        if oc == nil, dc == nil {
            return "\(count) · OC/DC none"
        }
        var parts = ["\(count)"]
        if let oc { parts.append("OC \(oc)") }
        if let dc { parts.append("DC \(dc)") }
        return parts.joined(separator: " · ")
    }

    static func bowlSeasonSummary(rules: GroupRules) -> String {
        let settings = CFBBowlSeason.Settings.resolved(from: rules)
        guard settings.isConfigured else { return "Off" }
        let mode = settings.mode.commissionerLabel
        if settings.mode == .modeA, settings.includesSecondWeek {
            return "\(mode) · \(CFBBowlSeason.userFacingBowl2WeekName)"
        }
        return mode
    }

    private static func coordinatorName(_ id: String?, members: [GroupMember]) -> String? {
        guard let id else { return nil }
        return members.first { $0.id == id }?.displayName
    }
}

/// This Week card action visibility (Skip Selections and related).
enum CommissionerWeekActionEligibility {
    static func showsSkipSelections(buttonTitle: String?, canOperateWeek: Bool) -> Bool {
        guard canOperateWeek, let title = buttonTitle, !title.isEmpty else { return false }
        return true
    }
}

struct CommissionerManagePickemsHubRoute: Identifiable, Hashable {
    var weekId: String
    var id: String { weekId }
}