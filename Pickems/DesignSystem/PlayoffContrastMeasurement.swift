import SwiftUI

/// XCTest / snapshot hooks for measuring composited card background without label ink.
enum PlayoffContrastMeasurement {
    static var hidesLabelText: Bool {
        ProcessInfo.processInfo.environment["PLAYOFF_CONTRAST_HIDE_LABEL_TEXT"] == "1"
    }
}

struct PlayoffCFPRenderMeasurementOptions: Sendable {
    var hidesLabelText: Bool = false

    static var fromProcessEnvironment: PlayoffCFPRenderMeasurementOptions {
        PlayoffCFPRenderMeasurementOptions(
            hidesLabelText: ProcessInfo.processInfo.environment["PLAYOFF_CONTRAST_HIDE_LABEL_TEXT"] == "1"
        )
    }

    func mergedWithEnvironmentFallback() -> PlayoffCFPRenderMeasurementOptions {
        let env = Self.fromProcessEnvironment
        return PlayoffCFPRenderMeasurementOptions(
            hidesLabelText: hidesLabelText || env.hidesLabelText
        )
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
    /// Keeps layout metrics; hides rasterized label ink for geometric background sampling.
    @ViewBuilder
    func playoffContrastMeasurementClearInk(when hidden: Bool) -> some View {
        if hidden {
            self.foregroundStyle(.clear)
        } else {
            self
        }
    }
}