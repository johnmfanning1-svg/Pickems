import CoreGraphics
import SwiftUI
@testable import Pickems

#if DEBUG
/// One geometric contrast band on a CFP comfortable-row snapshot (780×382 @2x).
struct PlayoffCFPContrastSample: Sendable {
    let slug: String
    let rect: CGRect
    let foreground: ColorContrast.RGB
    let minimumRatio: Double

    init(
        slug: String,
        rect: CGRect,
        foreground: ColorContrast.RGB,
        minimumRatio: Double = ColorContrast.minimumAccentContrast
    ) {
        self.slug = slug
        self.rect = rect
        self.foreground = foreground
        self.minimumRatio = minimumRatio
    }
}

/// Geometric label bands for comfortable CFP exports at 390×@2x (`ShareCardRenderer` scale 2).
enum PlayoffCFPContrastRects {
    static let comfortableSnapshotPixelHeight: CGFloat = 382
    static let comfortableSnapshotPixelWidth: CGFloat = 780

    private static func y(_ top: CGFloat, height: CGFloat) -> CGFloat {
        top / comfortableSnapshotPixelHeight
    }

    private static func h(_ pixels: CGFloat) -> CGFloat {
        pixels / comfortableSnapshotPixelHeight
    }

    private static func w(_ pixels: CGFloat) -> CGFloat {
        pixels / comfortableSnapshotPixelWidth
    }

    private static func band(centerX: CGFloat, centerY: CGFloat, width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(
            x: centerX - width * 0.5,
            y: centerY - height * 0.5,
            width: width,
            height: height
        )
    }

  // Full event-note header band (comfortable layout reference: 780×382; taller exports rescale in measurement).
    static let liveHeader = band(centerX: 0.30, centerY: y(66, height: 34), width: w(290), height: h(34))
    static let liveVersus = band(centerX: 0.485, centerY: y(204, height: 14), width: w(52), height: h(16))
    static let liveScore = band(centerX: 0.485, centerY: y(220, height: 18), width: w(88), height: h(22))
    static let liveQuarterCaption = band(centerX: 0.485, centerY: y(256, height: 16), width: w(64), height: h(20))
    static let liveAwayAbbrev = band(centerX: 0.195, centerY: y(185.5, height: 14), width: w(56), height: h(14))
    static let liveAwayName = band(centerX: 0.21, centerY: y(238, height: 24), width: w(72), height: h(24))
    static let liveHomeName = band(centerX: 0.810, centerY: y(238, height: 24), width: w(88), height: h(24))
    static let liveHomeAbbrev = band(centerX: 0.798, centerY: y(185.5, height: 14), width: w(56), height: h(14))
    static let liveKickoffDate = band(centerX: 0.22, centerY: y(306, height: 14), width: w(168), height: h(16))
    static let liveSpreadLine = band(centerX: 0.64, centerY: y(308, height: 14), width: w(92), height: h(16))
    static let liveLineLockedPill = band(centerX: 0.84, centerY: y(308, height: 14), width: w(76), height: h(18))
    static let liveLineLockedPillBorder = band(centerX: 0.905, centerY: y(308, height: 14), width: w(18), height: h(18))

    static let upcomingAwayName = liveAwayName
    static let upcomingAwayAbbrev = liveAwayAbbrev
    static let upcomingHomeName = liveHomeName
    static let upcomingHomeAbbrev = liveHomeAbbrev

    static let liveComfortableLabels = [liveAwayAbbrev, liveAwayName, liveHomeAbbrev, liveHomeName, liveSpreadLine]
    static let upcomingComfortableLabels = [
        upcomingAwayAbbrev,
        upcomingAwayName,
        upcomingHomeAbbrev,
        upcomingHomeName,
        liveSpreadLine
    ]

