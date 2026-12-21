import SwiftUI
import UIKit
import XCTest
@testable import Pickems

/// Renders the All/Playoffs + density accessory row for PR screenshots and layout regression.
final class PlayoffScopeAccessorySnapshotTests: XCTestCase {
    @MainActor
    func testAccessoryRowRendersForPRScreenshots() throws {
        let exportDir = ProcessInfo.processInfo.environment["PICKEMS_SNAPSHOT_EXPORT_DIR"]
        for colorScheme: ColorScheme in [.light, .dark] {
            for playoffScope: PickemsPlayoffScope in [.all, .playoffs] {
                for isDense in [false, true] {
                    guard let image = PickemsCardsAccessoryRowRenderer.render(
                        playoffScope: playoffScope,
                        isDense: isDense,
                        colorScheme: colorScheme
                    ) else {
                        XCTFail("Failed to render accessory row")
                        continue
                    }
                    XCTAssertGreaterThan(image.size.width, 100)

                    if let exportDir {
                        let folder = URL(fileURLWithPath: exportDir, isDirectory: true)
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        let name =
                            "pickems-accessory-\(colorScheme == .light ? "light" : "dark")-\(playoffScope.rawValue)-\(isDense ? "dense" : "comfortable").png"
                        let url = folder.appendingPathComponent(name)
                        guard let data = image.pngData() else {
                            XCTFail("PNG encoding failed for \(name)")
                            continue
                        }
                        try data.write(to: url)
                    }
                }
            }
        }
    }
}