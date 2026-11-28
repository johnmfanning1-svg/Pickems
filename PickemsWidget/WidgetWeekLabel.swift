import Foundation

/// Bowl week copy for the widget extension (keep in sync with `CFBBowlSeason.userFacingBowlWeekName`).
enum WidgetWeekLabel {
    static let bowlBonanza = "Bowl Bonanza"
    /// Keep in sync with `CFBBowlSeason.userFacingBowl2WeekName`.
    static let bowl2Label = "New Year's Six & CFP"

    static func display(weekId: String?, weekNumber: Int, weekLabel: String? = nil) -> String {
        if let weekLabel, !weekLabel.isEmpty { return weekLabel }
        if let weekId, let bowl = bowlFallbackLabel(for: weekId) { return bowl }
        return "Week \(weekNumber)"
    }

    static func shortEyebrow(weekId: String?, weekNumber: Int, weekLabel: String? = nil) -> String {
        if let weekLabel, !weekLabel.isEmpty, weekLabel != "Week \(weekNumber)" {
            return weekLabel
        }
        if let weekId, let bowl = bowlFallbackLabel(for: weekId) { return bowl }
        return "Wk \(weekNumber)"
    }

    static func liveActivityWeekLine(
        weekId: String,
        weekNumber: Int,
        weekLabel: String = ""
    ) -> String {
        let trimmed = weekLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let bowl = bowlFallbackLabel(for: weekId) { return bowl }
        return "W\(weekNumber)"
    }

    private static func bowlFallbackLabel(for weekId: String) -> String? {
        guard isBowlWeekId(weekId) else { return nil }
        if weekId.hasSuffix("-BOWL2") { return bowl2Label }
        return bowlBonanza
    }

    private static func isBowlWeekId(_ id: String) -> Bool {
        id.range(of: #"^\d{4}-BOWL\d*$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

extension StandingsSnapshot {
    var userFacingWeekTitle: String {
        WidgetWeekLabel.display(weekId: weekId, weekNumber: weekNumber, weekLabel: weekLabel)
    }

    var shortWeekEyebrow: String {
        WidgetWeekLabel.shortEyebrow(weekId: weekId, weekNumber: weekNumber, weekLabel: weekLabel)
    }
}