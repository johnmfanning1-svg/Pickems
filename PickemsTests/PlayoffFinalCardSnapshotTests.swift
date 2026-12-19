import SwiftUI
import XCTest
@testable import Pickems

@MainActor
final class PlayoffFinalCardSnapshotTests: XCTestCase {
    func testRendersFinalComfortableCFPRow() {
        XCTAssertNotNil(PlayoffFinalCardRenderer.renderComfortable(colorScheme: .light))
        XCTAssertNotNil(PlayoffFinalCardRenderer.renderComfortable(colorScheme: .dark))
    }

    /// Regression guard for disabled plain-button fade washing out locked playoff team labels.
    func testLockedPlayoffTeamNameGlyphsUsePrimaryInk() {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            guard let image = PlayoffFinalCardRenderer.renderComfortable(colorScheme: scheme) else {
                XCTFail("Failed to render \(scheme)")
                continue
            }
            let awayTeamPeak = image.peakRelativeLuminance(in: CGRect(x: 0.06, y: 0.38, width: 0.28, height: 0.36))
            let scorePeak = image.peakRelativeLuminance(in: CGRect(x: 0.40, y: 0.34, width: 0.22, height: 0.30))
            XCTAssertGreaterThan(awayTeamPeak, 0.72, "Away team labels should not look disabled-gray (\(scheme))")
            XCTAssertGreaterThan(scorePeak, 0.72, "Score ink baseline (\(scheme))")
            XCTAssertLessThan(abs(awayTeamPeak - scorePeak), 0.18, "Team names should match score strength (\(scheme))")
        }
    }

    func testExportsRenderedSnapshotsWhenOnRunner() throws {
        let base = try snapshotOutputDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            guard let image = PlayoffFinalCardRenderer.renderComfortable(colorScheme: scheme) else {
                XCTFail("Failed to render \(scheme)")
                continue
            }
            XCTAssertGreaterThan(image.size.width, 100)
            XCTAssertGreaterThan(image.size.height, 80)
            guard let data = image.pngData() else {
                XCTFail("Missing PNG data for \(scheme)")
                continue
            }
            let name = scheme == .dark ? "after-dark.png" : "after-light.png"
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
    func peakRelativeLuminance(in normalizedRect: CGRect) -> CGFloat {
        guard let cgImage, let data = cgImage.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else {
            return 0
        }
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerPixel = cgImage.bitsPerPixel / 8
        guard bytesPerPixel >= 3 else { return 0 }

        let minX = max(0, Int((normalizedRect.minX * CGFloat(width)).rounded(.down)))
        let maxX = min(width - 1, Int((normalizedRect.maxX * CGFloat(width)).rounded(.up)))
        let minY = max(0, Int((normalizedRect.minY * CGFloat(height)).rounded(.down)))
        let maxY = min(height - 1, Int((normalizedRect.maxY * CGFloat(height)).rounded(.up)))
        guard minX <= maxX, minY <= maxY else { return 0 }

        var peak: CGFloat = 0
        for y in minY...maxY {
            for x in minX...maxX {
                let offset = y * cgImage.bytesPerRow + x * bytesPerPixel
                let r = CGFloat(bytes[offset]) / 255
                let g = CGFloat(bytes[offset + 1]) / 255
                let b = CGFloat(bytes[offset + 2]) / 255
                let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                peak = max(peak, luma)
            }
        }
        return peak
    }
}