    static func comfortableContrastSamples(hostScheme: ColorScheme, game: SlateGame, isFinal: Bool) -> [PlayoffCFPContrastSample] {
        let ink = PlayoffChrome.ink(hostAppearance: hostScheme)
        return [
            PlayoffCFPContrastSample(
                slug: "header",
                rect: liveHeader,
                foreground: PlayoffChrome.goldHighlightRGB(hostAppearance: hostScheme)
            ),
            PlayoffCFPContrastSample(slug: "versus", rect: liveVersus, foreground: ink.textPrimary),
            PlayoffCFPContrastSample(slug: "score", rect: liveScore, foreground: ink.textPrimary),
            PlayoffCFPContrastSample(
                slug: "quarterCaption",
                rect: liveQuarterCaption,
                foreground: game.status == .voided
                    ? GamePickRowPresentation.voidedStatusLabelRGB(
                        hostAppearance: hostScheme,
                        onPlayoffGlass: true
                    )
                    : PlayoffChrome.liveQuarterCaptionRGB(
                        awayTeamId: game.awayTeamId,
                        homeTeamId: game.homeTeamId,
                        winnerTeamId: game.winnerTeamId,
                        isFinal: isFinal,
                        hostAppearance: hostScheme,
                        glassCompleted: isFinal
                    )
            ),
            PlayoffCFPContrastSample(slug: "awayAbbrev", rect: liveAwayAbbrev, foreground: ink.textPrimary),
            PlayoffCFPContrastSample(slug: "awayName", rect: liveAwayName, foreground: ink.textPrimary),
            PlayoffCFPContrastSample(slug: "homeAbbrev", rect: liveHomeAbbrev, foreground: ink.textPrimary),
            PlayoffCFPContrastSample(slug: "homeName", rect: liveHomeName, foreground: ink.textPrimary),
            PlayoffCFPContrastSample(slug: "kickoffDate", rect: liveKickoffDate, foreground: ink.textPrimary),
            PlayoffCFPContrastSample(slug: "spreadLine", rect: liveSpreadLine, foreground: ink.textPrimary),
            PlayoffCFPContrastSample(slug: "lineLockedPill", rect: liveLineLockedPill, foreground: ink.pillText),
            PlayoffCFPContrastSample(
                slug: "lineLockedPillBorder",
                rect: liveLineLockedPillBorder,
                foreground: ink.textPrimary,
                minimumRatio: 3.0
            )
        ]
    }

    static func liveIowaTennesseeContrastSamples(hostScheme: ColorScheme) -> [PlayoffCFPContrastSample] {
        comfortableContrastSamples(
            hostScheme: hostScheme,
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            isFinal: false
        )
    }

    static func inkOverlapProbe(for sample: PlayoffCFPContrastSample) -> CGRect {
        switch sample.slug {
        case "homeName":
            return liveHomeAbbrev
        case "awayName":
            return liveAwayAbbrev
        default:
            return sample.rect
        }
    }

    static func expectedInkPeakLuminance(for foreground: ColorContrast.RGB) -> CGFloat {
        CGFloat(max(foreground.r, foreground.g, foreground.b))
    }

    /// Label bands used only for true-surface sampling (excludes long name rows that overlap tint).
    static let liveSurfaceSamplingRects = [liveAwayAbbrev, liveHomeAbbrev, liveSpreadLine]
    static let upcomingSurfaceSamplingRects = [upcomingAwayAbbrev, upcomingHomeAbbrev, liveSpreadLine]

    static func minimumVisibleInkPeak(for sample: PlayoffCFPContrastSample, hostScheme: ColorScheme) -> CGFloat {
        if sample.slug == "quarterCaption" {
            return hostScheme == .light ? 0.10 : 0.16
        }
        if sample.foreground == PlayoffChrome.goldHighlightRGB(hostAppearance: hostScheme) {
            return hostScheme == .light ? 0.28 : 0.42
        }
        if sample.foreground == PlayoffChrome.ink(hostAppearance: hostScheme).textPrimary {
            return hostScheme == .light ? 0.06 : 0.72
        }
        return max(0.18, expectedInkPeakLuminance(for: sample.foreground) * 0.82)
    }
}
#endif