import CoreGraphics
import SwiftUI
@testable import Pickems

#if DEBUG
/// One geometric contrast band on a CFP comfortable-row snapshot (780×382 @2x).
struct PlayoffCFPSheenContrastSample: Sendable {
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
/// Calibrated from CI `playoff-cfp-sheen` PNGs (~780×382 px).
enum PlayoffCFPSheenContrastRects {
    /// Pixel height of comfortable live/upcoming CFP snapshot (must match layout-preserving contrast renders).
    static let comfortableSnapshotPixelHeight: CGFloat = 382
    static let comfortableSnapshotPixelWidth: CGFloat = 780

    static let sweepPhaseSteps = 16

    static var sweepPhases: [CGFloat] {
        (0..<sweepPhaseSteps).map { CGFloat($0) / CGFloat(sweepPhaseSteps) }
    }

    /// Playoff rows force `.dark` semantic ink even in light host mode.
    private static let ink = PickemsSurfaces.dark

    private static func y(_ top: CGFloat, height: CGFloat) -> CGFloat {
        top / comfortableSnapshotPixelHeight
    }

    private static func h(_ pixels: CGFloat) -> CGFloat {
        pixels / comfortableSnapshotPixelHeight
    }

    private static func x(_ left: CGFloat, width: CGFloat) -> CGFloat {
        left / comfortableSnapshotPixelWidth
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

    /// Card interior only (excludes host screen padding); centers from CI sheen-on diagnostics.
    static let liveHeader = band(centerX: 0.17, centerY: y(71, height: 16), width: w(132), height: h(16))
    static let liveVersus = band(centerX: 0.485, centerY: y(204, height: 14), width: w(52), height: h(16))
    static let liveScore = band(centerX: 0.485, centerY: y(220, height: 18), width: w(88), height: h(22))
    static let liveQuarterCaption = band(centerX: 0.485, centerY: y(256, height: 16), width: w(64), height: h(20))
    static let liveAwayAbbrev = band(centerX: 0.195, centerY: y(130, height: 18), width: w(56), height: h(18))
    static let liveAwayName = band(centerX: 0.21, centerY: y(232, height: 16), width: w(44), height: h(16))
    /// Comfortable row shows team abbrevs (e.g. TENN), not full school names, under the logo.
    static let liveHomeName = band(centerX: 0.798, centerY: y(130, height: 18), width: w(72), height: h(18))
    static let liveHomeAbbrev = band(centerX: 0.798, centerY: y(130, height: 18), width: w(56), height: h(18))
    static let liveKickoffDate = band(centerX: 0.22, centerY: y(306, height: 14), width: w(168), height: h(16))
    static let liveSpreadLine = band(centerX: 0.64, centerY: y(308, height: 14), width: w(92), height: h(16))
    /// Legacy slug used in early #256 diagnostics.
    static let liveSpreadCaption = liveSpreadLine
    static let liveLineLockedPill = band(centerX: 0.84, centerY: y(308, height: 14), width: w(76), height: h(18))
    static let liveLineLockedPillBorder = band(centerX: 0.905, centerY: y(308, height: 14), width: w(18), height: h(18))

    static let upcomingHomeName = liveHomeName
    static let upcomingHomeAbbrev = liveHomeAbbrev

    static let liveComfortableLabels = [liveHomeName, liveHomeAbbrev, liveSpreadLine]
    static let upcomingComfortableLabels = [upcomingHomeName, upcomingHomeAbbrev]

    static let liveIowaTennesseeContrastSamples: [PlayoffCFPSheenContrastSample] = [
        PlayoffCFPSheenContrastSample(
            slug: "header",
            rect: liveHeader,
            foreground: PlayoffChrome.goldHighlightRGB()
        ),
        PlayoffCFPSheenContrastSample(slug: "versus", rect: liveVersus, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "score", rect: liveScore, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(
            slug: "quarterCaption",
            rect: liveQuarterCaption,
            foreground: PlayoffChrome.liveQuarterCaptionRGB()
        ),
        PlayoffCFPSheenContrastSample(slug: "awayAbbrev", rect: liveAwayAbbrev, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "awayName", rect: liveAwayName, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "homeAbbrev", rect: liveHomeAbbrev, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "homeName", rect: liveHomeName, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "kickoffDate", rect: liveKickoffDate, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "spreadLine", rect: liveSpreadLine, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "lineLockedPill", rect: liveLineLockedPill, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(
            slug: "lineLockedPillBorder",
            rect: liveLineLockedPillBorder,
            foreground: ink.textPrimary,
            minimumRatio: 3.0
        )
    ]

    /// Ink-overlap probe matches geometric contrast band (glyph-calibrated rects).
    static func inkOverlapProbe(for rect: CGRect) -> CGRect {
        rect
    }

    /// Expected peak gamma luma for a foreground ink (matches `UIImage` raster weighting).
    static func expectedInkPeakLuminance(for foreground: ColorContrast.RGB) -> CGFloat {
        CGFloat(max(foreground.r, foreground.g, foreground.b))
    }

    /// Peak luma floors for visible ink (gold header vs sampled glyph color).
    static func minimumVisibleInkPeak(for sample: PlayoffCFPSheenContrastSample) -> CGFloat {
        if sample.foreground == PlayoffChrome.goldHighlightRGB() {
            return 0.42
        }
        if sample.foreground == PickemsSurfaces.dark.textPrimary {
            return 0.72
        }
        return max(0.18, expectedInkPeakLuminance(for: sample.foreground) * 0.82)
    }

    /// #256 interior open-glass sweep mean floors (gamma-encoded luma, comment ×0.01 scale).
    static func interiorOpenGlassMinimumSweepMean(hostScheme: ColorScheme) -> CGFloat {
        hostScheme == .dark ? 0.303 : 0.267
    }

    static func chromeBandMinimumSweepMean(hostScheme: ColorScheme) -> CGFloat {
        hostScheme == .dark ? 0.303 : 0.267
    }

    /// Top open chrome between playoff header and team row (outside ink multiply corridors).
    static let chromeBand = band(centerX: 0.48, centerY: y(112, height: 26), width: w(128), height: h(30))

    /// Center open glass under header; excludes pick columns.
    static let interiorOpenGlass = band(centerX: 0.48, centerY: y(112, height: 26), width: w(128), height: h(30))

    /// Mid-sweep peak target: above #257 regressions (LGTM cited ~15.8 light / ~21.1 dark ×0.01).
    static func chromeBandMinimumPeak(hostScheme: ColorScheme) -> CGFloat {
        hostScheme == .dark ? 0.28 : 0.24
    }

    static let chromeBandMaximumSampleLuminance: CGFloat = 0.58

    /// Narrow center-glass strips (excludes team pick columns) where hard VS/score/Q3 masks were visible.
    static let maskEdgeProbeVersusColumn = band(
        centerX: 0.485,
        centerY: y(210, height: 64),
        width: w(68),
        height: h(72)
    )

    /// Footer glass between kickoff and spread (excludes pill / screen padding).
    static let maskEdgeProbeFooterGlass = band(
        centerX: 0.42,
        centerY: y(308, height: 14),
        width: w(220),
        height: h(22)
    )

    static let maskEdgeProbeLeftGutter = band(
        centerX: 0.355,
        centerY: y(200, height: 36),
        width: w(30),
        height: h(44)
    )

    static let maskEdgeProbeRightGutter = band(
        centerX: 0.615,
        centerY: y(200, height: 36),
        width: w(30),
        height: h(44)
    )

    static let maskEdgeProbeTopOpenGlass = band(
        centerX: 0.48,
        centerY: y(120, height: 22),
        width: w(96),
        height: h(26)
    )

    static let maskEdgeProbeRegions: [CGRect] = [
        maskEdgeProbeVersusColumn,
        maskEdgeProbeFooterGlass,
        maskEdgeProbeLeftGutter,
        maskEdgeProbeRightGutter,
        maskEdgeProbeTopOpenGlass
    ]

    /// Open-glass rects averaged for sweep visibility (excludes VS/score multiply column).
    static let visibilitySweepRegions: [CGRect] = [
        interiorOpenGlass,
        maskEdgeProbeTopOpenGlass,
        maskEdgeProbeLeftGutter,
        maskEdgeProbeRightGutter
    ]

    /// Glass surface luma band for adjacent-step probes (lower bound admits more sweep pixels).
    static let maskEdgeSurfaceLuminanceRange: ClosedRange<CGFloat> = 0.015...0.38

    /// Max adjacent pixel luma step on glass inside probe rects (ink hidden); hard rectangular masks fail.
    static let maskEdgeMaximumLuminanceStep: CGFloat = 0.062
}
#endif
