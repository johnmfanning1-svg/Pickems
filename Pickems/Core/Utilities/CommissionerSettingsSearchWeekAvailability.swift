import Foundation

/// Which This Week search rows exist for the current week (pure, testable).
enum CommissionerSettingsSearchWeekAvailability {
    struct Context: Equatable {
        var week: WeekSummary?
        var adminWeekReadyForWrites: Bool
        var canOperateWeek: Bool
        var skipSelectionsVisible: Bool
        var selectionDeadlineVisible: Bool
        var pickemsDeadlineVisible: Bool
        var lockRemainingVisible: Bool
        var reopenSelectionsVisible: Bool
        var reopenPickemsVisible: Bool
        var managePickemsVisible: Bool
        var selectionsVisible: Bool
        var slateVisible: Bool
        var resolveTiesVisible: Bool
    }

    static let thisWeekRowIDs: Set<CommissionerSettingsSearchIndex.RowID> = [
        .thisWeekSelectionDeadline, .thisWeekPickemsDeadline, .thisWeekLockRemaining,
        .thisWeekReopenSelections, .thisWeekReopenPickems, .thisWeekSkipSelections,
        .thisWeekManagePickems, .thisWeekSelections, .thisWeekSlate, .thisWeekResolveTies,
    ]

    static func availableThisWeekRows(_ context: Context) -> Set<CommissionerSettingsSearchIndex.RowID> {
        guard context.week != nil, context.adminWeekReadyForWrites else { return [] }
        var rows = Set<CommissionerSettingsSearchIndex.RowID>()
        if context.selectionDeadlineVisible { rows.insert(.thisWeekSelectionDeadline) }
        if context.pickemsDeadlineVisible { rows.insert(.thisWeekPickemsDeadline) }
        if context.lockRemainingVisible { rows.insert(.thisWeekLockRemaining) }
        if context.reopenSelectionsVisible { rows.insert(.thisWeekReopenSelections) }
        if context.reopenPickemsVisible { rows.insert(.thisWeekReopenPickems) }
        if context.skipSelectionsVisible, context.canOperateWeek { rows.insert(.thisWeekSkipSelections) }
        if context.managePickemsVisible { rows.insert(.thisWeekManagePickems) }
        if context.selectionsVisible { rows.insert(.thisWeekSelections) }
        if context.slateVisible { rows.insert(.thisWeekSlate) }
        if context.resolveTiesVisible { rows.insert(.thisWeekResolveTies) }
        return rows
    }

    static func filterResults(
        _ results: [CommissionerSettingsSearchIndex.Result],
        availableThisWeekRows: Set<CommissionerSettingsSearchIndex.RowID>
    ) -> [CommissionerSettingsSearchIndex.Result] {
        results.filter { hit in
            guard Self.thisWeekRowIDs.contains(hit.rowID) else { return true }
            return availableThisWeekRows.contains(hit.rowID)
        }
    }

    /// Mirrors `CommissionerWeekAdminSections` row visibility for search filtering.
    static func makeContext(
        week: WeekSummary?,
        group: PickemGroup,
        adminWeekReadyForWrites: Bool,
        canOperateWeek: Bool,
        skipSelectionsVisible: Bool,
        canManageSelections: Bool,
        canShowSlate: Bool,
        resolveTiesVisible: Bool
    ) -> Context {
        guard let week else {
            return Context(
                week: nil,
                adminWeekReadyForWrites: false,
                canOperateWeek: canOperateWeek,
                skipSelectionsVisible: false,
                selectionDeadlineVisible: false,
                pickemsDeadlineVisible: false,
                lockRemainingVisible: false,
                reopenSelectionsVisible: false,
                reopenPickemsVisible: false,
                managePickemsVisible: false,
                selectionsVisible: false,
                slateVisible: false,
                resolveTiesVisible: false
            )
        }
        let rules = group.rules
        let selectionResolved = CommissionerSelectionDeadlineRow.resolve(week: week, rules: rules)
        let selectionDeadlineVisible = adminWeekReadyForWrites
            && !week.skipsSelection
            && selectionResolved != .hidden
        let pickemsOpen = WeekTransition.arePickemsOpen(week)
        let lockRemainingVisible = adminWeekReadyForWrites
            && pickemsOpen
            && week.isRollingLock
            && week.status != .locked
        let pickemsDeadlineVisible = adminWeekReadyForWrites
            && pickemsOpen
            && week.status != .locked
            && !week.isRollingLock
        let reopenPickemsVisible = adminWeekReadyForWrites && week.status == .locked
        let reopenSelectionsVisible = adminWeekReadyForWrites
            && !week.skipsSelection
            && WeekTransition.canReopenSelections(week)
        return Context(
            week: week,
            adminWeekReadyForWrites: adminWeekReadyForWrites,
            canOperateWeek: canOperateWeek,
            skipSelectionsVisible: skipSelectionsVisible,
            selectionDeadlineVisible: selectionDeadlineVisible,
            pickemsDeadlineVisible: pickemsDeadlineVisible,
            lockRemainingVisible: lockRemainingVisible,
            reopenSelectionsVisible: reopenSelectionsVisible,
            reopenPickemsVisible: reopenPickemsVisible,
            managePickemsVisible: adminWeekReadyForWrites && pickemsOpen,
            selectionsVisible: canManageSelections,
            slateVisible: canShowSlate,
            resolveTiesVisible: resolveTiesVisible
        )
    }
}