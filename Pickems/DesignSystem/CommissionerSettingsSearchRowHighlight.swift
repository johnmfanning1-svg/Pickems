import SwiftUI

/// Search jump highlight — wash + leading accent bar. No presentations attached.
struct CommissionerSettingsSearchRowHighlight: ViewModifier {
    let rowID: CommissionerSettingsSearchIndex.RowID
    let activeID: CommissionerSettingsSearchIndex.RowID?

    @Environment(\.themePalette) private var theme

    func body(content: Content) -> some View {
        content
            .id(rowID)
            .listRowBackground(rowBackground)
            .overlay(alignment: .leading) {
                if activeID == rowID {
                    Capsule()
                        .fill(theme.accent)
                        .frame(width: 3)
                        .padding(.vertical, 6)
                }
            }
    }

    private var rowBackground: Color {
        if activeID == rowID {
            return theme.accent.opacity(0.14)
        }
        return PickemsColors.cardBackground
    }
}

extension View {
    func commissionerSearchHighlight(
        _ rowID: CommissionerSettingsSearchIndex.RowID,
        active activeID: CommissionerSettingsSearchIndex.RowID?
    ) -> some View {
        modifier(CommissionerSettingsSearchRowHighlight(rowID: rowID, activeID: activeID))
    }
}