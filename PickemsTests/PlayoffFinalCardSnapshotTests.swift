import SwiftUI
import XCTest
@testable import Pickems

@MainActor
final class PlayoffFinalCardSnapshotTests: XCTestCase {
    func testRendersFinalComfortableCFPRow() {
        XCTAssertNotNil(PlayoffFinalCardRenderer.renderComfortable(colorScheme: .light))
        XCTAssertNotNil(PlayoffFinalCardRenderer.renderComfortable(colorScheme: .dark))
    }

    func testExportsRenderedSnapshotsWhenOnRunner() throws {
        guard let base = snapshotOutputDirectory() else { return }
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

    private func snapshotOutputDirectory() -> URL? {
        if let custom = ProcessInfo.processInfo.environment["PLAYOFF_FINAL_CARD_SNAPSHOT_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true",
           let temp = ProcessInfo.processInfo.environment["RUNNER_TEMP"], !temp.isEmpty {
            return URL(fileURLWithPath: temp, isDirectory: true).appendingPathComponent("playoff-final-card")
        }
        return nil
    }
}