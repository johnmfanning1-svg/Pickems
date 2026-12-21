import SwiftUI
import Testing
import UIKit
@testable import Pickems

#if DEBUG
struct PlayoffCardContrastTests {
    private static let minimumWhiteContrast = ColorContrast.minimumAccentContrast

    private static let measurementHideInk = PlayoffCFPRenderMeasurementOptions(hidesLabelText: true)

    @Test @MainActor func liveIowaTennesseeAllInkMeetsContrastLightHost() {
        assertAllSamplesMeetContrast(hostScheme: .light)
    }

    @Test @MainActor func liveIowaTennesseeAllInkMeetsContrastDarkHost() {
        assertAllSamplesMeetContrast(hostScheme: .dark)
    }

    @Test @MainActor func upcomingBoiseTexasLabelsMeetContrastLightMode() {
        assertCompactLabelsMeetContrast(
            hostScheme: .light,
            game: PlayoffCFPCardSamples.upcomingBoiseTexas,
            liveCard: nil,
            selected: PlayoffCFPCardSamples.upcomingBoiseTexas.awayTeamId,
            rects: PlayoffCFPContrastRects.upcomingComfortableLabels
        )
    }

    @Test @MainActor func upcomingBoiseTexasLabelsMeetContrastDarkMode() {
        assertCompactLabelsMeetContrast(
            hostScheme: .dark,
            game: PlayoffCFPCardSamples.upcomingBoiseTexas,
            liveCard: nil,
            selected: PlayoffCFPCardSamples.upcomingBoiseTexas.awayTeamId,
            rects: PlayoffCFPContrastRects.upcomingComfortableLabels
        )
    }

    @Test @MainActor func finalMiamiUtahLabelsMeetContrastLightMode() {
        assertAllSamplesMeetContrast(
            hostScheme: .light,
            game: PlayoffCFPCardSamples.finalMiamiUtah,
            liveCard: PlayoffCFPCardSamples.finalMiamiUtahCard,
            selected: PlayoffCFPCardSamples.finalMiamiUtah.awayTeamId
        )
    }

    @Test @MainActor func voidedBoiseTexasCaptionMeetsContrastLightHost() {
        assertVoidedPlayoffCaptionMeetsContrast(hostScheme: .light)
    }

    @Test @MainActor func voidedBoiseTexasCaptionMeetsContrastDarkHost() {
        assertVoidedPlayoffCaptionMeetsContrast(hostScheme: .dark)
    }

    @Test @MainActor func finalMiamiUtahLabelsMeetContrastDarkMode() {
        assertAllSamplesMeetContrast(
            hostScheme: .dark,
            game: PlayoffCFPCardSamples.finalMiamiUtah,
            liveCard: PlayoffCFPCardSamples.finalMiamiUtahCard,
            selected: PlayoffCFPCardSamples.finalMiamiUtah.awayTeamId
        )
    }

