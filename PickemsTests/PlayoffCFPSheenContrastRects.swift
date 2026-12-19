import CoreGraphics
@testable import Pickems

#if DEBUG
/// Geometric label bands for comfortable CFP exports at 390×@2x (`ShareCardRenderer` scale 2).
/// Calibrated from CI `playoff-cfp-sheen` PNGs (~780×382 px): home team name, abbrev, spread meta.
enum PlayoffCFPSheenContrastRects {
    /// Pixel height of comfortable live/upcoming CFP snapshot (must match layout-preserving contrast renders).
    static let comfortableSnapshotPixelHeight: CGFloat = 382

    private static func y(_ top: CGFloat, height: CGFloat) -> CGFloat {
        top / comfortableSnapshotPixelHeight
    }

    private static func h(_ pixels: CGFloat) -> CGFloat {
        pixels / comfortableSnapshotPixelHeight
    }

    static let liveHomeName = CGRect(x: 0.58, y: y(226, height: 23), width: 0.30, height: h(23))
    static let liveHomeAbbrev = CGRect(x: 0.70, y: y(258, height: 22), width: 0.10, height: h(22))
    static let liveSpreadCaption = CGRect(x: 0.38, y: y(290, height: 35), width: 0.22, height: h(35))

    static let upcomingHomeName = liveHomeName
    static let upcomingHomeAbbrev = liveHomeAbbrev

    static let liveComfortableLabels = [liveHomeName, liveHomeAbbrev, liveSpreadCaption]
    static let upcomingComfortableLabels = [upcomingHomeName, upcomingHomeAbbrev]

    /// Chrome gap on card glass between playoff header and team row (avoids host screen padding).
    static let chromeBand = CGRect(x: 0.38, y: 0.36, width: 0.18, height: 0.07)

    /// Meaningful visibility floor for sheen in non-text chrome (above pre-#256 ~0.11 dark peak).
    static let chromeBandMinimumPeak: CGFloat = 0.16
}
#endif