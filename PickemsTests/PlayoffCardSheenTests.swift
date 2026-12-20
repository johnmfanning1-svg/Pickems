import SwiftUI
import Testing
import UIKit
@testable import Pickems

#if DEBUG
struct PlayoffCardSheenTests {
    private static let minimumWhiteContrast = ColorContrast.minimumAccentContrast

    private static let measurementHideInk = PlayoffCFPRenderMeasurementOptions(hidesLabelText: true)

    @Test @MainActor func liveIowaTennesseeAllInkMeetsContrastAcrossSweepLightHost() {
        assertAllSamplesMeetContrastAcrossSweep(hostScheme: .light)
    }

    @Test @MainActor func liveIowaTennesseeAllInkMeetsContrastAcrossSweepDarkHost() {
        assertAllSamplesMeetContrastAcrossSweep(hostScheme: .dark)
    }

    @Test @MainActor func upcomingCFPCompactLabelsMeetContrastAcrossSweepLightMode() {
        assertCompactLabelsMeetContrastAcrossSweep(
            hostScheme: .light,
            game: PlayoffCFPCardSamples.upcomingBoiseTexas,
            liveCard: nil,
            selected: PlayoffCFPCardSamples.upcomingBoiseTexas.awayTeamId,
            rects: PlayoffCFPSheenContrastRects.upcomingComfortableLabels
        )
    }

    @Test @MainActor func upcomingCFPCompactLabelsMeetContrastAcrossSweepDarkMode() {
        assertCompactLabelsMeetContrastAcrossSweep(
            hostScheme: .dark,
            game: PlayoffCFPCardSamples.upcomingBoiseTexas,
            liveCard: nil,
            selected: PlayoffCFPCardSamples.upcomingBoiseTexas.awayTeamId,
            rects: PlayoffCFPSheenContrastRects.upcomingComfortableLabels
        )
    }

    @Test @MainActor func legacyBrightSheenFailsGeometricContrastCheckInLightMode() {
        let measurement = PlayoffCFPRenderMeasurementOptions(
            hidesLabelText: true,
            legacyNegativeControlSheen: true
        )
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            isDisabled: false,
            colorScheme: .light,
            measurement: measurement
        ) else {
            Issue.record("Negative control: failed to render")
            return
        }

