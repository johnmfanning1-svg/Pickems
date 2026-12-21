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

    func testExportsLabelRectLuminanceDiagnosticsWhenOnRunner() throws {
        let base = try snapshotOutputDirectory().deletingLastPathComponent()
            .appendingPathComponent("playoff-cfp-sheen-diagnostics", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        let measurement = PlayoffCFPRenderMeasurementOptions(hidesLabelText: true)
        var report = "# CFP label-rect luminance diagnostics (team-color split)\n\n"

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let bands = PlayoffCFPContrastRects.liveIowaTennesseeContrastSamples(hostScheme: scheme)
            guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: PlayoffCFPCardSamples.liveIowaTennessee,
                liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                isDisabled: false,
                colorScheme: scheme,
                measurement: measurement
            ) else { continue }
            let schemeSlug = scheme == .dark ? "dark" : "light"
            report += "## live-iowa-tenn · \(schemeSlug)\n\n"
            for band in bands {
                let geometric = image.peakLuminance(in: band.rect)
                report += "- **\(band.slug)**: geometricPeak=\(geometric)\n"
                guard let crop = image.cropped(normalizedRect: band.rect),
                      let data = crop.pngData() else { continue }
                let name = "live-iowa-tenn-\(schemeSlug)-\(band.slug).png"
                try data.write(to: base.appendingPathComponent(name), options: .atomic)
            }
            report += "\n"
        }
        try report.data(using: .utf8)?.write(to: base.appendingPathComponent("report.md"), options: .atomic)
    }

    func testExportsCFPSheenVisibilityMetricsWhenOnRunner() throws {
        let base = try snapshotOutputDirectory().deletingLastPathComponent()
            .appendingPathComponent("playoff-cfp-sheen", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        var lines = "# CFP team-color split contrast (geometric ink hidden)\n\n"
        lines += "| Host | Sample | bgPeak | Ratio | Min |\n"
        lines += "|---|---|---:|---:|---:|\n"

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let samples = PlayoffCFPContrastRects.liveIowaTennesseeContrastSamples(hostScheme: scheme)
            let results = PlayoffCFPContrastMeasurement.measureContrast(
                hostScheme: scheme,
                game: PlayoffCFPCardSamples.liveIowaTennessee,
                liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                selectedTeamId: nil,
                samples: samples
            )
            let slug = scheme == .dark ? "dark" : "light"
            for result in results {
                lines += "| \(slug) | \(result.sample.slug) | "
                lines += "\(String(format: "%.4f", result.backgroundPeak)) | \(String(format: "%.2f", result.ratio)) | "
                lines += "\(String(format: "%.1f", result.sample.minimumRatio)) |\n"
            }
        }

        try lines.data(using: .utf8)?.write(to: base.appendingPathComponent("metrics.md"), options: .atomic)
    }

    func testExportsCFPFullCardMidSweepSnapshots() throws {
        let base = try fullCardMidSnapshotDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: PlayoffCFPCardSamples.finalMiamiUtah,
                liveCard: PlayoffCFPCardSamples.finalMiamiUtahCard,
                selectedTeamId: PlayoffCFPCardSamples.finalMiamiUtah.awayTeamId,
                isDisabled: true,
                colorScheme: scheme
            ) else {
                XCTFail("Failed to render full-card final MIA–UTAH \(scheme)")
                continue
            }
            guard let data = image.pngData() else {
                XCTFail("Missing PNG for full-card final \(scheme)")
                continue
            }
            let suffix = scheme == .dark ? "dark" : "light"
            try data.write(
                to: base.appendingPathComponent("final-mia-utah-\(suffix).png"),
                options: .atomic
            )
        }
    }

    func testExportsCFPSheenEvidenceWhenOnRunner() throws {
        let base = try snapshotOutputDirectory().deletingLastPathComponent()
            .appendingPathComponent("playoff-cfp-sheen", isDirectory: true)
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
                slug: "upcoming-mia-utah",
                game: SlateGame(
                    id: "cfp-upcoming-mia-utah",
                    espnEventId: "cfp-upcoming-mia-utah",
                    homeTeamId: "254",
                    homeTeamName: "Utah",
                    homeTeamAbbreviation: "UTAH",
                    homeTeamLogoURL: nil,
                    awayTeamId: "2390",
                    awayTeamName: "Miami",
                    awayTeamAbbreviation: "MIA",
                    awayTeamLogoURL: nil,
                    spread: 1.5,
                    spreadTeamId: "2390",
                    kickoff: PlayoffCFPCardSamples.finalMiamiUtahKickoff,
                    status: .scheduled,
                    homeScore: nil,
                    awayScore: nil,
                    winnerTeamId: nil,
                    isNeutralSite: true,
                    isPlayoff: true,
                    playoffRound: "quarterfinal",
                    eventNote: "College Football Playoff Quarterfinal at the Vrbo Fiesta Bowl"
                ),
                live: nil,
                selected: "2390",
                disabled: false
            ),
            ExportCase(
                slug: "final-mia-utah",
                game: PlayoffCFPCardSamples.finalMiamiUtah,
                live: PlayoffCFPCardSamples.finalMiamiUtahCard,
                selected: "2390",
                disabled: true
            ),
            ExportCase(
                slug: "live-iowa-tenn",
                game: PlayoffCFPCardSamples.liveIowaTennessee,
                live: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                selected: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                disabled: false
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
                guard let data = image.pngData() else {
                    XCTFail("Missing PNG data for \(export.slug) \(scheme)")
                    continue
                }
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
        let minInkPeak: CGFloat = scheme == .light ? 0.05 : 0.72
        XCTAssertGreaterThan(
            awayTeamPeak,
            minInkPeak,
            "Away team labels should not look disabled-gray (\(layout) \(scheme))",
            file: file,
            line: line
        )
        XCTAssertGreaterThan(scorePeak, minInkPeak, "Score ink baseline (\(layout) \(scheme))", file: file, line: line)
        XCTAssertGreaterThan(
            homePickPeak,
            minInkPeak,
            "BYU picked chip should not look disabled-gray (\(layout) \(scheme))",
            file: file,
            line: line
        )
        let chipInkTolerance: CGFloat = scheme == .light ? 0.40 : 0.18
        switch strengthPairing {
        case .comfortableChips:
            XCTAssertLessThan(
                abs(awayTeamPeak - scorePeak),
                chipInkTolerance,
                "Away team names should match score strength (\(layout) \(scheme))",
                file: file,
                line: line
            )
            XCTAssertLessThan(
                abs(homePickPeak - scorePeak),
                chipInkTolerance,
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

    private func fullCardMidSnapshotDirectory() throws -> URL {
        if let custom = ProcessInfo.processInfo.environment["CFP_FULLCARD_MID_SNAPSHOT_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return repoRoot.appendingPathComponent("build/cfp-fullcard-mid", isDirectory: true)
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
