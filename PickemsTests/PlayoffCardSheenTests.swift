import SwiftUI
import Testing
import UIKit
@testable import Pickems

#if DEBUG
/// Comfortable-row bands at 390×@2x with mid-sweep frozen (`PlayoffCardSheen.midSweepPhase`).
private struct PlayoffCFPSheenContrastRects {
    static let liveHomeName = CGRect(x: 0.56, y: 0.34, width: 0.36, height: 0.14)
    static let liveHomeAbbrev = CGRect(x: 0.68, y: 0.46, width: 0.14, height: 0.10)
    static let liveSpreadCaption = CGRect(x: 0.36, y: 0.50, width: 0.28, height: 0.24)

    static let upcomingHomeName = CGRect(x: 0.56, y: 0.34, width: 0.36, height: 0.14)
    static let upcomingHomeAbbrev = CGRect(x: 0.68, y: 0.46, width: 0.14, height: 0.10)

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
