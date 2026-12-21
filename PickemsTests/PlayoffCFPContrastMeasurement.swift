#if DEBUG
import CoreGraphics
import SwiftUI
import UIKit
@testable import Pickems

struct PlayoffCFPContrastResult: Sendable {
    let sample: PlayoffCFPContrastSample
    let backgroundPeak: CGFloat
    let ratio: CGFloat
}

enum PlayoffCFPContrastMeasurement {
    static func resolvedForeground(
        for sample: PlayoffCFPContrastSample,
        backgroundPeak: CGFloat,
        hostScheme: ColorScheme
    ) -> ColorContrast.RGB {
        let ink = PlayoffChrome.ink(hostAppearance: hostScheme)
        if sample.slug == "lineLockedPillBorder" {
            return PlayoffChrome.lockedSpreadPillStrokeRGB(
                backgroundPeak: backgroundPeak,
                lockedColor: ink.textPrimary,
                strokeOpacity: ink.pillStrokeOpacity
            )
        }
        return sample.foreground
    }

    @MainActor
    static func measureContrast(
        hostScheme: ColorScheme,
        game: SlateGame,
        liveCard: ESPNLiveGameCard?,
        selectedTeamId: String?,
        samples: [PlayoffCFPContrastSample]
    ) -> [PlayoffCFPContrastResult] {
        let selectionForGlassContrast = selectedTeamId ?? ""
        let measurement = PlayoffCFPRenderMeasurementOptions(hidesLabelText: true)
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: game,
            liveCard: liveCard,
            selectedTeamId: selectionForGlassContrast,
            isDisabled: false,
            colorScheme: hostScheme,
            measurement: measurement
        ) else {
            return []
        }
        return samples.map { sample in
            let bgPeak = image.peakLuminance(in: sample.rect)
            let foreground = resolvedForeground(for: sample, backgroundPeak: bgPeak, hostScheme: hostScheme)
            let ratio = PlayoffSnapshotLuminance.contrastRatio(
                foreground: foreground,
                backgroundLuminance: bgPeak
            )
            return PlayoffCFPContrastResult(sample: sample, backgroundPeak: bgPeak, ratio: ratio)
        }
    }
}
#endif