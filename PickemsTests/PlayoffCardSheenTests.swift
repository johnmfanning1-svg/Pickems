import Darwin
import SwiftUI
import Testing
import UIKit
@testable import Pickems

#if DEBUG
/// Comfortable-row bands at 390×@2x with mid-sweep frozen (`PlayoffCardSheen.midSweepPhase`).
private struct PlayoffCFPSheenContrastRects {
    /// Mid-sweep crosses the right pill; sample margins above/below/beside glyphs (not glyph centers).
    static let liveHomeName = CGRect(x: 0.58, y: 0.33, width: 0.30, height: 0.05)
    static let liveHomeAbbrev = CGRect(x: 0.70, y: 0.57, width: 0.10, height: 0.05)
    static let liveSpreadCaption = CGRect(x: 0.38, y: 0.62, width: 0.22, height: 0.08)

    static let upcomingHomeName = CGRect(x: 0.58, y: 0.33, width: 0.30, height: 0.05)
    static let upcomingHomeAbbrev = CGRect(x: 0.70, y: 0.57, width: 0.10, height: 0.05)

    static let liveComfortableLabels = [liveHomeName, liveHomeAbbrev, liveSpreadCaption]
    static let upcomingComfortableLabels = [upcomingHomeName, upcomingHomeAbbrev]

    /// Chrome-only band for dark-mode sheen visibility (not label ink).
    static let chromeBand = CGRect(x: 0.50, y: 0.16, width: 0.18, height: 0.40)
}

struct PlayoffCardSheenTests {
    private static let minimumWhiteContrast = ColorContrast.minimumAccentContrast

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

    @Test @MainActor func sheenDisabledLabelRectsSampleTrueCardSurface() {
        setenv("PLAYOFF_SHEEN_DISABLED", "1", 1)
        defer { unsetenv("PLAYOFF_SHEEN_DISABLED") }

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
                colorScheme: scheme
            ) else {
                Issue.record("Sheen-off baseline: failed to render \(slug) \(scheme)")
                continue
            }

            for rect in rects {
                let surfacePeak = image.peakBackgroundLuminance(in: rect)
                let legacyPeak = image.peakBackgroundLuminanceLegacyGlyphCutoff(in: rect)
                #expect(
                    surfacePeak <= PlayoffCardSheen.maxBackgroundLuminanceForWhiteText + 0.02,
                    "Sheen-off \(slug) \(scheme) surface bgPeak=\(surfacePeak) legacy=\(legacyPeak)"
                )
            }
        }
    }

    @Test @MainActor func darkHostSheenRemainsVisibleAtMidSweep() {
        guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            isDisabled: false,
            colorScheme: .dark
        ) else {
            Issue.record("Failed to render dark sheen visibility card")
            return
        }
        let peak = image.peakLuminance(in: PlayoffCFPSheenContrastRects.chromeBand)
        #expect(peak > 0.11, "Dark sheen should read above flat black (peak=\(peak))")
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
            colorScheme: hostScheme
        ) else {
            Issue.record("Failed to render CFP card for contrast (\(hostScheme))")
            return
        }

        for rect in rects {
            let peakBackground = image.peakBackgroundLuminance(in: rect)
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
