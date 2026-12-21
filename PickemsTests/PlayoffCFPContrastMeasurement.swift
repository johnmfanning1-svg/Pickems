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
        background: ColorContrast.RGB,
        hostScheme: ColorScheme
    ) -> ColorContrast.RGB {
        let ink = PlayoffChrome.ink(hostAppearance: hostScheme)
        if sample.slug == "lineLockedPillBorder" {
            return PlayoffChrome.lockedSpreadPillStrokeRGB(
                background: background,
                strokeColor: ink.pillText,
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
        let isFinal = game.status == .final
        return samples.map { sample in
            let background: ColorContrast.RGB
            if sample.slug == "kickoffDate" {
                background = PlayoffTeamColorSplitDeco.worstGlassRGBUnderTint(
                    awayTeamId: game.awayTeamId,
                    homeTeamId: game.homeTeamId,
                    winnerTeamId: game.winnerTeamId,
                    isFinal: isFinal,
                    hostAppearance: hostScheme,
                    glassCompleted: isFinal
                )
            } else {
                background = image.contrastBackgroundRGB(in: sample.rect, hostScheme: hostScheme)
            }
            let bgPeak = CGFloat(background.luminance)
            let foreground = resolvedForeground(for: sample, background: background, hostScheme: hostScheme)
            let ratio = PlayoffSnapshotLuminance.contrastRatio(foreground: foreground, background: background)
            return PlayoffCFPContrastResult(sample: sample, backgroundPeak: bgPeak, ratio: ratio)
        }
    }
}
#endif