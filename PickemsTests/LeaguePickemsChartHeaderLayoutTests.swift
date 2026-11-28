import SwiftUI
import Testing
import UIKit
@testable import Pickems

struct LeaguePickemsChartHeaderLayoutTests {
    @Test func placementMirrorsBoardExpandAndShareFlags() {
        let full = LeaguePickemsChartHeaderLayout.placement(
            allowsExpand: true,
            hasExpandHandler: true,
            allowsShare: true
        )
        #expect(full.shows(.expand))
        #expect(full.shows(.share))
        #expect(full.row(for: .expand) == .densityPicker)
        #expect(full.row(for: .share) == .colorKeyChips)

        let expandedFullscreen = LeaguePickemsChartHeaderLayout.placement(
            allowsExpand: false,
            hasExpandHandler: false,
            allowsShare: true
        )
        #expect(!expandedFullscreen.shows(.expand))
        #expect(expandedFullscreen.shows(.share))

        let shareOnlyWhenEligible = LeaguePickemsChartHeaderLayout.placement(
            allowsExpand: true,
            hasExpandHandler: true,
            allowsShare: false
        )
        #expect(shareOnlyWhenEligible.shows(.expand))
        #expect(!shareOnlyWhenEligible.shows(.share))
    }

    @Test func accessoryHitTargetMatchesChartControls() {
        #expect(LeaguePickemsChartHeaderLayout.accessoryHitSizePoints == 44)
        #expect(LeaguePickemsChartHeaderLayout.accessoryHitSize == 44)
    }
}

@MainActor
struct LeaguePickemsChartHeaderLayoutUITests {
    @Test func expandAndShareSitOnLayoutRows() async throws {
        let host = UIHostingController(rootView: ChartHeaderHarness())
        let window = try chartHeaderKeyWindow(for: host)

        let densityRow = try await chartHeaderSubview(
            in: host.view,
            id: LeaguePickemsChartHeaderLayout.densityRowAccessibilityId
        )
        let colorKeyRow = try await chartHeaderSubview(
            in: host.view,
            id: LeaguePickemsChartHeaderLayout.colorKeyRowAccessibilityId
        )
        let expand = try await chartHeaderSubview(
            in: host.view,
            id: LeaguePickemsChartHeaderLayout.expandAccessibilityId
        )
        let share = try await chartHeaderSubview(
            in: host.view,
            id: LeaguePickemsChartHeaderLayout.shareAccessibilityId
        )

        #expect(chartHeaderIsVerticallyCentered(expand, in: densityRow))
        #expect(chartHeaderIsVerticallyCentered(share, in: colorKeyRow))
        #expect(expand.frame.height >= LeaguePickemsChartHeaderLayout.accessoryHitSize - 0.5)
        #expect(share.frame.height >= LeaguePickemsChartHeaderLayout.accessoryHitSize - 0.5)

        let expandY = expand.convert(expand.bounds, to: window).midY
        let shareY = share.convert(share.bounds, to: window).midY
        #expect(expandY < shareY)

        window.isHidden = true
        window.rootViewController = nil
    }

    @Test func fullscreenPlacementHidesExpandButKeepsShareOnChipRow() async throws {
        let host = UIHostingController(rootView: ChartHeaderHarness(allowsExpand: false, onExpand: nil))
        let window = try chartHeaderKeyWindow(for: host)

        let colorKeyRow = try await chartHeaderSubview(
            in: host.view,
            id: LeaguePickemsChartHeaderLayout.colorKeyRowAccessibilityId
        )
        let share = try await chartHeaderSubview(
            in: host.view,
            id: LeaguePickemsChartHeaderLayout.shareAccessibilityId
        )

        #expect(
            chartHeaderSubviewIfPresent(
                in: host.view,
                id: LeaguePickemsChartHeaderLayout.expandAccessibilityId
            ) == nil
        )
        #expect(chartHeaderIsVerticallyCentered(share, in: colorKeyRow))

        window.isHidden = true
        window.rootViewController = nil
    }
}

private struct ChartHeaderHarness: View {
    var allowsExpand = true
    var onExpand: (() -> Void)? = {}
    var allowsShare = true

    private let member = GroupMember(
        id: "me",
        displayName: "You",
        avatarColorHex: "#336699",
        role: .member,
        joinedAt: Date(),
        seasonWins: 3,
        seasonLosses: 1
    )

    private let game = SlateGame(
        id: "g1",
        espnEventId: "g1",
        homeTeamId: "home",
        homeTeamName: "Home",
        homeTeamAbbreviation: "HOM",
        homeTeamLogoURL: nil,
        awayTeamId: "away",
        awayTeamName: "Away",
        awayTeamAbbreviation: "AWY",
        awayTeamLogoURL: nil,
        spread: 3,
        spreadTeamId: "home",
        kickoff: Date(),
        status: .scheduled,
        homeScore: nil,
        awayScore: nil,
        winnerTeamId: nil
    )

    var body: some View {
        LeaguePickemsBoard(
            members: [member],
            games: [game],
            picksByUserId: [:],
            currentUserId: "me",
            onExpand: onExpand,
            shareGroupId: allowsShare ? "g1" : nil,
            shareLeagueName: allowsShare ? "Core 4" : nil,
            sharePeriodLabel: allowsShare ? "Week 7" : nil
        )
        .environment(\.themePalette, .pickemsDefault)
        .padding()
        .frame(width: 393, alignment: .leading)
    }
}

@MainActor
private func chartHeaderKeyWindow(for host: UIHostingController<some View>) throws -> UIWindow {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
    window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
    host.view.frame = window.bounds
    window.rootViewController = host
    window.makeKeyAndVisible()
    return window
}

@MainActor
private func chartHeaderSubview(in root: UIView, id: String) async throws -> UIView {
    for _ in 0..<20 {
        root.setNeedsLayout()
        root.layoutIfNeeded()
        if let match = chartHeaderSubviewIfPresent(in: root, id: id) {
            return match
        }
        try await Task.sleep(nanoseconds: 50_000_000)
    }
    try #require(chartHeaderSubviewIfPresent(in: root, id: id) != nil)
    return UIView()
}

@MainActor
private func chartHeaderSubviewIfPresent(in root: UIView, id: String) -> UIView? {
    chartHeaderAllSubviews(in: root).first { $0.accessibilityIdentifier == id }
}

@MainActor
private func chartHeaderAllSubviews(in view: UIView) -> [UIView] {
    view.subviews.reduce(into: [view]) { result, child in
        result.append(contentsOf: chartHeaderAllSubviews(in: child))
    }
}

@MainActor
private func chartHeaderIsVerticallyCentered(_ accessory: UIView, in row: UIView, tolerance: CGFloat = 6) -> Bool {
    let accessoryFrame = accessory.convert(accessory.bounds, to: row)
    let rowMidY = row.bounds.midY
    return abs(accessoryFrame.midY - rowMidY) <= tolerance
}