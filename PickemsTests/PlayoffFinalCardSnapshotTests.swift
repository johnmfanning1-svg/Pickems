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
            assertLockedPlayoffInkBrightness(image: image, scheme: scheme)
        }
    }

    func testLockedPlayoffDenseTeamNameGlyphsUsePrimaryInk() {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            guard let image = PlayoffFinalCardRenderer.renderDense(colorScheme: scheme) else {
                XCTFail("Failed to render dense \(scheme)")
                continue
            }
            assertLockedPlayoffInkBrightness(image: image, scheme: scheme, layout: "dense")
        }
    }

    func testExportsRenderedSnapshotsWhenOnRunner() throws {
        let base = try snapshotOutputDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        try exportSnapshots(base: base, prefix: "after") { PlayoffFinalCardRenderer.renderComfortable(colorScheme: $0) }
        try exportSnapshots(base: base, prefix: "after-dense") { PlayoffFinalCardRenderer.renderDense(colorScheme: $0) }
    }

    private func assertLockedPlayoffInkBrightness(
        image: UIImage,
        scheme: ColorScheme,
        layout: String = "comfortable",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let awayTeamPeak = image.peakLuminance(in: CGRect(x: 0.06, y: 0.38, width: 0.28, height: 0.36))
        let scorePeak = image.peakLuminance(in: CGRect(x: 0.40, y: 0.34, width: 0.22, height: 0.30))
        let homePickPeak = image.peakLuminance(in: CGRect(x: 0.66, y: 0.38, width: 0.24, height: 0.36))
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
        XCTAssertLessThan(
            abs(awayTeamPeak - scorePeak),
            0.18,
            "Team names should match score strength (\(layout) \(scheme))",
            file: file,
            line: line
        )
    }

    private func exportSnapshots(
        base: URL,
        prefix: String,
        render: (ColorScheme) -> UIImage?
    ) throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            guard let image = render(scheme) else {
                XCTFail("Failed to render \(prefix) \(scheme)")
                continue
            }
            XCTAssertGreaterThan(image.size.width, 100)
            XCTAssertGreaterThan(image.size.height, 80)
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