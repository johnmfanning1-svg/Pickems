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
    /// Worst gamma-encoded glass peak behind the live quarter caption (sheen-on, ink hidden).
    static let quarterCaptionSweepWorstGlassPeak: CGFloat = PlayoffChrome.liveQuarterCaptionSweepWorstGlassPeak

    static func resolvedForeground(
        for sample: PlayoffCFPSheenContrastSample,
        backgroundPeak: CGFloat
    ) -> ColorContrast.RGB {
        if sample.slug == "lineLockedPillBorder" {
            return PlayoffChrome.lockedSpreadPillStrokeRGB(
                backgroundPeak: backgroundPeak,
                strokeOpacity: PlayoffChrome.lockedSpreadPillStrokeOpacity
            )
        }
        if sample.slug == "header" {
            return PlayoffChrome.goldHighlightRGB(backgroundPeak: backgroundPeak)
        }
        return sample.foreground
    }

    @MainActor
    static func measureQuarterCaptionWorstGlassPeak(
        hostScheme: ColorScheme = .dark,
        phases: [CGFloat] = PlayoffCFPSheenContrastRects.sweepPhases
    ) -> CGFloat {
        let game = PlayoffCFPCardSamples.liveIowaTennessee
        let live = PlayoffCFPCardSamples.liveIowaTennesseeCard
        let rect = PlayoffCFPSheenContrastRects.liveQuarterCaption
        var worst: CGFloat = 0
        for phase in phases {
            let measurement = PlayoffCFPRenderMeasurementOptions(
                hidesLabelText: true,
                sheenPhase: phase
            )
            guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: game,
                liveCard: live,
                selectedTeamId: game.awayTeamId,
                isDisabled: false,
                colorScheme: hostScheme,
                measurement: measurement
            ) else { continue }
            worst = max(worst, image.peakLuminance(in: rect))
        }
        return worst
    }

    @MainActor
    static func measureQuarterCaptionWorstGlassPeakAcrossHosts(
        phases: [CGFloat] = PlayoffCFPSheenContrastRects.sweepPhases
    ) -> CGFloat {
        max(
            measureQuarterCaptionWorstGlassPeak(hostScheme: .dark, phases: phases),
            measureQuarterCaptionWorstGlassPeak(hostScheme: .light, phases: phases)
        )
    }

    @MainActor
    static func measureOpenGlassVisibilitySweepMean(
        hostScheme: ColorScheme,
        phases: [CGFloat] = PlayoffCFPSheenContrastRects.sweepPhases
    ) -> CGFloat {
        let regions = PlayoffCFPSheenContrastRects.visibilitySweepRegions
        guard !regions.isEmpty else { return 0 }
        var phaseSamples: [CGFloat] = []
        for phase in phases {
            let measurement = PlayoffCFPRenderMeasurementOptions(
                hidesLabelText: true,
                sheenPhase: phase
            )
            guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: PlayoffCFPCardSamples.liveIowaTennessee,
                liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                isDisabled: false,
                colorScheme: hostScheme,
                measurement: measurement
            ) else { continue }
            let means = regions.map { image.meanLuminance(in: $0) }
            let peaks = regions.map { image.peakLuminance(in: $0) }
            let mean = means.reduce(0, +) / CGFloat(means.count)
            let peak = peaks.max() ?? 0
            phaseSamples.append(mean * 0.15 + peak * 0.85)
        }
        guard !phaseSamples.isEmpty else { return 0 }
        return phaseSamples.reduce(0, +) / CGFloat(phaseSamples.count)
    }

    @MainActor
    static func measureChromeBandVisibilitySweepMean(
        hostScheme: ColorScheme,
        phases: [CGFloat] = PlayoffCFPSheenContrastRects.sweepPhases
    ) -> CGFloat {
        let region = PlayoffCFPSheenContrastRects.chromeBand
        var phaseSamples: [CGFloat] = []
        for phase in phases {
            let measurement = PlayoffCFPRenderMeasurementOptions(
                hidesLabelText: true,
                sheenPhase: phase
            )
            guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: PlayoffCFPCardSamples.liveIowaTennessee,
                liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                isDisabled: false,
                colorScheme: hostScheme,
                measurement: measurement
            ) else { continue }
            let mean = image.meanLuminance(in: region)
            let peak = image.peakLuminance(in: region)
            phaseSamples.append(mean * 0.15 + peak * 0.85)
        }
        guard !phaseSamples.isEmpty else { return 0 }
        return phaseSamples.reduce(0, +) / CGFloat(phaseSamples.count)
    }

    @MainActor
    static func measureWorstCases(
        hostScheme: ColorScheme,
        game: SlateGame,
        liveCard: ESPNLiveGameCard?,
        selectedTeamId: String?,
        samples: [PlayoffCFPSheenContrastSample],
        phases: [CGFloat] = PlayoffCFPSheenContrastRects.sweepPhases
    ) -> [PlayoffCFPSheenContrastWorstCase] {
        let selectionForGlassContrast = selectedTeamId ?? ""
        return samples.map { sample in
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
                    selectedTeamId: selectionForGlassContrast,
                    isDisabled: false,
                    colorScheme: hostScheme,
                    measurement: measurement
                ) else {
                    continue
                }
                let bgPeak = image.peakLuminance(in: sample.rect)
                let foreground = Self.resolvedForeground(for: sample, backgroundPeak: bgPeak)
                let ratio = PlayoffSnapshotLuminance.contrastRatio(
                    foreground: foreground,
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
    static func measureMeanSweepLuma(
        hostScheme: ColorScheme,
        region: CGRect,
        phases: [CGFloat] = PlayoffCFPSheenContrastRects.sweepPhases
    ) -> CGFloat {
        var values: [CGFloat] = []
        for phase in phases {
            let measurement = PlayoffCFPRenderMeasurementOptions(
                hidesLabelText: true,
                sheenPhase: phase
            )
            guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: PlayoffCFPCardSamples.liveIowaTennessee,
                liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                isDisabled: false,
                colorScheme: hostScheme,
                measurement: measurement
            ) else { continue }
            values.append(image.meanLuminance(in: region))
        }
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / CGFloat(values.count)
    }

    @MainActor
    static func measureAveragePhaseRenderMilliseconds(
        hostScheme: ColorScheme,
        sheenDisabled: Bool,
        phaseCount: Int = PlayoffCFPSheenContrastRects.sweepPhaseSteps
    ) -> Double {
        let game = PlayoffCFPCardSamples.liveIowaTennessee
        let live = PlayoffCFPCardSamples.liveIowaTennesseeCard
        let phases = (0..<phaseCount).map { CGFloat($0) / CGFloat(phaseCount) }
        let start = CFAbsoluteTimeGetCurrent()
        for phase in phases {
            let measurement = PlayoffCFPRenderMeasurementOptions(
                hidesLabelText: false,
                sheenDisabled: sheenDisabled,
                sheenPhase: phase
            )
            _ = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: game,
                liveCard: live,
                selectedTeamId: game.awayTeamId,
                isDisabled: false,
                colorScheme: hostScheme,
                measurement: measurement
            )
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        return (elapsed * 1000) / Double(phases.count)
    }

    @MainActor
    static func worstPhaseAcrossSamples(
        _ results: [PlayoffCFPSheenContrastWorstCase]
    ) -> CGFloat {
        results.min(by: { $0.ratio < $1.ratio })?.phase ?? PlayoffCardSheen.midSweepPhase
    }
}
#endif
