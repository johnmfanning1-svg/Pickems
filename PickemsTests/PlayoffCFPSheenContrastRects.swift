import CoreGraphics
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

    static let liveHeader = band(centerX: 0.20, centerY: y(52, height: 16), width: 0.36, height: h(20))
    static let liveVersus = band(centerX: 0.48, centerY: y(198, height: 14), width: w(56), height: h(18))
    static let liveScore = band(centerX: 0.48, centerY: y(218, height: 22), width: w(120), height: h(28))
    static let liveQuarterCaption = band(centerX: 0.48, centerY: y(248, height: 16), width: w(64), height: h(20))
    static let liveAwayAbbrev = band(centerX: 0.20, centerY: y(258, height: 20), width: w(72), height: h(22))
    static let liveAwayName = band(centerX: 0.20, centerY: y(232, height: 22), width: w(96), height: h(24))
    static let liveHomeName = band(centerX: 0.81, centerY: y(232, height: 22), width: w(140), height: h(24))
    static let liveHomeAbbrev = band(centerX: 0.80, centerY: y(258, height: 20), width: w(72), height: h(22))
    static let liveKickoffDate = band(centerX: 0.24, centerY: y(306, height: 16), width: w(200), height: h(20))
    static let liveSpreadLine = band(centerX: 0.64, centerY: y(308, height: 16), width: w(110), height: h(20))
    /// Legacy slug used in early #256 diagnostics.
    static let liveSpreadCaption = liveSpreadLine
    static let liveLineLockedPill = band(centerX: 0.84, centerY: y(308, height: 16), width: w(92), height: h(22))
    static let liveLineLockedPillBorder = band(centerX: 0.88, centerY: y(308, height: 16), width: w(24), height: h(22))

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
        PlayoffCFPSheenContrastSample(slug: "versus", rect: liveVersus, foreground: ink.textSecondary),
        PlayoffCFPSheenContrastSample(slug: "score", rect: liveScore, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "quarterCaption", rect: liveQuarterCaption, foreground: ink.warning),
        PlayoffCFPSheenContrastSample(slug: "awayAbbrev", rect: liveAwayAbbrev, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "awayName", rect: liveAwayName, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "homeAbbrev", rect: liveHomeAbbrev, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "homeName", rect: liveHomeName, foreground: ink.textPrimary),
        PlayoffCFPSheenContrastSample(slug: "kickoffDate", rect: liveKickoffDate, foreground: ink.textSecondary),
        PlayoffCFPSheenContrastSample(slug: "spreadLine", rect: liveSpreadLine, foreground: ink.textSecondary),
        PlayoffCFPSheenContrastSample(slug: "lineLockedPill", rect: liveLineLockedPill, foreground: ink.textSecondary),
        PlayoffCFPSheenContrastSample(
            slug: "lineLockedPillBorder",
            rect: liveLineLockedPillBorder,
            foreground: ink.textSecondary,
            minimumRatio: 3.0
        )
    ]

    /// Chrome gap on card glass between playoff header and team row.
    static let chromeBand = band(centerX: 0.48, centerY: y(168, height: 20), width: w(96), height: h(24))

    /// Meaningful visibility floor for sheen in non-text chrome (above pre-#256 ~0.11 dark peak).
    static let chromeBandMinimumPeak: CGFloat = 0.16
    static let chromeBandMaximumSampleLuminance: CGFloat = 0.36
}
#endif