        var failingSlug: String?
        for sample in PlayoffCFPSheenContrastRects.liveIowaTennesseeContrastSamples {
            let bgPeak = image.peakLuminance(in: sample.rect)
            let ratio = PlayoffSnapshotLuminance.contrastRatio(
                foreground: sample.foreground,
                backgroundLuminance: bgPeak
            )
            if ratio < sample.minimumRatio {
                failingSlug = sample.slug
                break
            }
        }
        #expect(
            failingSlug != nil,
            "Legacy plusLighter negative control should fail at least one sample"
        )
        if let failingSlug {
            let spreadGlyphsHidden = measurement.hidesLabelText
            #expect(
                spreadGlyphsHidden,
                "Negative control must measure sheen wash, not leaked spread glyphs"
            )
            if failingSlug == "spreadLine" || failingSlug == "lineLockedPill" {
                let spreadPeak = image.peakLuminance(in: PlayoffCFPSheenContrastRects.liveSpreadLine)
                #expect(
                    spreadPeak < 0.12,
                    "spread failure should be sheen (hidden glyph peak=\(spreadPeak))"
                )
            }
        }
    }

    @Test @MainActor func sheenDisabledLabelRectsSampleTrueCardSurface() {
        let measurement = PlayoffCFPRenderMeasurementOptions(
            hidesLabelText: true,
            sheenDisabled: true
        )

        let cases: [(String, ColorScheme, [CGRect])] = [
            ("live", .dark, PlayoffCFPSheenContrastRects.liveComfortableLabels),
            ("live", .light, PlayoffCFPSheenContrastRects.liveComfortableLabels),
            ("upcoming", .dark, PlayoffCFPSheenContrastRects.upcomingComfortableLabels),
            ("upcoming", .light, PlayoffCFPSheenContrastRects.upcomingComfortableLabels)
        ]

        for (slug, scheme, rects) in cases {
            let game = slug == "live"
                ? PlayoffCFPCardSamples.liveIowaTennessee
                : PlayoffCFPCardSamples.upcomingBoiseTexas
            let live = slug == "live" ? PlayoffCFPCardSamples.liveIowaTennesseeCard : nil
            let selected = game.awayTeamId

            guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: game,
                liveCard: live,
                selectedTeamId: selected,
                isDisabled: false,
                colorScheme: scheme,
                measurement: measurement
            ) else {
                Issue.record("Sheen-off baseline: failed to render \(slug) \(scheme)")
                continue
            }

            for rect in rects {
                let geometricPeak = image.peakLuminance(in: rect)
                #expect(
                    geometricPeak <= PlayoffCardSheen.maxBackgroundLuminanceForWhiteText + 0.02,
                    "Sheen-off \(slug) \(scheme) geometric bgPeak=\(geometricPeak)"
                )
            }
        }
    }

    @Test @MainActor func contrastRendersPreserveComfortableSnapshotHeight() {
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            isDisabled: false,
            colorScheme: .dark,
            measurement: Self.measurementHideInk
        ) else {
            Issue.record("Failed to render contrast height probe")
            return
        }
        let pixelHeight = image.size.height * image.scale
        #expect(
            pixelHeight == PlayoffCFPSheenContrastRects.comfortableSnapshotPixelHeight,
            "Contrast render height should match CI snapshot (got \(pixelHeight) px)"
        )
    }

    @Test @MainActor func darkHostSheenRemainsVisibleAtMidSweep() {
        assertSheenChromeBandVisible(hostScheme: .dark)
    }

    @Test @MainActor func lightHostSheenRemainsVisibleAtMidSweep() {
        assertSheenChromeBandVisible(hostScheme: .light)
    }

    @Test @MainActor func darkHostInteriorOpenGlassSweepMeanMeetsVisibilityFloor() {
        assertInteriorOpenGlassSweepMean(hostScheme: .dark)
    }

    @Test @MainActor func lightHostInteriorOpenGlassSweepMeanMeetsVisibilityFloor() {
        assertInteriorOpenGlassSweepMean(hostScheme: .light)
    }

    @Test @MainActor func liveQuarterCaptionGlassPeakMatchesMeasurementDerivedConstant() {
        let measured = PlayoffCFPSheenContrastMeasurement.measureQuarterCaptionWorstGlassPeakAcrossHosts()
        let constant = PlayoffCFPSheenContrastMeasurement.quarterCaptionSweepWorstGlassPeak
        #expect(
            abs(measured - constant) < 0.04,
            "Caption glass peak measured=\(measured) constant=\(constant); update PlayoffChrome.liveQuarterCaptionSweepWorstGlassPeak from sweep geometry"
        )
    }

    @Test @MainActor func liveIowaTennesseeSheenMaskHasNoHardEdgesAcrossSweepLightHost() {
        assertNoHardMaskEdgesAcrossSweep(hostScheme: .light)
    }

    @Test @MainActor func liveIowaTennesseeSheenMaskHasNoHardEdgesAcrossSweepDarkHost() {
        assertNoHardMaskEdgesAcrossSweep(hostScheme: .dark)
    }

    @MainActor
    private func assertNoHardMaskEdgesAcrossSweep(hostScheme: ColorScheme) {
        let cap = PlayoffCFPSheenContrastRects.maskEdgeMaximumLuminanceStep
        for phase in PlayoffCFPSheenContrastRects.sweepPhases {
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
            ) else {
                Issue.record("Mask edge probe: failed to render \(hostScheme) phase \(phase)")
                continue
            }

            for (index, region) in PlayoffCFPSheenContrastRects.maskEdgeProbeRegions.enumerated() {
                let step = image.maxAdjacentLuminanceStep(in: region)
                #expect(
                    step <= cap,
                    "\(hostScheme) mask probe \(index) step=\(step) cap=\(cap) @ phase \(phase)"
                )
            }
        }
    }

    @MainActor
    private func assertAllSamplesMeetContrastAcrossSweep(hostScheme: ColorScheme) {
        let results = PlayoffCFPSheenContrastMeasurement.measureWorstCases(
            hostScheme: hostScheme,
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: nil,
            samples: PlayoffCFPSheenContrastRects.liveIowaTennesseeContrastSamples
        )
        for worst in results {
            #expect(
                Double(worst.ratio) >= worst.sample.minimumRatio,
                "\(hostScheme) \(worst.sample.slug) worst ratio=\(worst.ratio) bgPeak=\(worst.backgroundPeak) @ phase \(worst.phase)"
            )
            if worst.sample.foreground == PickemsSurfaces.dark.textPrimary {
                #expect(
                    worst.backgroundPeak <= PlayoffCardSheen.maxBackgroundLuminanceForWhiteText + 0.02,
                    "White pick ink cap (\(hostScheme)) \(worst.sample.slug) peak=\(worst.backgroundPeak)"
                )
            }
        }
    }

    @MainActor
    private func assertCompactLabelsMeetContrastAcrossSweep(
        hostScheme: ColorScheme,
        game: SlateGame,
        liveCard: ESPNLiveGameCard?,
        selected: String,
        rects: [CGRect]
    ) {
        let samples = rects.enumerated().map { index, rect in
            PlayoffCFPSheenContrastSample(
                slug: "label-\(index)",
                rect: rect,
                foreground: PickemsSurfaces.dark.textPrimary
            )
        }
        let results = PlayoffCFPSheenContrastMeasurement.measureWorstCases(
            hostScheme: hostScheme,
            game: game,
            liveCard: liveCard,
            selectedTeamId: selected,
            samples: samples
        )
        for worst in results {
            #expect(
                Double(worst.ratio) >= Self.minimumWhiteContrast,
                "Upcoming \(hostScheme) ratio=\(worst.ratio) bgPeak=\(worst.backgroundPeak)"
            )
        }
    }

    @MainActor
    private func assertInteriorOpenGlassSweepMean(hostScheme: ColorScheme) {
        let interiorMean = PlayoffCFPSheenContrastMeasurement.measureOpenGlassVisibilitySweepMean(
            hostScheme: hostScheme
        )
        let chromeMean = PlayoffCFPSheenContrastMeasurement.measureChromeBandVisibilitySweepMean(
            hostScheme: hostScheme
        )
        let interiorFloor = PlayoffCFPSheenContrastRects.interiorOpenGlassMinimumSweepMean(hostScheme: hostScheme)
        let chromeFloor = PlayoffCFPSheenContrastRects.chromeBandMinimumSweepMean(hostScheme: hostScheme)
        #expect(
            interiorMean >= interiorFloor,
            "\(hostScheme) interior sweep mean=\(interiorMean) floor=\(interiorFloor)"
        )
        #expect(
            chromeMean >= chromeFloor,
            "\(hostScheme) chrome-band sweep mean=\(chromeMean) floor=\(chromeFloor)"
        )
    }

    @MainActor
    private func assertSheenChromeBandVisible(hostScheme: ColorScheme) {
        let measurement = PlayoffCFPRenderMeasurementOptions(
            hidesLabelText: true,
            sheenPhase: PlayoffCardSheen.midSweepPhase
        )
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            isDisabled: false,
            colorScheme: hostScheme,
            measurement: measurement
        ) else {
            Issue.record("Failed to render \(hostScheme) sheen visibility card")
            return
        }
        let spatialPeak = image.peakLuminance(in: PlayoffCFPSheenContrastRects.chromeBand)
        let cappedBrightest = image.brightestPixel(
            in: PlayoffCFPSheenContrastRects.chromeBand,
            maxLuminance: PlayoffCFPSheenContrastRects.chromeBandMaximumSampleLuminance
        )?.luminance ?? 0
        let peak = max(spatialPeak, cappedBrightest)
        let chromeMean = image.meanLuminance(in: PlayoffCFPSheenContrastRects.chromeBand)
        let blendedMid = chromeMean * 0.15 + spatialPeak * 0.85
        #expect(
            peak > PlayoffCFPSheenContrastRects.chromeBandMinimumPeak(hostScheme: hostScheme),
            "\(hostScheme) sheen chrome band peak=\(peak)"
        )
        #expect(
            blendedMid >= PlayoffCFPSheenContrastRects.chromeBandMinimumSweepMean(hostScheme: hostScheme),
            "\(hostScheme) mid chrome blended=\(blendedMid) mean=\(chromeMean) peak=\(chromePeakLuma)"
        )
    }

    @Test @MainActor func contrastLabelRectsOverlapVisibleInkLightHost() {
        assertContrastRectsOverlapVisibleInk(hostScheme: .light)
    }

    @Test @MainActor func contrastLabelRectsOverlapVisibleInkDarkHost() {
        assertContrastRectsOverlapVisibleInk(hostScheme: .dark)
    }

    @Test @MainActor func labelHiddenSpreadRectsAvoidGlyphPeaksInDiagnostics() {
        let measurement = PlayoffCFPRenderMeasurementOptions(hidesLabelText: true, sheenDisabled: true)
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            isDisabled: false,
            colorScheme: .light,
            measurement: measurement
        ) else {
            Issue.record("Diagnostics render failed")
            return
        }
        for rect in [PlayoffCFPSheenContrastRects.liveSpreadLine, PlayoffCFPSheenContrastRects.liveLineLockedPill] {
            let peak = image.peakLuminance(in: rect)
            #expect(
                peak < 0.12,
                "Hidden spread ink should not rasterize (peak=\(peak))"
            )
        }
    }

    @MainActor
    private func assertContrastRectsOverlapVisibleInk(hostScheme: ColorScheme) {
        let measurement = PlayoffCFPRenderMeasurementOptions(hidesLabelText: false)
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            isDisabled: false,
            colorScheme: hostScheme,
            measurement: measurement,
            mergeProcessMeasurementEnvironment: false
        ) else {
            Issue.record("Visible ink render failed \(hostScheme)")
            return
        }

        for sample in PlayoffCFPSheenContrastRects.liveIowaTennesseeContrastSamples
            where sample.slug != "lineLockedPillBorder"
                && sample.slug != "quarterCaption"
                && sample.slug != "spreadLine"
                && sample.slug != "lineLockedPill" {
            let probe = PlayoffCFPSheenContrastRects.inkOverlapProbe(for: sample.rect)
            let peak = image.peakLuminance(in: probe)
            let floor = PlayoffCFPSheenContrastRects.minimumVisibleInkPeak(for: sample)
            #expect(
                peak >= floor,
                "\(hostScheme) \(sample.slug) ink overlap peak=\(peak) floor=\(floor)"
            )
        }
    }
}
#endif