    @Test @MainActor func labelRectsSampleTrueCardSurface() {
        let cases: [(String, ColorScheme, [CGRect])] = [
            ("live", .dark, PlayoffCFPContrastRects.liveSurfaceSamplingRects),
            ("live", .light, PlayoffCFPContrastRects.liveSurfaceSamplingRects),
            ("upcoming", .dark, PlayoffCFPContrastRects.upcomingSurfaceSamplingRects),
            ("upcoming", .light, PlayoffCFPContrastRects.upcomingSurfaceSamplingRects)
        ]
        for (slug, scheme, rects) in cases {
            let game: SlateGame
            let live: ESPNLiveGameCard?
            switch slug {
            case "live":
                game = PlayoffCFPCardSamples.liveIowaTennessee
                live = PlayoffCFPCardSamples.liveIowaTennesseeCard
            default:
                game = PlayoffCFPCardSamples.upcomingBoiseTexas
                live = nil
            }
            guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: game,
                liveCard: live,
                selectedTeamId: game.awayTeamId,
                isDisabled: false,
                colorScheme: scheme,
                measurement: Self.measurementHideInk
            ) else {
                Issue.record("Failed to render \(slug) \(scheme)")
                continue
            }
            let glass = PlayoffChrome.glassLightestInk(completed: false, hostAppearance: scheme)
            for rect in rects {
                let sampleLuma = image.contrastBackgroundLuminance(in: rect, hostScheme: scheme)
                if scheme == .light {
                    let floor = glass.luminance - 0.10
                    #expect(
                        sampleLuma >= CGFloat(floor) - 0.04,
                        "\(slug) light darkest bg=\(sampleLuma)"
                    )
                } else {
                    let cap = glass.luminance + 0.12
                    #expect(
                        sampleLuma <= CGFloat(cap) + 0.12,
                        "\(slug) dark brightest bg=\(sampleLuma)"
                    )
                }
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
            Issue.record("Missing contrast render")
            return
        }
        let pixelHeight = image.size.height * image.scale
        #expect(
            pixelHeight == PlayoffCFPContrastRects.comfortableSnapshotPixelHeight,
            "Snapshot height \(pixelHeight)"
        )
    }

    @Test @MainActor func contrastLabelRectsOverlapVisibleInkLightHost() {
        assertLabelRectsOverlapInk(hostScheme: .light)
    }

    @Test @MainActor func contrastLabelRectsOverlapVisibleInkDarkHost() {
        assertLabelRectsOverlapInk(hostScheme: .dark)
    }

    @MainActor
    private func assertVoidedPlayoffCaptionMeetsContrast(hostScheme: ColorScheme) {
        let game = PlayoffCFPCardSamples.voidedBoiseTexas
        let sample = PlayoffCFPContrastSample(
            slug: "voidedCaption",
            rect: PlayoffCFPContrastRects.liveQuarterCaption,
            foreground: GamePickRowPresentation.voidedStatusLabelRGB(
                hostAppearance: hostScheme,
                onPlayoffGlass: true
            )
        )
        let results = PlayoffCFPContrastMeasurement.measureContrast(
            hostScheme: hostScheme,
            game: game,
            liveCard: nil,
            selectedTeamId: game.awayTeamId,
            samples: [sample]
        )
        #expect(results.count == 1)
        #expect(results[0].ratio >= CGFloat(ColorContrast.minimumAccentContrast))
    }

    @MainActor
    private func assertAllSamplesMeetContrast(
        hostScheme: ColorScheme,
        game: SlateGame = PlayoffCFPCardSamples.liveIowaTennessee,
        liveCard: ESPNLiveGameCard? = PlayoffCFPCardSamples.liveIowaTennesseeCard,
        selected: String? = nil
    ) {
        let isFinal = game.status == .final
        let samples = PlayoffCFPContrastRects.comfortableContrastSamples(
            hostScheme: hostScheme,
            game: game,
            isFinal: isFinal
        )
        let results = PlayoffCFPContrastMeasurement.measureContrast(
            hostScheme: hostScheme,
            game: game,
            liveCard: liveCard,
            selectedTeamId: selected ?? game.awayTeamId,
            samples: samples
        )
        #expect(results.count == samples.count)
        for result in results {
            #expect(
                result.ratio >= CGFloat(result.sample.minimumRatio),
                "\(result.sample.slug) ratio=\(result.ratio) bg=\(result.backgroundPeak)"
            )
        }
    }

    @MainActor
    private func assertCompactLabelsMeetContrast(
        hostScheme: ColorScheme,
        game: SlateGame,
        liveCard: ESPNLiveGameCard?,
        selected: String,
        rects: [CGRect]
    ) {
        let ink = PlayoffChrome.ink(hostAppearance: hostScheme)
        let samples = rects.map {
            PlayoffCFPContrastSample(slug: "compact", rect: $0, foreground: ink.textPrimary)
        }
        let results = PlayoffCFPContrastMeasurement.measureContrast(
            hostScheme: hostScheme,
            game: game,
            liveCard: liveCard,
            selectedTeamId: selected,
            samples: samples
        )
        for result in results {
            #expect(result.ratio >= Self.minimumWhiteContrast)
        }
    }

    @MainActor
    private func assertLabelRectsOverlapInk(hostScheme: ColorScheme) {
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            isDisabled: false,
            colorScheme: hostScheme,
            measurement: PlayoffCFPRenderMeasurementOptions(hidesLabelText: false)
        ) else {
            Issue.record("Failed ink-overlap render \(hostScheme)")
            return
        }
        for sample in PlayoffCFPContrastRects.liveIowaTennesseeContrastSamples(hostScheme: hostScheme) {
            if sample.slug == "spreadLine" || sample.slug == "lineLockedPill" || sample.slug == "lineLockedPillBorder" {
                continue
            }
            let probe = PlayoffCFPContrastRects.inkOverlapProbe(for: sample)
            let peak = image.peakLuminance(in: probe)
            let floor = PlayoffCFPContrastRects.minimumVisibleInkPeak(for: sample, hostScheme: hostScheme)
            #expect(peak >= floor, "\(sample.slug) ink peak=\(peak) floor=\(floor)")
        }
    }
}
#endif
