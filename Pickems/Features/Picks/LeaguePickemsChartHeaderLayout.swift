import CoreGraphics

/// Placement rules for league Pickems chart header accessories (expand / share).
enum LeaguePickemsChartHeaderLayout {
    enum Row: Equatable {
        case densityPicker
        case colorKeyChips
    }

    enum Accessory: Equatable {
        case expand
        case share
    }

    struct Placement: Equatable {
        let showsExpand: Bool
        let showsShare: Bool

        func row(for accessory: Accessory) -> Row? {
            LeaguePickemsChartHeaderLayout.row(
                for: accessory,
                showsExpand: showsExpand,
                showsShare: showsShare
            )
        }

        func shows(_ accessory: Accessory) -> Bool {
            row(for: accessory) != nil
        }
    }

    static let densityRowAccessibilityId = "leaguePickemsChart.header.densityRow"
    static let colorKeyRowAccessibilityId = "leaguePickemsChart.header.colorKeyRow"
    static let expandAccessibilityId = "leaguePickemsChart.header.expand"
    static let shareAccessibilityId = "leaguePickemsChart.header.share"

    static let accessoryHitSizePoints = 44

    static var accessoryHitSize: CGFloat { CGFloat(accessoryHitSizePoints) }

    static func placement(
        allowsExpand: Bool,
        hasExpandHandler: Bool,
        allowsShare: Bool
    ) -> Placement {
        Placement(
            showsExpand: allowsExpand && hasExpandHandler,
            showsShare: allowsShare
        )
    }

    /// Returns the row that vertically centers `accessory`, or nil when it is hidden.
    static func row(for accessory: Accessory, showsExpand: Bool, showsShare: Bool) -> Row? {
        switch accessory {
        case .expand:
            return showsExpand ? .densityPicker : nil
        case .share:
            return showsShare ? .colorKeyChips : nil
        }
    }
}