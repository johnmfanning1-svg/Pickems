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
    /// Header bands are laid out on the 780×382 reference canvas; remap to the export’s pixel size.
    private static func contrastSamplingRect(for sample: PlayoffCFPContrastSample, in image: UIImage) -> CGRect {
        guard sample.slug == "header" else { return sample.rect }
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let refW = PlayoffCFPContrastRects.comfortableSnapshotPixelWidth
        let refH = PlayoffCFPContrastRects.comfortableSnapshotPixelHeight
        let rect = sample.rect
        return CGRect(
            x: rect.origin.x * refW / pixelWidth,
            y: rect.origin.y * refH / pixelHeight,
            width: rect.width * refW / pixelWidth,
            height: rect.height * refH / pixelHeight
        )
    }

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
        return samples.map { sample in
            let rect = contrastSamplingRect(for: sample, in: image)
            let background = image.contrastBackgroundRGB(in: rect, hostScheme: hostScheme)
            let bgPeak = CGFloat(background.luminance)
            let foreground = resolvedForeground(for: sample, background: background, hostScheme: hostScheme)
            let ratio = PlayoffSnapshotLuminance.contrastRatio(foreground: foreground, background: background)
            return PlayoffCFPContrastResult(sample: sample, backgroundPeak: bgPeak, ratio: ratio)
        }
    }
}
#endif