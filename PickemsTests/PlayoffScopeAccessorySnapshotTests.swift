import SwiftUI
import UIKit
import XCTest
@testable import Pickems

/// Renders the All/Playoffs + density accessory row for PR screenshots and layout regression.
final class PlayoffScopeAccessorySnapshotTests: XCTestCase {
    @MainActor
    func testAccessoryRowSnapshotsAtDefaultWidth() throws {
        let base = try snapshotOutputDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try writeStandardSnapshots(to: base, width: 366, namePrefix: "pickems-accessory")
    }

    @MainActor
    func testAccessoryRowSnapshotsAtSectionHeaderWidth() throws {
        let base = try snapshotOutputDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let width = PickemsCardsAccessoryRowLayout.sectionHeaderContentWidth
        try writeStandardSnapshots(to: base, width: width, namePrefix: "pickems-accessory-narrow-343")
    }

    @MainActor
    private func writeStandardSnapshots(
        to base: URL,
        width: CGFloat,
        namePrefix: String
    ) throws {
        for colorScheme: ColorScheme in [.light, .dark] {
            for dynamicType: [DynamicTypeSize] in [[.medium], [.xLarge]] {
                for typeSize in dynamicType {
                    for playoffScope: PickemsPlayoffScope in [.all, .playoffs] {
                        for isDense in [false, true] {
                            guard let image = PickemsCardsAccessoryRowRenderer.render(
                                playoffScope: playoffScope,
                                isDense: isDense,
                                colorScheme: colorScheme,
                                width: width,
                                dynamicTypeSize: typeSize
                            ) else {
                                XCTFail("Failed to render accessory row")
                                continue
                            }
                            XCTAssertGreaterThan(image.size.width, 100)
                            guard let data = image.pngData() else {
                                XCTFail("Missing PNG data")
                                continue
                            }
                            let scheme = colorScheme == .light ? "light" : "dark"
                            let density = isDense ? "dense" : "comfortable"
                            let typeLabel = typeSize == .medium ? "default-type" : "xlarge-type"
                            let name = "\(namePrefix)-\(scheme)-\(typeLabel)-\(playoffScope.rawValue)-\(density).png"
                            try data.write(to: base.appendingPathComponent(name), options: .atomic)
                        }
                    }
                }
            }
        }
    }

    private func snapshotOutputDirectory() throws -> URL {
        if let custom = ProcessInfo.processInfo.environment["PICKEMS_ACCESSORY_SNAPSHOT_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return repoRoot.appendingPathComponent("build/pickems-accessory-row", isDirectory: true)
    }
}