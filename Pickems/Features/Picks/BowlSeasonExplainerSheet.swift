import SwiftUI

struct BowlSeasonExplainerSheet: View {
  var markSeenOnDismiss: Bool
  @Environment(AppState.self) private var appState
  @Environment(\.dismiss) private var dismiss
  @Environment(\.themePalette) private var theme
  @State private var didRecordSeen = false

  private var content: BowlSeasonExplainer.Content {
    let rules = appState.groupService.selectedGroup?.rules ?? .default
    return BowlSeasonExplainer.makeContent(rules: rules, pickMode: appState.selectedPickMode)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: PickemsSpacing.lg) {
          Image(systemName: "american.football.fill")
            .font(.system(size: 40))
            .foregroundStyle(theme.accent)
            .accessibilityHidden(true)

          Text(content.title)
            .font(.title2.bold())
            .foregroundStyle(PickemsColors.textPrimary)

          Text(content.intro)
            .font(.subheadline)
            .foregroundStyle(PickemsColors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)

          ForEach(content.contestCards) { card in
            explainerCard(title: card.title, body: card.body)
          }

          explainerCard(title: content.picksCardTitle, body: content.picksCardBody)

          Text(content.standingsLine)
            .font(.subheadline)
            .foregroundStyle(PickemsColors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)

          if let armyNavy = content.optionalArmyNavyLine {
            Text(armyNavy)
              .font(.footnote)
              .foregroundStyle(PickemsColors.textSecondary)
              .fixedSize(horizontal: false, vertical: true)
          }

          PrimaryButton(title: content.ctaTitle) {
            dismiss()
          }
          .padding(.top, PickemsSpacing.sm)
        }
        .padding(PickemsSpacing.md)
      }
      .pickemsScreenBackground()
      .navigationBarTitleDisplayMode(.inline)
      .navigationTitle(BowlSeasonExplainer.sheetNavigationTitle)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
    .presentationDetents([.medium, .large])
    .onDisappear {
      recordSeenIfNeeded()
    }
  }

  private func explainerCard(title: String, body: String) -> some View {
    VStack(alignment: .leading, spacing: PickemsSpacing.sm) {
      Text(title)
        .font(.headline)
        .foregroundStyle(PickemsColors.textPrimary)
      Text(body)
        .font(.subheadline)
        .foregroundStyle(PickemsColors.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(PickemsSpacing.md)
    .background(PickemsColors.cardBackground)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(theme.accent.opacity(0.15), lineWidth: 1)
    }
    .accessibilityElement(children: .combine)
  }

  private func recordSeenIfNeeded() {
    guard markSeenOnDismiss, !didRecordSeen, let userId = appState.currentUserId else { return }
    didRecordSeen = true
    BowlSeasonExplainer.markSeenForCurrentSeason(userId: userId)
  }
}