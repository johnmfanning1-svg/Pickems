import SwiftUI

/// League header alert bell: matches search hit target, centered-title balance.
enum AlertCenterToolbarLayout {
    static let accessoryHitSizePoints = 44
    static let accessoryHitSize = CGFloat(accessoryHitSizePoints)
    static let bellPointSizePoints = 23
    static let bellPointSize = CGFloat(bellPointSizePoints)
    static let badgeFontSize = CGFloat(10)
    static let badgeMinWidth = CGFloat(18)
}

struct AlertCenterToolbarButton: View {
    var unreadCount: Int
    var present: () -> Void

    @Environment(\.themePalette) private var theme

    var body: some View {
        Button {
            PickemsHaptics.lightImpact()
            PickemsPresentation.afterTap(present)
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "bell")
                    .font(.system(size: AlertCenterToolbarLayout.bellPointSize, weight: .medium))
                    .foregroundStyle(PickemsColors.textSecondary)
                    .symbolRenderingMode(.hierarchical)
                    .frame(
                        width: AlertCenterToolbarLayout.accessoryHitSize,
                        height: AlertCenterToolbarLayout.accessoryHitSize
                    )
                if let badgeText = AlertCenterLogic.toolbarUnreadBadgeText(for: unreadCount) {
                    Text(badgeText)
                        .font(.system(size: AlertCenterToolbarLayout.badgeFontSize, weight: .bold).monospacedDigit())
                        .foregroundStyle(theme.onAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 5)
                        .frame(minWidth: AlertCenterToolbarLayout.badgeMinWidth)
                        .padding(.vertical, 2)
                        .background(theme.accent)
                        .clipShape(Capsule(style: .continuous))
                        .offset(x: 10, y: 2)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Opens the in-app alert center")
    }

    private var accessibilityLabel: String {
        if unreadCount > 0 {
            return "Alerts, \(unreadCount) unread"
        }
        return "Alerts"
    }
}

/// Trailing nav-bar alert bell. Same placement and chrome as `HelpToolbarItem`.
struct AlertCenterToolbarItem: ToolbarContent {
    var unreadCount: Int
    var present: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            AlertCenterToolbarButton(unreadCount: unreadCount, present: present)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}
