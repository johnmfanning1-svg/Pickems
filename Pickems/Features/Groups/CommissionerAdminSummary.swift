import Foundation

/// Right-side summaries for the condensed rows in Commissioner Settings
/// (Selections, Slate, Members). Pure so the copy is unit tested.
enum CommissionerAdminSummary {
    /// Members who have made all their Selections, e.g. "3/12 in".
    static func selections(memberIds: [String], nominations: [Nomination], perMember: Int) -> String {
        let done: Int = memberIds.filter { (memberId: String) in
            SubmissionRoster.selectionProgress(
                nominations: nominations,
                memberId: memberId,
                perMember: perMember
            ).status == .submitted
        }.count
        return "\(done)/\(memberIds.count) in"
    }

    /// "12 games" / "1 game".
    static func slate(gameCount: Int) -> String {
        "\(gameCount) game\(gameCount == 1 ? "" : "s")"
    }

    /// Everyone in the league, commissioner included.
    static func members(count: Int) -> String {
        "\(max(count, 0))"
    }

    /// Members who submitted Pickems, e.g. "3/10 in".
    static func pickems(
        members: [GroupMember],
        submissions: [PickSubmission],
        slateSize: Int
    ) -> String {
        let rows = SubmissionRoster.rows(
            members: members,
            submissions: submissions,
            slateSize: slateSize
        )
        let done = SubmissionRoster.submittedCount(in: rows)
        return "\(done)/\(members.count) in"
    }

    /// Row summary for a deadline that is already set. Nil means prompt mode
    /// ("Set Selection Deadline" / "Set Pickems Deadline") instead of a value row.
    static func deadlineValue(_ date: Date?, locked: Bool = false) -> String? {
        guard let date else { return nil }
        let label = PickDeadlineCalculator.lockTimeLabel(for: date)
        if locked {
            return "Locked · \(label)"
        }
        return label
    }

    /// Selection deadline row. Nil while Selections are open and no deadline is set
    /// (the screen shows "Set Selection Deadline" instead). Closed weeks use the
    /// same static copy as the deadline card, never a countdown.
    static func selectionDeadlineSummary(
        week: WeekSummary,
        rules: GroupRules? = nil,
        now: Date = Date()
    ) -> String? {
        switch SelectionDeadlineDisplayResolver.resolve(week: week, rules: rules, now: now) {
        case .open(let deadline):
            return deadlineValue(deadline)
        case .openFromLeagueDefault(let deadline):
            let label = PickDeadlineCalculator.lockTimeLabel(for: deadline)
            return "League default · \(label)"
        case .locked(let copy):
            return copy.compact
        case .needsDeadline, nil:
            return nil
        }
    }
}

/// What the Selection Deadline row in Commissioner Settings should be.
///
/// A stored deadline is an editor row (the lock time, or "Locked" once
/// Selections close). The set-deadline prompt is only the unset case.
enum CommissionerSelectionDeadlineRow: Equatable {
    case editor(String)
    case setPrompt
    case hidden

    static func resolve(week: WeekSummary, rules: GroupRules? = nil, now: Date = Date()) -> Self {
        if WeekTransition.canReopenSelections(week) {
            return .hidden
        }
        switch SelectionDeadlineDisplayResolver.resolve(week: week, rules: rules, now: now) {
        case .open, .openFromLeagueDefault, .locked:
            guard let summary = CommissionerAdminSummary.selectionDeadlineSummary(
                week: week,
                rules: rules,
                now: now
            ) else {
                return .hidden
            }
            return .editor(summary)
        case .needsDeadline:
            let prompt = WorkspaceDeadlineDisplay.commissionerPrompt(
                kind: .selections,
                week: week,
                rules: rules,
                isCommissioner: true,
                now: now
            )
            return prompt == .selections ? .setPrompt : .hidden
        case nil:
            return .hidden
        }
    }
}
