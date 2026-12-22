import SwiftUI
import XCTest
@testable import Pickems

/// Exports fixture Pickems screens for the public marketing site (`web/`).
/// Writes PNGs under `build/marketing-web/` on the macOS CI runner (see ios-tests.yml).
@MainActor
final class MarketingWebSnapshotTests: XCTestCase {
    private let phoneWidth: CGFloat = 393

    func testExportsMarketingWebSnapshotsWhenOnRunner() throws {
        let base = try marketingOutputDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let suffix = scheme == .dark ? "dark" : "light"

            try writePNG(
                MarketingWebSnapshotFixtures.bowlBonanzaPickList(colorScheme: scheme),
                width: phoneWidth,
                scheme: scheme,
                to: base.appendingPathComponent("bowl-bonanza-pick-list-\(suffix).png")
            )

            try writePNG(
                MarketingWebSnapshotFixtures.pickemsChrome(
                    colorScheme: scheme,
                    isDense: false,
                    playoffScope: .all,
                    games: MarketingWebSnapshotFixtures.mixedBowlAndPlayoffSlate
                ),
                width: phoneWidth,
                scheme: scheme,
                to: base.appendingPathComponent("pickems-comfortable-\(suffix).png")
            )

            try writePNG(
                MarketingWebSnapshotFixtures.pickemsChrome(
                    colorScheme: scheme,
                    isDense: true,
                    playoffScope: .playoffs,
                    games: MarketingWebSnapshotFixtures.playoffOnlySlate
                ),
                width: phoneWidth,
                scheme: scheme,
                to: base.appendingPathComponent("pickems-dense-playoffs-\(suffix).png")
            )

            try writePNG(
                MarketingWebSnapshotFixtures.pickRemindersPromo(colorScheme: scheme),
                width: phoneWidth,
                scheme: scheme,
                to: base.appendingPathComponent("pick-reminders-promo-\(suffix).png")
            )
        }
    }

    private func writePNG(
        _ content: some View,
        width: CGFloat,
        scheme: ColorScheme,
        to url: URL
    ) throws {
        guard let image = ShareCardRenderer.render(
            content.frame(width: width),
            proposedSize: ProposedViewSize(width: width, height: nil),
            scale: 3,
            colorScheme: scheme
        ) else {
            XCTFail("Failed to render \(url.lastPathComponent)")
            return
        }
        guard let data = image.pngData() else {
            XCTFail("Missing PNG data for \(url.lastPathComponent)")
            return
        }
        try data.write(to: url, options: .atomic)
    }

    private func marketingOutputDirectory() throws -> URL {
        if let custom = ProcessInfo.processInfo.environment["MARKETING_WEB_SNAPSHOT_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return repoRoot.appendingPathComponent("build/marketing-web", isDirectory: true)
    }
}

@MainActor
private enum MarketingWebSnapshotFixtures {
    static let kickoff: Date = {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 12
        parts.day = 28
        parts.hour = 19
        parts.timeZone = BowlPickListChrome.easternTimeZone
        return Calendar.current.date(from: parts)!
    }()

    static func bowlGame(
        id: String,
        awayName: String,
        awayAbbr: String,
        awayId: String,
        homeName: String,
        homeAbbr: String,
        homeId: String,
        spread: Double,
        favoriteId: String,
        kickoffOffset: TimeInterval = 0,
        isPlayoff: Bool = false
    ) -> SlateGame {
        SlateGame(
            id: id,
            espnEventId: id,
            homeTeamId: homeId,
            homeTeamName: homeName,
            homeTeamAbbreviation: homeAbbr,
            homeTeamLogoURL: nil,
            awayTeamId: awayId,
            awayTeamName: awayName,
            awayTeamAbbreviation: awayAbbr,
            awayTeamLogoURL: nil,
            spread: spread,
            spreadTeamId: favoriteId,
            kickoff: kickoff.addingTimeInterval(kickoffOffset),
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil,
            isNeutralSite: true,
            isPlayoff: isPlayoff,
            playoffRound: isPlayoff ? "quarterfinal" : nil,
            eventNote: isPlayoff ? "Postseason quarterfinal" : "College bowl game"
        )
    }

    static var bowlBonanzaSlate: [SlateGame] {
        [
            bowlGame(
                id: "demo-bowl-1",
                awayName: "Harbor Hawks",
                awayAbbr: "HRBR",
                awayId: "9001",
                homeName: "Ridge Rams",
                homeAbbr: "RIDGE",
                homeId: "9002",
                spread: 2.5,
                favoriteId: "9002"
            ),
            bowlGame(
                id: "demo-bowl-2",
                awayName: "Valley Vipers",
                awayAbbr: "VLY",
                awayId: "9003",
                homeName: "Coast Cougars",
                homeAbbr: "CST",
                homeId: "9004",
                spread: 6.5,
                favoriteId: "9004",
                kickoffOffset: 3600
            ),
            bowlGame(
                id: "demo-bowl-3",
                awayName: "Summit Storm",
                awayAbbr: "SUM",
                awayId: "9005",
                homeName: "Prairie Panthers",
                homeAbbr: "PRR",
                homeId: "9006",
                spread: 3,
                favoriteId: "9005",
                kickoffOffset: 7200
            ),
        ]
    }

