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

        struct SampleBand: Sendable {
            let slug: String
            let rect: CGRect
        }

        var bands: [SampleBand] = PlayoffCFPSheenContrastRects.liveIowaTennesseeContrastSamples.map {
            SampleBand(slug: $0.slug, rect: $0.rect)
        }
        bands.append(SampleBand(slug: "chromeBand", rect: PlayoffCFPSheenContrastRects.chromeBand))
        bands.append(SampleBand(slug: "upcomingHomeName", rect: PlayoffCFPSheenContrastRects.upcomingHomeName))
        bands.append(SampleBand(slug: "upcomingHomeAbbrev", rect: PlayoffCFPSheenContrastRects.upcomingHomeAbbrev))

        var report = "# CFP label-rect luminance diagnostics\n\n"
        report += "Geometric sampling: `PLAYOFF_CONTRAST_HIDE_LABEL_TEXT=1`, full rect `peakLuminance` (no cutoff).\n\n"

        func appendDiagnostics(
            title: String,
            game: SlateGame,
            live: ESPNLiveGameCard?,
            selected: String,
            sheenDisabled: Bool
        ) throws {
            let measurement = PlayoffCFPRenderMeasurementOptions(
                hidesLabelText: true,
                sheenDisabled: sheenDisabled
            )

            for scheme in [ColorScheme.light, ColorScheme.dark] {
                guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                    game: game,
                    liveCard: live,
                    selectedTeamId: selected,
                    isDisabled: false,
                    colorScheme: scheme,
                    measurement: measurement
                ) else {
                    XCTFail("Diagnostics render failed \(title) \(scheme)")
                    continue
                }
                let schemeSlug = scheme == .dark ? "dark" : "light"
                let sheenSlug = sheenDisabled ? "sheen-off" : "sheen-on"
                report += "## \(title) · \(schemeSlug) · \(sheenSlug)\n\n"
                report += "Image \(Int(image.size.width * image.scale))×\(Int(image.size.height * image.scale)) px\n\n"

                for band in bands {
                    let geometric = image.peakLuminance(in: band.rect)
                    let legacy = image.peakBackgroundLuminanceLegacyGlyphCutoff(in: band.rect)
                    let filtered = image.peakBackgroundLuminanceFiltered(in: band.rect)
                    let brightestGeometric = image.brightestPixel(in: band.rect, maxLuminance: nil)
                    report += "- **\(band.slug)**: geometricPeak=\(geometric) legacyFilteredPeak=\(legacy) luminanceFilteredPeak=\(filtered)\n"
                    if let brightestGeometric {
                        report += "  - geometricBrightest: \(brightestGeometric.rgbDescription)\n"
                    }
                    guard let crop = image.cropped(normalizedRect: band.rect),
                          let data = crop.pngData() else { continue }
                    let name = "\(title)-\(schemeSlug)-\(sheenSlug)-\(band.slug).png"
                    try data.write(to: base.appendingPathComponent(name), options: .atomic)
                    report += "  - crop: `\(name)`\n"
                }
                report += "\n"
            }
        }

        try appendDiagnostics(
            title: "live-iowa-tenn",
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            live: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selected: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            sheenDisabled: true
        )
        try appendDiagnostics(
            title: "live-iowa-tenn",
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            live: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selected: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            sheenDisabled: false
        )
        try appendDiagnostics(
            title: "upcoming-bois-tex",
            game: PlayoffCFPCardSamples.upcomingBoiseTexas,
            live: nil,
            selected: PlayoffCFPCardSamples.upcomingBoiseTexas.awayTeamId,
            sheenDisabled: true
        )

        try report.data(using: .utf8)?.write(to: base.appendingPathComponent("report.md"), options: .atomic)
    }

    func testExportsCFPSheenVisibilityMetricsWhenOnRunner() throws {
        let base = try snapshotOutputDirectory().deletingLastPathComponent()
            .appendingPathComponent("playoff-cfp-sheen", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        var lines = "# CFP sheen visibility + worst-case contrast (live Iowa–Tenn)\n\n"
        lines += "Sweep phases: \(PlayoffCFPSheenContrastRects.sweepPhaseSteps) steps across the cycle. "
        lines += "Each row is the **worst** ratio for that rect across phases.\n\n"
        lines += "## Open-glass sweep metrics (live Iowa–Tenn)\n\n"
        lines += "| Host | Phase kind | Interior mean luma | Chrome band mean luma | Chrome band peak | Interior floor | Chrome mean floor |\n"
        lines += "|---|---|---:|---:|---:|---:|---:|\n"

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let hostSlug = scheme == .dark ? "dark" : "light"
            var sweepMeans: [CGFloat] = []
            var sweepChromeMeans: [CGFloat] = []
            var sweepChromePeaks: [CGFloat] = []
            for phase in PlayoffCFPSheenContrastRects.sweepPhases {
                let measurement = PlayoffCFPRenderMeasurementOptions(
                    hidesLabelText: true,
                    sheenPhase: phase
                )
                guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                    game: PlayoffCFPCardSamples.liveIowaTennessee,
                    liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                    selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                    isDisabled: false,
                    colorScheme: scheme,
                    measurement: measurement
                ) else { continue }
                let openRegionMeans = PlayoffCFPSheenContrastRects.visibilitySweepRegions.map {
                    image.meanLuminance(in: $0)
                }
                let openRegionPeaks = PlayoffCFPSheenContrastRects.visibilitySweepRegions.map {
                    image.peakLuminance(in: $0)
                }
                let openMeanSpatial = openRegionMeans.isEmpty
                    ? 0
                    : openRegionMeans.reduce(0, +) / CGFloat(openRegionMeans.count)
                let openPeak = openRegionPeaks.max() ?? 0
                sweepMeans.append(openMeanSpatial * 0.15 + openPeak * 0.85)
                let chromeMean = image.meanLuminance(in: PlayoffCFPSheenContrastRects.chromeBand)
                let chromePeakSpatial = image.peakLuminance(in: PlayoffCFPSheenContrastRects.chromeBand)
                sweepChromeMeans.append(chromeMean * 0.15 + chromePeakSpatial * 0.85)
                let chromePeak = image.brightestPixel(
                    in: PlayoffCFPSheenContrastRects.chromeBand,
                    maxLuminance: PlayoffCFPSheenContrastRects.chromeBandMaximumSampleLuminance
                )?.luminance ?? 0
                sweepChromePeaks.append(chromePeak)
            }
            let meanAcrossSweep = sweepMeans.isEmpty
                ? 0
                : sweepMeans.reduce(0, +) / CGFloat(sweepMeans.count)
            let chromeMeanAcrossSweep = sweepChromeMeans.isEmpty
                ? 0
                : sweepChromeMeans.reduce(0, +) / CGFloat(sweepChromeMeans.count)
            let peakBandAcrossSweep = sweepChromePeaks.max() ?? 0
            let interiorFloor = PlayoffCFPSheenContrastRects.interiorOpenGlassMinimumSweepMean(hostScheme: scheme)
            let chromeMeanFloor = PlayoffCFPSheenContrastRects.chromeBandMinimumSweepMean(hostScheme: scheme)
            let midMean: CGFloat = {
                guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                    game: PlayoffCFPCardSamples.liveIowaTennessee,
                    liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                    selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                    isDisabled: false,
                    colorScheme: scheme,
                    measurement: PlayoffCFPRenderMeasurementOptions(
                        hidesLabelText: true,
                        sheenPhase: PlayoffCardSheen.midSweepPhase
                    )
                ) else { return 0 }
                let openRegionMeans = PlayoffCFPSheenContrastRects.visibilitySweepRegions.map {
                    image.meanLuminance(in: $0)
                }
                guard !openRegionMeans.isEmpty else { return 0 }
                return openRegionMeans.reduce(0, +) / CGFloat(openRegionMeans.count)
            }()
            let midChromePeak: CGFloat = {
                guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                    game: PlayoffCFPCardSamples.liveIowaTennessee,
                    liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                    selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                    isDisabled: false,
                    colorScheme: scheme,
                    measurement: PlayoffCFPRenderMeasurementOptions(sheenPhase: PlayoffCardSheen.midSweepPhase)
                ) else { return 0 }
                return image.brightestPixel(
                    in: PlayoffCFPSheenContrastRects.chromeBand,
                    maxLuminance: PlayoffCFPSheenContrastRects.chromeBandMaximumSampleLuminance
                )?.luminance ?? 0
            }()
            lines += "| \(hostSlug) | sweep mean | \(String(format: "%.4f", meanAcrossSweep)) | "
            lines += "\(String(format: "%.4f", chromeMeanAcrossSweep)) | "
            lines += "\(String(format: "%.4f", peakBandAcrossSweep)) | "
            lines += "\(String(format: "%.3f", interiorFloor)) | \(String(format: "%.3f", chromeMeanFloor)) |\n"
            let midChromeMean: CGFloat = {
                guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                    game: PlayoffCFPCardSamples.liveIowaTennessee,
                    liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                    selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                    isDisabled: false,
                    colorScheme: scheme,
                    measurement: PlayoffCFPRenderMeasurementOptions(
                        hidesLabelText: true,
                        sheenPhase: PlayoffCardSheen.midSweepPhase
                    )
                ) else { return 0 }
                return image.meanLuminance(in: PlayoffCFPSheenContrastRects.chromeBand)
            }()
            lines += "| \(hostSlug) | mid @ \(String(format: "%.2f", PlayoffCardSheen.midSweepPhase)) | "
            lines += "\(String(format: "%.4f", midMean)) | \(String(format: "%.4f", midChromeMean)) | "
            lines += "\(String(format: "%.4f", midChromePeak)) | "
            lines += "\(String(format: "%.3f", interiorFloor)) | \(String(format: "%.3f", chromeMeanFloor)) |\n"
        }

        lines += "\n## Mid-phase render time (live Iowa–Tenn comfortable, 16 phases)\n\n"
        lines += "| Host | Sheen | Avg ms / phase |\n"
        lines += "|---|---|---:|\n"
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let hostSlug = scheme == .dark ? "dark" : "light"
            let withSheen = PlayoffCFPSheenContrastMeasurement.measureAveragePhaseRenderMilliseconds(
                hostScheme: scheme,
                sheenDisabled: false
            )
            let withoutSheen = PlayoffCFPSheenContrastMeasurement.measureAveragePhaseRenderMilliseconds(
                hostScheme: scheme,
                sheenDisabled: true
            )
            lines += "| \(hostSlug) | on | \(String(format: "%.2f", withSheen)) |\n"
            lines += "| \(hostSlug) | off | \(String(format: "%.2f", withoutSheen)) |\n"
        }

        lines += "\n| Host | Sample | Worst phase | bgPeak | Ratio | Min |\n"
        lines += "|---|---|---|---:|---:|---:|\n"

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let results = PlayoffCFPSheenContrastMeasurement.measureWorstCases(
                hostScheme: scheme,
                game: PlayoffCFPCardSamples.liveIowaTennessee,
                liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                selectedTeamId: nil,
                samples: PlayoffCFPSheenContrastRects.liveIowaTennesseeContrastSamples
            )
            let slug = scheme == .dark ? "dark" : "light"
            for worst in results {
                lines += "| \(slug) | \(worst.sample.slug) | \(String(format: "%.3f", worst.phase)) | "
                lines += "\(String(format: "%.4f", worst.backgroundPeak)) | \(String(format: "%.2f", worst.ratio)) | "
                lines += "\(String(format: "%.1f", worst.sample.minimumRatio)) |\n"
            }
            guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                game: PlayoffCFPCardSamples.liveIowaTennessee,
                liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
                selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
                isDisabled: false,
                colorScheme: scheme
            ) else { continue }
            let chromePeak = image.brightestPixel(
                in: PlayoffCFPSheenContrastRects.chromeBand,
                maxLuminance: PlayoffCFPSheenContrastRects.chromeBandMaximumSampleLuminance
            )?.luminance ?? 0
            lines += "| \(slug) | chromeBand | mid | \(String(format: "%.4f", chromePeak)) | — | "
            lines += "\(String(format: "%.2f", PlayoffCFPSheenContrastRects.chromeBandMinimumPeak(hostScheme: scheme))) |\n"
        }

        try lines.data(using: .utf8)?.write(to: base.appendingPathComponent("metrics.md"), options: .atomic)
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
                guard let data = image.pngData() else {
                    XCTFail("Missing PNG data for \(export.slug) \(scheme)")
                    continue
                }
                let suffix = scheme == .dark ? "dark" : "light"
                try data.write(to: base.appendingPathComponent("\(export.slug)-\(suffix).png"), options: .atomic)
            }
        }

        if let live = cases.first(where: { $0.slug == "live-iowa-tenn" }) {
            for scheme in [ColorScheme.light, ColorScheme.dark] {
                let results = PlayoffCFPSheenContrastMeasurement.measureWorstCases(
                    hostScheme: scheme,
                    game: live.game,
                    liveCard: live.live,
                    selectedTeamId: nil,
                    samples: PlayoffCFPSheenContrastRects.liveIowaTennesseeContrastSamples
                )
                let worstPhase = PlayoffCFPSheenContrastMeasurement.worstPhaseAcrossSamples(results)
                let measurement = PlayoffCFPRenderMeasurementOptions(sheenPhase: worstPhase)
                guard let image = PlayoffFinalCardRenderer.renderComfortableCFP(
                    game: live.game,
                    liveCard: live.live,
                    selectedTeamId: live.selected,
                    isDisabled: live.disabled,
                    colorScheme: scheme,
                    measurement: measurement
                ), let data = image.pngData() else {
                    XCTFail("Failed worst-phase render \(scheme)")
                    continue
                }
                let suffix = scheme == .dark ? "dark" : "light"
                try data.write(
                    to: base.appendingPathComponent("\(live.slug)-\(suffix)-worst-phase-\(String(format: "%.2f", worstPhase)).png"),
                    options: Data.WritingOptions.atomic
                )

                let midMeasurement = PlayoffCFPRenderMeasurementOptions(
                    sheenPhase: PlayoffCardSheen.midSweepPhase
                )
                if let midImage = PlayoffFinalCardRenderer.renderComfortableCFP(
                    game: live.game,
                    liveCard: live.live,
                    selectedTeamId: live.selected,
                    isDisabled: live.disabled,
                    colorScheme: scheme,
                    measurement: midMeasurement
                ), let midData = midImage.pngData() {
                    try midData.write(
                        to: base.appendingPathComponent("\(live.slug)-\(suffix)-mid-phase-\(String(format: "%.2f", PlayoffCardSheen.midSweepPhase)).png"),
                        options: .atomic
                    )
                }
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
