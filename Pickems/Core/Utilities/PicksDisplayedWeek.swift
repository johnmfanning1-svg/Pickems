import Foundation

/// Which week Selections vs Pickems should render while `GroupService.currentWeek` is shared.
enum PicksDisplayedWeek {
    /// Pickems week chips and pinning: hide future weeks except open bowl slates (picking and beyond).
    static func isHiddenOnPickems(week: WeekSummary, isFuture: Bool) -> Bool {
        isFuture && (!CFBBowlSeason.isBowlWeek(week) || week.status == .selection)
    }

    /// True when Selections → Pickems via "Make Pickems" should keep the pinned week.
    static func canCarryWeekFromSelectionsToPickems(for week: WeekSummary, isFuture: Bool) -> Bool {
        !isHiddenOnPickems(week: week, isFuture: isFuture)
    }

    /// Empty state on Selections when `week.skipsSelection` (Week 0, pick-all weeks, Mode B bowl slate).
    static func selectionsSkipSelectionTitle(for week: WeekSummary) -> String {
        if CFBBowlSeason.isBowlWeek(week), week.status == .selection {
            return "Bowl Bonanza slate coming soon"
        }
        return "Slate is set"
    }

    static func selectionsSkipSelectionIcon(for week: WeekSummary) -> String {
        if CFBBowlSeason.isBowlWeek(week), week.status == .selection {
            return "hourglass"
        }
        return "checkmark.circle.fill"
    }

    /// Selections skip-selection empty state: hide Pickems CTA until the bowl slate is open on Pickems.
    static func showsMakePickemsFromSelectionsSkip(for week: WeekSummary, isFuture: Bool) -> Bool {
        canCarryWeekFromSelectionsToPickems(week: week, isFuture: isFuture)
    }

    static func selectionsSkipSelectionMessage(for week: WeekSummary) -> String {
        if CFBBowlSeason.isBowlWeek(week) {
            if week.status == .selection {
                return "Bowl Bonanza uses a commissioner slate. Pickems open once the slate is ready."
            }
            return "Your commissioner set the Bowl Bonanza slate. Head to Pickems to make your picks."
        }
        if CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week) {
            return "Every eligible game is on the slate. Head to Pickems to make your picks."
        }
        return "Week 0 is the eight Saturday openers. Head to Pickems to make your picks."
    }

    /// Pickems never shows a future week, even if Selections still has one pinned.
    static func resolve(
        current: WeekSummary?,
        hideFuture: Bool,
        available: [WeekSummary],
        activeWeekId: String?,
        isFuture: (WeekSummary) -> Bool
    ) -> WeekSummary? {
        guard let current else { return nil }
        guard hideFuture, isFuture(current) else { return current }
        if let activeWeekId, let match = available.first(where: { $0.id == activeWeekId }) {
            return match
        }
        return available.last(where: { !isFuture($0) }) ?? current
    }
}
