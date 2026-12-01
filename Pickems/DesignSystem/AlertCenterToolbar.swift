import SwiftUI

struct AlertCenterToolbarButton: View {
    var unreadCount: Int
    var present: () -> Void

    var body: some View {
        Button {
            PickemsHaptics.lightImpact()
            PickemsPresentation.afterTap(present)
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: unreadCount > 0 ? "bell.badge.fill" : "bell")
                    .font(.subheadline)
                    .imageScale(.small)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .symbolRenderingMode(.hierarchical)
                if unreadCount > 0 {
                    Text(unreadBadgeText)
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(PickemsColors.warning)
                        .clipShape(Capsule())
                        .offset(x: 6, y: -5)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.borderless)
        .controlSize(.mini)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Opens the in-app alert center")
    }

    private var unreadBadgeText: String {
        unreadCount > 99 ? "99+" : "\(unreadCount)"
    }

    private var accessibilityLabel: String {
        if unreadCount > 0 {
            return "Alerts, \(unreadCount) unread"
        }
        return "Alerts"
    }
}