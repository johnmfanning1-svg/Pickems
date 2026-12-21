import SwiftUI

/// All vs Playoffs filter for the Pickems game list (same persistence pattern as `DensityPicker`).
enum PickemsPlayoffScope: String, CaseIterable, Equatable {
    case all
    case playoffs
}

struct PlayoffScopePicker: View {
    static let pickemsCardsStorageKey = "pickems.cardsPlayoffScope"
    static let pickemsCardsDefaultScope: PickemsPlayoffScope = .all

    @Binding var scope: PickemsPlayoffScope

    var body: some View {
        Picker("Game filter", selection: $scope) {
            Text("All").tag(PickemsPlayoffScope.all)
            Text("Playoffs").tag(PickemsPlayoffScope.playoffs)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 148)
        .labelsHidden()
        .accessibilityLabel("Game filter")
        .accessibilityValue(scope == .playoffs ? "Playoffs" : "All")
        .accessibilityHint("All shows every game. Playoffs shows only playoff games.")
    }
}

/// Reads and writes the same `UserDefaults` keys `AppStorage` uses for `PlayoffScopePicker`.
enum PickemsPlayoffScopePreferenceStore {
    static func scope(
        forKey key: String,
        default defaultValue: PickemsPlayoffScope,
        defaults: UserDefaults = .standard
    ) -> PickemsPlayoffScope {
        guard let raw = defaults.string(forKey: key),
              let value = PickemsPlayoffScope(rawValue: raw) else {
            return defaultValue
        }
        return value
    }

    static func setScope(_ scope: PickemsPlayoffScope, forKey key: String, defaults: UserDefaults = .standard) {
        defaults.set(scope.rawValue, forKey: key)
    }
}

enum PickemsPlayoffScopeFiltering {
    static func filteredGames(_ games: [SlateGame], scope: PickemsPlayoffScope) -> [SlateGame] {
        switch scope {
        case .all:
            return games
        case .playoffs:
            return games.filter { $0.isPlayoff == true }
        }
    }

    static var playoffsEmptyMessage: String { "No playoff games on this slate." }
}

/// Playoff scope (leading) and density (trailing) on one row in the Spread Pickems header.
struct PickemsCardsAccessoryRow: View {
    @Binding var playoffScope: PickemsPlayoffScope
    @Binding var isDense: Bool
    var densityAccessibilityLabel: String
    var densityHint: String

    var body: some View {
        HStack(spacing: 8) {
            PlayoffScopePicker(scope: $playoffScope)
            Spacer(minLength: 4)
            DensityPicker(
                isDense: $isDense,
                accessibilityLabel: densityAccessibilityLabel,
                hint: densityHint
            )
        }
        .frame(maxWidth: 366)
    }
}

#if DEBUG
enum PickemsCardsAccessoryRowRenderer {
    @MainActor
    static func render(
        playoffScope: PickemsPlayoffScope,
        isDense: Bool,
        colorScheme: ColorScheme,
        width: CGFloat = 366
    ) -> UIImage? {
        let view = PickemsCardsAccessoryRow(
            playoffScope: .constant(playoffScope),
            isDense: .constant(isDense),
            densityAccessibilityLabel: "Pickems density",
            densityHint: "Dense shows more games on screen. Comfortable shows the larger cards."
        )
        .padding(12)
        .background(PickemsColors.background)
        .environment(\.colorScheme, colorScheme)
        .frame(width: width)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.uiImage
    }
}
#endif