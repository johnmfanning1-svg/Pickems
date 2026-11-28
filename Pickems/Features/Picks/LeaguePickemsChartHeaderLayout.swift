import CoreGraphics
import SwiftUI
#if DEBUG
import UIKit
#endif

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

#if DEBUG
// MARK: - UIKit anchors (unit tests traverse `UIView.accessibilityIdentifier`)

final class LeaguePickemsChartHeaderAnchorView: UIView {}

struct LeaguePickemsChartHeaderLayoutAnchor: UIViewRepresentable {
    let identifier: String

    func makeUIView(context: Context) -> LeaguePickemsChartHeaderAnchorView {
        let view = LeaguePickemsChartHeaderAnchorView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        view.accessibilityIdentifier = identifier
        return view
    }

    func updateUIView(_ uiView: LeaguePickemsChartHeaderAnchorView, context: Context) {
        uiView.accessibilityIdentifier = identifier
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: LeaguePickemsChartHeaderAnchorView,
        context: Context
    ) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }
}

private struct LeaguePickemsChartHeaderLayoutAnchorModifier: ViewModifier {
    let identifier: String

    func body(content: Content) -> some View {
        content.background {
            LeaguePickemsChartHeaderLayoutAnchor(identifier: identifier)
        }
    }
}
#endif

extension View {
    @ViewBuilder
    func leaguePickemsChartHeaderLayoutAnchor(_ identifier: String) -> some View {
#if DEBUG
        modifier(LeaguePickemsChartHeaderLayoutAnchorModifier(identifier: identifier))
#else
        self
#endif
    }
}