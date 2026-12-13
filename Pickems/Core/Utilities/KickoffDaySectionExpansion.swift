import Foundation

/// Session expand / collapse for kickoff-day sections on the Pickems tab.
struct KickoffDaySectionExpansion: Equatable {
    private var collapsedOverrides: Set<String> = []
    private var expandedOverrides: Set<String> = []

    static func sectionKey(weekId: String, dayKey: String) -> String {
        "\(weekId)|\(dayKey)"
    }

    /// `true` when today's local calendar day is on or before the section's game day.
    static func defaultIsExpanded(
        gameDay: Date,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        let today = calendar.startOfDay(for: now)
        let sectionDay = calendar.startOfDay(for: gameDay)
        return today <= sectionDay
    }

    func isExpanded(
        sectionKey: String,
        gameDay: Date,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        if collapsedOverrides.contains(sectionKey) { return false }
        if expandedOverrides.contains(sectionKey) { return true }
        return Self.defaultIsExpanded(gameDay: gameDay, now: now, calendar: calendar)
    }

    mutating func toggle(
        sectionKey: String,
        gameDay: Date,
        now: Date,
        calendar: Calendar
    ) {
        let expanded = isExpanded(
            sectionKey: sectionKey,
            gameDay: gameDay,
            now: now,
            calendar: calendar
        )
        if expanded {
            collapsedOverrides.insert(sectionKey)
            expandedOverrides.remove(sectionKey)
        } else {
            expandedOverrides.insert(sectionKey)
            collapsedOverrides.remove(sectionKey)
        }
    }

    /// Applies one expand/collapse state to every listed section, using explicit overrides only.
    mutating func setAll(_ keys: Set<String>, expanded: Bool) {
        if expanded {
            for key in keys {
                expandedOverrides.insert(key)
                collapsedOverrides.remove(key)
            }
        } else {
            for key in keys {
                collapsedOverrides.insert(key)
                expandedOverrides.remove(key)
            }
        }
    }
}