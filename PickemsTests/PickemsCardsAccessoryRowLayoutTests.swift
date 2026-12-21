import SwiftUI
import Testing
import UIKit
@testable import Pickems

@MainActor
struct PickemsCardsAccessoryRowLayoutTests {
    @Test func segmentedTitlesFitAtSectionHeaderWidth() async throws {
        try await assertSegmentedTitlesFit(width: PickemsCardsAccessoryRowLayout.sectionHeaderContentWidth, dynamicTypeSize: .medium)
        try await assertSegmentedTitlesFit(width: PickemsCardsAccessoryRowLayout.sectionHeaderContentWidth, dynamicTypeSize: .xLarge)
    }

    @Test func segmentedTitlesFitAtSectionHeaderWidthInDarkMode() async throws {
        try await assertSegmentedTitlesFit(
            width: PickemsCardsAccessoryRowLayout.sectionHeaderContentWidth,
            dynamicTypeSize: .medium,
            colorScheme: .dark
        )
    }

    @MainActor
    private func assertSegmentedTitlesFit(
        width: CGFloat,
        dynamicTypeSize: DynamicTypeSize,
        colorScheme: ColorScheme = .light
    ) async throws {
        let host = UIHostingController(
            rootView: AccessoryRowHarness()
                .environment(\.colorScheme, colorScheme)
                .environment(\.dynamicTypeSize, dynamicTypeSize)
                .padding(.horizontal, PickemsSpacing.md)
                .frame(width: width + (PickemsSpacing.md * 2), alignment: .leading)
        )
        let window = try accessoryRowKeyWindow(for: host, width: width + (PickemsSpacing.md * 2))

        try await waitForAccessoryRow(in: host.view)
        let row = try #require(
            accessoryRowSubviewIfPresent(in: host.view, id: PickemsCardsAccessoryRowLayout.accessibilityIdentifier)
        )

        for control in segmentedControls(in: row) {
            try #require(!pickemsAccessoryRowHasTruncatedSegmentTitle(control))
        }

        window.isHidden = true
        window.rootViewController = nil
    }
}

private struct AccessoryRowHarness: View {
    @State private var scope: PickemsPlayoffScope = .playoffs
    @State private var isDense = false

    var body: some View {
        PickemsCardsAccessoryRow(
            playoffScope: $scope,
            isDense: $isDense,
            densityAccessibilityLabel: "Pickems density",
            densityHint: "Dense shows more games on screen. Comfortable shows the larger cards."
        )
        .background(PickemsColors.background)
    }
}

@MainActor
private func accessoryRowKeyWindow(for host: UIHostingController<some View>, width: CGFloat) throws -> UIWindow {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
    window.frame = CGRect(x: 0, y: 0, width: width, height: 120)
    host.view.frame = window.bounds
    window.rootViewController = host
    window.makeKeyAndVisible()
    return window
}

@MainActor
private func waitForAccessoryRow(in root: UIView) async throws {
    for _ in 0..<24 {
        root.setNeedsLayout()
        root.layoutIfNeeded()
        if accessoryRowSubviewIfPresent(in: root, id: PickemsCardsAccessoryRowLayout.accessibilityIdentifier) != nil {
            return
        }
        try await Task.sleep(nanoseconds: 50_000_000)
    }
    try #require(accessoryRowSubviewIfPresent(in: root, id: PickemsCardsAccessoryRowLayout.accessibilityIdentifier) != nil)
}

@MainActor
private func accessoryRowSubviewIfPresent(in root: UIView, id: String) -> UIView? {
    accessoryRowAllSubviews(in: root).first { $0.accessibilityIdentifier == id }
}

@MainActor
private func accessoryRowAllSubviews(in view: UIView) -> [UIView] {
    view.subviews.reduce(into: [view]) { result, child in
        result.append(contentsOf: accessoryRowAllSubviews(in: child))
    }
}

@MainActor
private func segmentedControls(in view: UIView) -> [UISegmentedControl] {
    accessoryRowAllSubviews(in: view).compactMap { $0 as? UISegmentedControl }
}

@MainActor
private func pickemsAccessoryRowHasTruncatedSegmentTitle(_ control: UISegmentedControl) -> Bool {
    let targets = Set(["All", "Playoffs", "Comfortable", "Dense"])
    for label in accessoryRowAllSubviews(in: control).compactMap({ $0 as? UILabel }) {
        guard let text = label.text, targets.contains(text) else { continue }
        label.layoutIfNeeded()
        let natural = label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: label.bounds.height)).width
        if label.adjustsFontSizeToFitWidth, label.bounds.width > 0 {
            continue
        }
        if natural > label.bounds.width + 0.5 {
            return true
        }
    }
    return false
}