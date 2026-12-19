#if DEBUG
import CoreGraphics
import SwiftUI
import UIKit
@testable import Pickems

struct PlayoffCFPSheenContrastWorstCase: Sendable {
    let sample: PlayoffCFPSheenContrastSample
    let phase: CGFloat
    let backgroundPeak: CGFloat
    let ratio: CGFloat
}

enum PlayoffCFPSheenContrastMeasurement {
    @MainActor
    static func measureWorstCases(
        hostScheme: ColorScheme,
        game: SlateGame,
        liveCard: ESPNLiveGameCard?,
        selectedTeamId: String,
        samples: [PlayoffCFPSheenContrastSample],
        phases: [CGFloat] = PlayoffCFPSheenContrastRects.sweepPhases
    ) -> [PlayoffCFPSheenContrastWorstCase] {
        samples.map { sample in
            var worst = PlayoffCFPSheenContrastWorstCase(
                sample: sample,
                phase: phases.first ?? PlayoffCardSheen.midSweepPhase,
                backgroundPeak: 0,
                ratio: .infinity
            )
            for phase in phases {
                let measurement = PlayoffCFPRenderMeasurementOptions(
                    hidesLabelText: true,
                    sheenPhase: phase
                )
                guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                    game: game,
                    liveCard: liveCard,
                    selectedTeamId: selectedTeamId,
                    isDisabled: false,
                    colorScheme: hostScheme,
                    measurement: measurement
                ) else {
                    continue
                }
                let bgPeak = backgroundPeakLuminance(for: sample, in: image)
                let ratio = PlayoffSnapshotLuminance.contrastRatio(
                    foreground: sample.foreground,
                    backgroundLuminance: bgPeak
                )
                if ratio < worst.ratio {
                    worst = PlayoffCFPSheenContrastWorstCase(
                        sample: sample,
                        phase: phase,
                        backgroundPeak: bgPeak,
                        ratio: ratio
                    )
                }
            }
            return worst
        }
    }

    @MainActor
    static func worstPhaseAcrossSamples(
        _ results: [PlayoffCFPSheenContrastWorstCase]
    ) -> CGFloat {
        results.min(by: { $0.ratio < $1.ratio })?.phase ?? PlayoffCardSheen.midSweepPhase
    }

    /// Glass sampling for contrast; away name rects can clip the gold leading border.
    static func backgroundPeakLuminance(
        for sample: PlayoffCFPSheenContrastSample,
        in image: UIImage
    ) -> CGFloat {
        switch sample.slug {
        case "awayName":
            return image.peakBackgroundLuminanceFiltered(
                in: sample.rect,
                surfaceLuminanceCap: PlayoffCardSheen.maxBackgroundLuminanceForWhiteText + 0.02
            )
        default:
            return image.peakLuminance(in: sample.rect)
        }
    }
}
#endif