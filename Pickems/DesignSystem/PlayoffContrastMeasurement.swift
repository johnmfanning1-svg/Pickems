import SwiftUI

/// XCTest / snapshot hooks for measuring composited card background without label ink.
enum PlayoffContrastMeasurement {
    static var hidesLabelText: Bool {
        ProcessInfo.processInfo.environment["PLAYOFF_CONTRAST_HIDE_LABEL_TEXT"] == "1"
    }
}

private struct PlayoffContrastMeasurementHidesLabelTextKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var playoffContrastMeasurementHidesLabelText: Bool {
        get { self[PlayoffContrastMeasurementHidesLabelTextKey.self] }
        set { self[PlayoffContrastMeasurementHidesLabelTextKey.self] = newValue }
    }
}

extension View {
    /// Preserves layout; `ImageRenderer` may still rasterize `.hidden()` — use near-zero opacity instead.
    @ViewBuilder
    func playoffContrastLabelInkHidden(when hidden: Bool) -> some View {
        if hidden {
            self
                .opacity(0.001)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        } else {
            self
        }
    }
}