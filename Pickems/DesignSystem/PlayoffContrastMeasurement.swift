import SwiftUI

/// XCTest / snapshot hooks for measuring composited card background without label ink.
enum PlayoffContrastMeasurement {
    static var hidesLabelText: Bool {
        ProcessInfo.processInfo.environment["PLAYOFF_CONTRAST_HIDE_LABEL_TEXT"] == "1"
    }
}

struct PlayoffCFPRenderMeasurementOptions: Sendable {
    var hidesLabelText: Bool = false
    var sheenDisabled: Bool = false
    /// Replays pre-#256 `plusLighter` @ 0.58 sweep for negative contrast control.
    var legacyNegativeControlSheen: Bool = false
    /// When set, pins sheen sweep for contrast sweeps across animation cycle.
    var sheenPhase: CGFloat? = nil

    static var fromProcessEnvironment: PlayoffCFPRenderMeasurementOptions {
        PlayoffCFPRenderMeasurementOptions(
            hidesLabelText: ProcessInfo.processInfo.environment["PLAYOFF_CONTRAST_HIDE_LABEL_TEXT"] == "1",
            sheenDisabled: ProcessInfo.processInfo.environment["PLAYOFF_SHEEN_DISABLED"] == "1",
            legacyNegativeControlSheen: ProcessInfo.processInfo.environment["PLAYOFF_SHEEN_CONTRAST_NEGATIVE_CONTROL"] == "1"
        )
    }

    func mergedWithEnvironmentFallback() -> PlayoffCFPRenderMeasurementOptions {
        let env = Self.fromProcessEnvironment
        var resolvedPhase = sheenPhase
        if resolvedPhase == nil,
           let raw = ProcessInfo.processInfo.environment["PLAYOFF_SHEEN_PHASE"],
           let value = Double(raw)
        {
            resolvedPhase = CGFloat(min(1, max(0, value)))
        }
        return PlayoffCFPRenderMeasurementOptions(
            hidesLabelText: hidesLabelText || env.hidesLabelText,
            sheenDisabled: sheenDisabled || env.sheenDisabled,
            legacyNegativeControlSheen: legacyNegativeControlSheen || env.legacyNegativeControlSheen,
            sheenPhase: resolvedPhase
        )
    }
}

private struct PlayoffContrastMeasurementHidesLabelTextKey: EnvironmentKey {
    static let defaultValue = false
}

private struct PlayoffSheenSuppressedForMeasurementKey: EnvironmentKey {
    static let defaultValue = false
}

private struct PlayoffSheenLegacyNegativeControlKey: EnvironmentKey {
    static let defaultValue = false
}

private struct PlayoffSheenMeasurementPhaseKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var playoffContrastMeasurementHidesLabelText: Bool {
        get { self[PlayoffContrastMeasurementHidesLabelTextKey.self] }
        set { self[PlayoffContrastMeasurementHidesLabelTextKey.self] = newValue }
    }

    var playoffSheenSuppressedForMeasurement: Bool {
        get { self[PlayoffSheenSuppressedForMeasurementKey.self] }
        set { self[PlayoffSheenSuppressedForMeasurementKey.self] = newValue }
    }

    var playoffSheenLegacyNegativeControl: Bool {
        get { self[PlayoffSheenLegacyNegativeControlKey.self] }
        set { self[PlayoffSheenLegacyNegativeControlKey.self] = newValue }
    }

    var playoffSheenMeasurementPhase: CGFloat? {
        get { self[PlayoffSheenMeasurementPhaseKey.self] }
        set { self[PlayoffSheenMeasurementPhaseKey.self] = newValue }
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