    static var mixedBowlAndPlayoffSlate: [SlateGame] {
        bowlBonanzaSlate + [
            bowlGame(
                id: "demo-po-1",
                awayName: "Coral Knights",
                awayAbbr: "CRL",
                awayId: "9010",
                homeName: "Summit Utes",
                homeAbbr: "SUMU",
                homeId: "9011",
                spread: 1.5,
                favoriteId: "9010",
                kickoffOffset: 10_800,
                isPlayoff: true
            ),
        ]
    }

    static var playoffOnlySlate: [SlateGame] {
        [
            bowlGame(
                id: "demo-po-a",
                awayName: "Coral Knights",
                awayAbbr: "CRL",
                awayId: "9010",
                homeName: "Summit Utes",
                homeAbbr: "SUMU",
                homeId: "9011",
                spread: 1.5,
                favoriteId: "9010",
                isPlayoff: true
            ),
            bowlGame(
                id: "demo-po-b",
                awayName: "Lakeside Lions",
                awayAbbr: "LKSD",
                awayId: "9012",
                homeName: "Metro Mustangs",
                homeAbbr: "MTR",
                homeId: "9013",
                spread: 4,
                favoriteId: "9013",
                kickoffOffset: 5400,
                isPlayoff: true
            ),
        ]
    }

    static func bowlBonanzaPickList(colorScheme: ColorScheme) -> some View {
        pickemsChrome(
            colorScheme: colorScheme,
            isDense: false,
            playoffScope: .all,
            games: bowlBonanzaSlate,
            weekTitle: CFBBowlSeason.userFacingBowlWeekName
        )
    }

    static func pickemsChrome(
        colorScheme: ColorScheme,
        isDense: Bool,
        playoffScope: PickemsPlayoffScope,
        games: [SlateGame],
        weekTitle: String = "Week 15"
    ) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PickemsSectionHeader(
                        title: weekTitle,
                        subtitle: "Demo league · ATS"
                    )
                    PickemsCardsAccessoryRow(
                        playoffScope: .constant(playoffScope),
                        isDense: .constant(isDense),
                        densityAccessibilityLabel: "Pickems density",
                        densityHint: "Dense shows more games on screen."
                    )
                    BowlKickoffDayHeader(
                        title: "Saturday, Dec 28",
                        gameCount: games.count,
                        pickedCount: 1,
                        isExpanded: true,
                        onToggle: {}
                    )
                    pickRows(games: games, isDense: isDense)
                }
                .padding(.horizontal, PickemsSpacing.md)
                .padding(.bottom, 24)
            }
            .pickemsScreenBackground()
            .navigationTitle("Pickems")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                AlertCenterToolbarItem(unreadCount: 2, present: {})
            }
        }
        .environment(\.colorScheme, colorScheme)
        .environment(\.themePalette, .pickemsDefault)
        .preferredColorScheme(colorScheme)
    }

    @ViewBuilder
    private static func pickRows(games: [SlateGame], isDense: Bool) -> some View {
        VStack(spacing: isDense ? 8 : 12) {
            ForEach(Array(games.enumerated()), id: \.element.id) { index, game in
                if isDense {
                    GamePickRowDense(
                        game: game,
                        selectedTeamId: index == 0 ? game.awayTeamId : nil,
                        isDisabled: false,
                        liveCard: nil,
                        lockedCaption: nil,
                        showsSpread: true,
                        onSelect: { _ in }
                    )
                } else {
                    GamePickRow(
                        game: game,
                        selectedTeamId: index == 0 ? game.awayTeamId : nil,
                        isDisabled: false,
                        liveCard: nil,
                        lockedCaption: nil,
                        showsSpread: true,
                        onSelect: { _ in }
                    )
                }
            }
        }
    }

    static func pickRemindersPromo(colorScheme: ColorScheme) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Alerts")
                    .font(.headline)
                    .foregroundStyle(PickemsColors.textPrimary)
                VStack(spacing: 0) {
                    notificationRow(
                        title: "New matchup ready",
                        body: "Coral at Summit is open for picks in Demo Bowl league.",
                        time: "2m ago"
                    )
                    Divider().overlay(PickemsColors.hairlineSubtle)
                    notificationRow(
                        title: "Picks due tomorrow",
                        body: "You have 3 games Saturday you have not picked yet.",
                        time: "1h ago"
                    )
                }
                .background(PickemsColors.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(PickemsColors.hairlineSubtle, lineWidth: 1)
                )
                Spacer(minLength: 0)
            }
            .padding(PickemsSpacing.md)
            .pickemsScreenBackground()
            .navigationTitle("Alert Center")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                AlertCenterToolbarItem(unreadCount: 2, present: {})
            }
        }
        .environment(\.colorScheme, colorScheme)
        .environment(\.themePalette, .pickemsDefault)
        .preferredColorScheme(colorScheme)
    }

    private static func notificationRow(title: String, body: String, time: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(Color.red.opacity(0.9))
                .frame(width: 8, height: 8)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PickemsColors.textPrimary)
                Text(body)
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(time)
                .font(.caption)
                .foregroundStyle(PickemsColors.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}