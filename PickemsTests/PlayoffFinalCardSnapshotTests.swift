import SwiftUI
import XCTest
@testable import Pickems

@MainActor
final class PlayoffFinalCardSnapshotTests: XCTestCase {
    func testRendersFinalComfortableCFPRow() {
        XCTAssertNotNil(PlayoffFinalCardRenderer.renderComfortable(colorScheme: .light))
        XCTAssertNotNil(PlayoffFinalCardRenderer.renderComfortable(colorScheme: .dark))
    }

    func testRendersFinalDenseCFPRow() {
        XCTAssertNotNil(PlayoffFinalCardRenderer.renderDense(colorScheme: .light))
        XCTAssertNotNil(PlayoffFinalCardRenderer.renderDense(colorScheme: .dark))
    }

    /// Regression guard for disabled plain-button fade washing out locked playoff team labels.
    func testLockedPlayoffTeamNameGlyphsUsePrimaryInk() {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            guard let image = PlayoffFinalCardRenderer.renderComfortable(colorScheme: scheme) else {
                XCTFail("Failed to render \(scheme)")
                continue
            }
            assertLockedPlayoffInkBrightness(
                image: image,
                scheme: scheme,
                rects: .comfortableFinalRow,
                strengthPairing: .comfortableChips
            )
        }
    }

    func testLockedPlayoffDenseTeamNameGlyphsUsePrimaryInk() {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            guard let image = PlayoffFinalCardRenderer.renderDense(colorScheme: scheme) else {
                XCTFail("Failed to render dense \(scheme)")
                continue
            }
            assertLockedPlayoffInkBrightness(
                image: image,
                scheme: scheme,
                rects: .denseFinalRow,
                strengthPairing: .densePillTitles
            )
        }
    }

    func testExportsCFPSheenEvidenceWhenOnRunner() throws {
        let base = try snapshotOutputDirectory().deletingLastPathComponent().appendingPathComponent("playoff-cfp-sheen", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        struct ExportCase {
            let slug: String
            let game: SlateGame
            let live: ESPNLiveGameCard?
            let selected: String
            let disabled: Bool
        }

        let cases: [ExportCase] = [
            ExportCase(
                slug: "live-iowa-tenn",
                game: PlayoffCFPCardSamples.liveIowaTennessee,
                live: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                selected: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                disabled: false
            ),
            ExportCase(
                slug: "upcoming-bois-tex",
                game: PlayoffCFPCardSamples.upcomingBoiseTexas,
                live: nil,
                selected: PlayoffCFPCardSamples.upcomingBoiseTexas.awayTeamId,
                disabled: false
            ),
            ExportCase(
                slug: "final-iu-byu",
                game: PlayoffCFPCardSamples.finalIUByu,
                live: PlayoffCFPCardSamples.finalIUByuCard,
                selected: "252",
                disabled: true
            )
        ]

        for export in cases {
            for scheme in [ColorScheme.light, ColorScheme.dark] {
                guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                    game: export.game,
                    liveCard: export.live,
                    selectedTeamId: export.selected,
                    isDisabled: export.disabled,
                    colorScheme: scheme
                ) else {
                    XCTFail("Failed to render \(export.slug) \(scheme)")
                    continue
                }
                guard let data = image.pngData() else { continue }
                let suffix = scheme == .dark ? "dark" : "light"
                try data.write(to: base.appendingPathComponent("\(export.slug)-\(suffix).png"), options: .atomic)
            }
        }
    }

    func testExportsRenderedSnapshotsWhenOnRunner() throws {
        let base = try snapshotOutputDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        try exportSnapshots(base: base, prefix: "after", layout: .comfortable) {
            PlayoffFinalCardRenderer.renderComfortable(colorScheme: $0)
        }
        try exportSnapshots(base: base, prefix: "after-dense", layout: .dense) {
            PlayoffFinalCardRenderer.renderDense(colorScheme: $0)
        }
    }

    private func assertLockedPlayoffInkBrightness(
        image: UIImage,
        scheme: ColorScheme,
        rects: PlayoffFinalInkSampleRects,
        strengthPairing: PlayoffFinalInkStrengthPairing,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let awayTeamPeak = image.peakLuminance(in: rects.awayTeamTitle)
        let scorePeak = image.peakLuminance(in: rects.score)
        let homePickPeak = image.peakLuminance(in: rects.homePickTitle)
        let layout = strengthPairing.layoutLabel
        XCTAssertGreaterThan(
            awayTeamPeak,
            0.72,
            "Away team labels should not look disabled-gray (\(layout) \(scheme))",
            file: file,
            line: line
        )
        XCTAssertGreaterThan(scorePeak, 0.72, "Score ink baseline (\(layout) \(scheme))", file: file, line: line)
        XCTAssertGreaterThan(
            homePickPeak,
            0.72,
            "BYU picked chip should not look disabled-gray (\(layout) \(scheme))",
            file: file,
            line: line
        )
        switch strengthPairing {
        case .comfortableChips:
            XCTAssertLessThan(
                abs(awayTeamPeak - scorePeak),
                0.18,
                "Away team names should match score strength (\(layout) \(scheme))",
                file: file,
                line: line
            )
            XCTAssertLessThan(
                abs(homePickPeak - scorePeak),
                0.18,
                "BYU pick title should match score strength (\(layout) \(scheme))",
                file: file,
                line: line
            )
        case .densePillTitles:
            XCTAssertLessThan(
                abs(homePickPeak - awayTeamPeak),
                0.18,
                "Dense pill titles should share the same ink strength (\(layout) \(scheme))",
                file: file,
                line: line
            )
        }
    }

    private enum PlayoffFinalSnapshotLayout {
        case comfortable
        case dense

        var intendedMinimumHeight: CGFloat {
            switch self {
            case .comfortable: return 80
            case .dense: return 80
            }
        }

        func assertMinimumHeight(_ height: CGFloat, prefix: String, scheme: ColorScheme) {
            switch self {
            case .comfortable:
                XCTAssertGreaterThan(height, intendedMinimumHeight, "Unexpected snapshot height for \(prefix) \(scheme)")
            case .dense:
                // Dense fixture renders a single 80pt-tall row at @2x (160px); >= is intentional, not a relaxed threshold.
                XCTAssertGreaterThanOrEqual(height, intendedMinimumHeight, "Unexpected snapshot height for \(prefix) \(scheme)")
            }
        }
    }

    private enum PlayoffFinalInkStrengthPairing {
        case comfortableChips
        case densePillTitles

        var layoutLabel: String {
            switch self {
            case .comfortableChips: return "comfortable"
            case .densePillTitles: return "dense"
            }
        }
    }

    private func exportSnapshots(
        base: URL,
        prefix: String,
        layout: PlayoffFinalSnapshotLayout,
        render: (ColorScheme) -> UIImage?
    ) throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            guard let image = render(scheme) else {
                XCTFail("Failed to render \(prefix) \(scheme)")
                continue
            }
            XCTAssertGreaterThan(image.size.width, 100)
            layout.assertMinimumHeight(image.size.height, prefix: prefix, scheme: scheme)
            guard let data = image.pngData() else {
                XCTFail("Missing PNG data for \(prefix) \(scheme)")
                continue
            }
            let suffix = scheme == .dark ? "dark" : "light"
            let name = "\(prefix)-\(suffix).png"
            try data.write(to: base.appendingPathComponent(name), options: .atomic)
        }
    }

    private func snapshotOutputDirectory() throws -> URL {
        if let custom = ProcessInfo.processInfo.environment["PLAYOFF_FINAL_CARD_SNAPSHOT_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return repoRoot.appendingPathComponent("build/playoff-final-card", isDirectory: true)
    }
}

