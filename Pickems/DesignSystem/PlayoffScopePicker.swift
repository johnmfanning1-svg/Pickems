import SwiftUI

struct PlayoffScopePicker: View {
    static let pickemsCardsStorageKey = "pickems.cardsPlayoffScope"
    static let pickemsCardsDefaultScope: PickemsPlayoffScope = .all

    @Binding var scope: PickemsPlayoffScope
    /// Shares one row with `DensityPicker` on the Pickems list (fits iPhone SE content width).
    var pickemsAccessoryRow = false

    var body: some View {
        Picker("Game filter", selection: $scope) {
            Text("All")
                .segmentedLabel(fitsNarrowRow: pickemsAccessoryRow)
                .tag(PickemsPlayoffScope.all)
            Text("Playoffs")
                .segmentedLabel(fitsNarrowRow: pickemsAccessoryRow)
                .tag(PickemsPlayoffScope.playoffs)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: pickemsAccessoryRow ? .infinity : 148)
        .labelsHidden()
        .accessibilityLabel("Game filter")
        .accessibilityValue(scope == .playoffs ? "Playoffs" : "All")
        .accessibilityHint("All shows every game. Playoffs shows only playoff games.")
    }
}

/// All vs Playoffs filter for the Pickems game list (same persistence pattern as `DensityPicker`).
enum PickemsPlayoffScope: String, CaseIterable, Equatable {
    case all
    case playoffs

    static let pickemsCardsStorageKey = PlayoffScopePicker.pickemsCardsStorageKey
    static let pickemsCardsDefaultScope = PlayoffScopePicker.pickemsCardsDefaultScope

    static func storedScope(
        forKey key: String = pickemsCardsStorageKey,
        default defaultValue: PickemsPlayoffScope = pickemsCardsDefaultScope,
        defaults: UserDefaults = .standard
    ) -> PickemsPlayoffScope {
        guard let raw = defaults.string(forKey: key),
              let value = PickemsPlayoffScope(rawValue: raw) else {
            return defaultValue
        }
        return value
    }

    static func storeScope(
        _ scope: PickemsPlayoffScope,
        forKey key: String = pickemsCardsStorageKey,
        defaults: UserDefaults = .standard
    ) {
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

/// Submit / incomplete-pick flows always key off the full slate, not the playoff display filter.
enum PickemsPlayoffScopeSubmitPolicy {
    static func openGamesForSubmit(
        slateGames: [SlateGame],
        isGameLocked: (SlateGame) -> Bool,
        allowsPicks: (SlateGame) -> Bool
    ) -> [SlateGame] {
        slateGames.filter { !isGameLocked($0) && allowsPicks($0) }
    }

    static func openPickProgress(
        draftPicks: [String: String],
        openGames: [SlateGame],
        slateGames: [SlateGame]
    ) -> (openPicked: Int, openTotal: Int, slateTotal: Int) {
        let openIds = Set(openGames.map(\.id))
        let openPicked = draftPicks.keys.filter { openIds.contains($0) }.count
        return (openPicked, openGames.count, slateGames.count)
    }

    static func hasIncompletePickems(
        draftPicks: [String: String],
        openGames: [SlateGame]
    ) -> Bool {
        let openIds = Set(openGames.map(\.id))
        guard !openIds.isEmpty else { return false }
        return openIds.contains { draftPicks[$0] == nil }
    }
}

enum PickemsCardsAccessoryRowLayout {
    /// Screen width 375 minus `PickemsSectionHeader` horizontal padding (2 × 16).
    static let sectionHeaderContentWidth: CGFloat = 343
    static let accessibilityIdentifier = "pickems-cards-accessory-row"
}

/// Playoff scope (leading) and density (trailing) on one row in the Spread Pickems header.
struct PickemsCardsAccessoryRow: View {
    @Binding var playoffScope: PickemsPlayoffScope
    @Binding var isDense: Bool
    var densityAccessibilityLabel: String
    var densityHint: String

    var body: some View {
        HStack(spacing: PickemsSpacing.xxs) {
            PlayoffScopePicker(scope: $playoffScope, pickemsAccessoryRow: true)
                .frame(maxWidth: .infinity)
            DensityPicker(
                isDense: $isDense,
                accessibilityLabel: densityAccessibilityLabel,
                hint: densityHint,
                pickemsAccessoryRow: true
            )
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier(PickemsCardsAccessoryRowLayout.accessibilityIdentifier)
    }
}

private extension Text {
    @ViewBuilder
    func segmentedLabel(fitsNarrowRow: Bool) -> some View {
        if fitsNarrowRow {
            self
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        } else {
            self
        }
    }
}

#if DEBUG
enum PickemsCardsAccessoryRowRenderer {
    @MainActor
    static func render(
        playoffScope: PickemsPlayoffScope,
        isDense: Bool,
        colorScheme: ColorScheme,
        width: CGFloat = PickemsCardsAccessoryRowLayout.sectionHeaderContentWidth,
        dynamicTypeSize: DynamicTypeSize = .medium
    ) -> UIImage? {
        let view = PickemsCardsAccessoryRow(
            playoffScope: .constant(playoffScope),
            isDense: .constant(isDense),
            densityAccessibilityLabel: "Pickems density",
            densityHint: "Dense shows more games on screen. Comfortable shows the larger cards."
        )
        .padding(.horizontal, PickemsSpacing.md)
        .background(PickemsColors.background)
        .environment(\.colorScheme, colorScheme)
        .environment(\.dynamicTypeSize, dynamicTypeSize)
        .frame(width: width + (PickemsSpacing.md * 2))

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.uiImage
    }
}
#endif