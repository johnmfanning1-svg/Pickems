import SwiftUI
import UIKit

extension View {
    @ViewBuilder
    func pickemsNarrowSegmentedLabel(_ enabled: Bool) -> some View {
        if enabled {
            self
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        } else {
            self
        }
    }
}

struct PlayoffScopePicker: View {
    static let pickemsCardsStorageKey = "pickems.cardsPlayoffScope"
    static let pickemsCardsDefaultScope: PickemsPlayoffScope = .all

    @Binding var scope: PickemsPlayoffScope
    /// Shares one row with `DensityPicker` on the Pickems list (fits iPhone SE content width).
    var pickemsAccessoryRow = false

    var body: some View {
        Picker("Game filter", selection: $scope) {
            Text("All")
                .pickemsNarrowSegmentedLabel(pickemsAccessoryRow)
                .tag(PickemsPlayoffScope.all)
            Text("Playoffs")
                .pickemsNarrowSegmentedLabel(pickemsAccessoryRow)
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
    static let minimumSegmentTitleScale: CGFloat = 0.8
    static let narrowSegmentTitles = ["All", "Playoffs", "Comfortable", "Dense"]

    /// Each segmented control gets half the row minus `PickemsSpacing.xxs` between them.
    static func perSegmentTitleWidth(contentWidth: CGFloat = sectionHeaderContentWidth) -> CGFloat {
        let pickerSpan = (contentWidth - PickemsSpacing.xxs) / 2
        return max(pickerSpan / 2 - 6, 1)
    }

    static func segmentTitleNaturalWidth(_ title: String, dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        let base = UIFont.systemFont(ofSize: 13, weight: .regular)
        let scaled = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: base)
        let sized = dynamicTypeSize.scaledUIFont(from: scaled)
        return (title as NSString).size(withAttributes: [.font: sized]).width
    }

    static func segmentTitlesFitAtNarrowWidth(dynamicTypeSize: DynamicTypeSize) -> Bool {
        let segmentWidth = perSegmentTitleWidth()
        return narrowSegmentTitles.allSatisfy { title in
            segmentTitleNaturalWidth(title, dynamicTypeSize: dynamicTypeSize) * minimumSegmentTitleScale
                <= segmentWidth + 0.5
        }
    }
}

private extension DynamicTypeSize {
    func scaledUIFont(from font: UIFont) -> UIFont {
        switch self {
        case .xLarge:
            return font.withSize(font.pointSize * 1.12)
        case .xxLarge:
            return font.withSize(font.pointSize * 1.2)
        case .xxxLarge:
            return font.withSize(font.pointSize * 1.32)
        default:
            return font
        }
    }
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