/// Normalized top-left sample bands tuned per layout (see #255 review / CI snapshots).
private struct PlayoffFinalInkSampleRects {
    let awayTeamTitle: CGRect
    let score: CGRect
    let homePickTitle: CGRect

    /// Comfortable chips: center score column; BYU band samples the abbrev only (excludes top-trailing checkmark).
    static let comfortableFinalRow = PlayoffFinalInkSampleRects(
        awayTeamTitle: CGRect(x: 0.06, y: 0.38, width: 0.28, height: 0.36),
        score: CGRect(x: 0.40, y: 0.34, width: 0.22, height: 0.30),
        homePickTitle: CGRect(x: 0.72, y: 0.51, width: 0.08, height: 0.08)
    )

    /// Dense one-line row (780×160 @2x): IU abbrev ~x70–90, BYU picked title ~x170–215, y ~72–88; score ~x748+.
    static let denseFinalRow = PlayoffFinalInkSampleRects(
        awayTeamTitle: CGRect(x: 70.0 / 780.0, y: 72.0 / 160.0, width: 20.0 / 780.0, height: 16.0 / 160.0),
        score: CGRect(x: 0.84, y: 0.42, width: 0.12, height: 0.28),
        homePickTitle: CGRect(x: 170.0 / 780.0, y: 72.0 / 160.0, width: 45.0 / 780.0, height: 16.0 / 160.0)
    )
}

private extension UIImage {
    /// Peak gamma-encoded luma in a normalized top-left rect (samples via explicit bitmap rasterization).
    func peakLuminance(in normalizedRect: CGRect) -> CGFloat {
        guard let cgImage else { return 0 }
        let pixelWidth = cgImage.width
        let pixelHeight = cgImage.height
        guard pixelWidth > 0, pixelHeight > 0 else { return 0 }

        let sampleRect = CGRect(
            x: normalizedRect.minX * CGFloat(pixelWidth),
            y: normalizedRect.minY * CGFloat(pixelHeight),
            width: normalizedRect.width * CGFloat(pixelWidth),
            height: normalizedRect.height * CGFloat(pixelHeight)
        ).integral

        let width = Int(sampleRect.width)
        let height = Int(sampleRect.height)
        guard width > 0, height > 0 else { return 0 }

        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }

        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(
            cgImage,
            in: CGRect(
                x: -sampleRect.origin.x,
                y: -sampleRect.origin.y,
                width: CGFloat(pixelWidth),
                height: CGFloat(pixelHeight)
            )
        )

        var peak: CGFloat = 0
        for index in stride(from: 0, to: rgba.count, by: 4) {
            let r = CGFloat(rgba[index]) / 255
            let g = CGFloat(rgba[index + 1]) / 255
            let b = CGFloat(rgba[index + 2]) / 255
            peak = max(peak, 0.2126 * r + 0.7152 * g + 0.0722 * b)
        }
        return peak
    }
}