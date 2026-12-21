import SwiftUI

/// Segmented Comfortable / Dense control shared by the league chart and the Pickems list.
///
/// Each surface keeps its own `AppStorage` key. The chart defaults to Dense; Pickems cards
/// default to Comfortable so today's game cards stay the first-run look.
struct DensityPicker: View {
    static let leagueChartStorageKey = "leaguePickems.chartIsDense"
    static let pickemsCardsStorageKey = "pickems.cardsAreDense"
    /// Chart opens Dense, matching the previous `@AppStorage` default.
    static let leagueChartDefaultsDense = true
    /// Pickems cards open Comfortable.
    static let pickemsCardsDefaultDense = false

    @Binding var isDense: Bool
    var accessibilityLabel: String
    var hint: String
    /// Shares one row with `PlayoffScopePicker` on the Pickems list (fits iPhone SE content width).
    var pickemsAccessoryRow = false

    var body: some View {
        Picker(accessibilityLabel, selection: $isDense) {
            Text("Comfortable").tag(false)
                .segmentedPickerLabel(fitsNarrowRow: pickemsAccessoryRow)
            Text("Dense").tag(true)
                .segmentedPickerLabel(fitsNarrowRow: pickemsAccessoryRow)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: pickemsAccessoryRow ? .infinity : 210)
        .labelsHidden()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isDense ? "Dense" : "Comfortable")
        .accessibilityHint(hint)
    }
}

/// Reads and writes the same `UserDefaults` keys `AppStorage` uses for `DensityPicker`.
enum DensityPreferenceStore {
    static func isDense(forKey key: String, default defaultValue: Bool, defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: key) != nil else { return defaultValue }
        return defaults.bool(forKey: key)
    }

    static func setDense(_ isDense: Bool, forKey key: String, defaults: UserDefaults = .standard) {
        defaults.set(isDense, forKey: key)
    }
}

private extension Text {
    @ViewBuilder
    func segmentedPickerLabel(fitsNarrowRow: Bool) -> some View {
        if fitsNarrowRow {
            self
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        } else {
            self
        }
    }
}
