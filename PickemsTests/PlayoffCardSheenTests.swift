import SwiftUI
import Testing
import UIKit
@testable import Pickems

#if DEBUG
struct PlayoffCardSheenTests {
    private static let minimumWhiteContrast = ColorContrast.minimumAccentContrast

    private static let measurementHideInk = PlayoffCFPRenderMeasurementOptions(hidesLabelText: true)

    @Test @MainActor func liveCFPWhiteTextMeetsContrastWhenBandCrossesLabelsLightMode() {
        assertWhiteOnBackgroundContrast(
            hostScheme: .light,
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selected: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            rects: PlayoffCFPSheenContrastRects.liveComfortableLabels
        )
    }

    @Test @MainActor func liveCFPWhiteTextMeetsContrastWhenBandCrossesLabelsDarkMode() {
        assertWhiteOnBackgroundContrast(
            hostScheme: .dark,
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selected: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            rects: PlayoffCFPSheenContrastRects.liveComfortableLabels
        )
    }

    @Test @MainActor func upcomingCFPWhiteTextMeetsContrastWhenBandCrossesLabelsLightMode() {
        assertWhiteOnBackgroundContrast(
            hostScheme: .light,
            game: PlayoffCFPCardSamples.upcomingBoiseTexas,
            liveCard: nil,
            selected: PlayoffCFPCardSamples.upcomingBoiseTexas.awayTeamId,
            rects: PlayoffCFPSheenContrastRects.upcomingComfortableLabels
        )
    }

    @Test @MainActor func upcomingCFPWhiteTextMeetsContrastWhenBandCrossesLabelsDarkMode() {
        assertWhiteOnBackgroundContrast(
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

        for rect in PlayoffCFPSheenContrastRects.liveComfortableLabels {
            let bgPeak = image.peakLuminance(in: rect)
            let ratio = PlayoffSnapshotLuminance.contrastRatioWhiteOnBackground(bgPeak)
            #expect(
                ratio < Self.minimumWhiteContrast,
                "Legacy plusLighter negative control should fail contrast (ratio=\(ratio) bgPeak=\(bgPeak))"
            )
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
                let legacyFilteredPeak = image.peakBackgroundLuminanceLegacyGlyphCutoff(in: rect)
                #expect(
                    geometricPeak <= PlayoffCardSheen.maxBackgroundLuminanceForWhiteText + 0.02,
                    "Sheen-off \(slug) \(scheme) geometric bgPeak=\(geometricPeak) legacyFiltered=\(legacyFilteredPeak)"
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

    @MainActor
    private func assertSheenChromeBandVisible(hostScheme: ColorScheme) {
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            isDisabled: false,
            colorScheme: hostScheme
        ) else {
            Issue.record("Failed to render \(hostScheme) sheen visibility card")
            return
        }
        let peak = image.peakLuminance(in: PlayoffCFPSheenContrastRects.chromeBand)
        #expect(
            peak > PlayoffCFPSheenContrastRects.chromeBandMinimumPeak,
            "\(hostScheme) sheen chrome band peak=\(peak)"
        )
    }

    @MainActor
    private func assertWhiteOnBackgroundContrast(
        hostScheme: ColorScheme,
        game: SlateGame,
        liveCard: ESPNLiveGameCard?,
        selected: String,
        rects: [CGRect]
    ) {
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: game,
            liveCard: liveCard,
            selectedTeamId: selected,
            isDisabled: false,
            colorScheme: hostScheme,
            measurement: Self.measurementHideInk
        ) else {
            Issue.record("Failed to render CFP card for contrast (\(hostScheme))")
            return
        }

        for rect in rects {
            let peakBackground = image.peakLuminance(in: rect)
            let ratio = PlayoffSnapshotLuminance.contrastRatioWhiteOnBackground(peakBackground)
            #expect(
                ratio >= Self.minimumWhiteContrast,
                "White label contrast at band peak (\(hostScheme)) ratio=\(ratio) bgPeak=\(peakBackground)"
            )
            #expect(
                peakBackground <= PlayoffCardSheen.maxBackgroundLuminanceForWhiteText + 0.02,
                "Background behind labels should stay under cap (\(hostScheme)) peak=\(peakBackground)"
            )
        }
    }
}
#endif