import SwiftUI

struct BowlSeasonExplainerButton: View {
  @Environment(AppState.self) private var appState
  @Environment(\.themePalette) private var theme

  var body: some View {
    Button {
      appState.present(.bowlSeasonExplainer(markSeenOnDismiss: false), policy: .replace)
    } label: {
      Label(BowlSeasonExplainer.reopenControlTitle, systemImage: "info.circle")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(theme.accent)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(.plain)
    .accessibilityHint("Explains Bowl Bonanza, picks, and lock rules.")
  }
}