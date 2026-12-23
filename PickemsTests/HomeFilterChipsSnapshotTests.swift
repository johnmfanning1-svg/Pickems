import SwiftUI
import XCTest
@testable import Pickems

/// Home scoreboard filter chip row at 390pt with Playoff / Bowls selected.
final class HomeFilterChipsSnapshotTests: XCTestCase {
    private func outputDirectory() throws -> URL {
        if let custom = ProcessInfo.processInfo.environment["HOME_FILTER_CHIPS_SNAPSHOT_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("build/home-filter-chips", isDirectory: true)
    }

    @MainActor
    func testExportsPlayoffFilterChipSnapshots() throws {
        try exportFilterSnapshots(filter: .playoff, namePrefix: "home-filter-playoff")
    }

    @MainActor
    func testExportsBowlsFilterChipSnapshots() throws {
        try exportFilterSnapshots(filter: .bowls, namePrefix: "home-filter-bowls")
    }

    @MainActor
    private func exportFilterSnapshots(filter: HomeScoreboardFilter, namePrefix: String) throws {
        let base = try outputDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let games = HomeFilterChipsSnapshotFixtures.postseasonScoreboard
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let suffix = scheme == .dark ? "dark" : "light"
            guard let image = LiveScoreboardSectionSnapshotRenderer.render(
                games: games,
                filter: filter,
                colorScheme: scheme
            ) else {
                XCTFail("Failed to render \(namePrefix)-\(suffix)")
                continue
            }
            guard let data = image.pngData() else {
                XCTFail("Missing PNG for \(namePrefix)-\(suffix)")
                continue
            }
            try data.write(
                to: base.appendingPathComponent("\(namePrefix)-\(suffix).png"),
                options: .atomic
            )
        }
    }
}

private enum HomeFilterChipsSnapshotFixtures {
    private static let kickoff = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 19, minute: 30))!

    static var postseasonScoreboard: [ESPNLiveGameCard] {
        [
            livePlayoffFirstRound,
            livePlayoffQuarterfinal,
            liveBowlGame,
            finalBowlGame
        ]
    }

    private static var livePlayoffFirstRound: ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: "cfp-fr",
            espnEventId: "cfp-fr",
            awayTeamId: "2294",
            awayTeamName: "Iowa",
            awayTeamAbbreviation: "IOWA",
            awayTeamLogoURL: nil,
            homeTeamId: "2633",
            homeTeamName: "Tennessee",
            homeTeamAbbreviation: "TENN",
            homeTeamLogoURL: nil,
            awayScore: 14,
            homeScore: 17,
            spreadLabel: "TENN -3.5",
            status: .inProgress,
            statusDetail: "Q3 8:42",
            kickoff: kickoff,
            isSlateGame: true,
            homeCuratedRank: nil,
            awayCuratedRank: nil,
            homeConferenceId: nil,
            awayConferenceId: nil,
            userPickTeamAbbreviation: "IOWA",
            pickResult: .loss,
            competitionEventNote: "College Football Playoff First Round"
        )
    }

    private static var livePlayoffQuarterfinal: ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: "cfp-qf",
            espnEventId: "cfp-qf",
            awayTeamId: "a1",
            awayTeamName: "Away A",
            awayTeamAbbreviation: "AWA",
            awayTeamLogoURL: nil,
            homeTeamId: "h1",
            homeTeamName: "Home A",
            homeTeamAbbreviation: "HOM",
            homeTeamLogoURL: nil,
            awayScore: 7,
            homeScore: 14,
            spreadLabel: nil,
            status: .inProgress,
            statusDetail: "Q2 4:20",
            kickoff: kickoff,
            isSlateGame: false,
            homeCuratedRank: nil,
            awayCuratedRank: nil,
            homeConferenceId: nil,
            awayConferenceId: nil,
            competitionEventNote: "College Football Playoff Quarterfinal"
        )
    }

    private static var liveBowlGame: ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: "bowl-live",
            espnEventId: "bowl-live",
            awayTeamId: "99",
            awayTeamName: "Harbor Hawks",
            awayTeamAbbreviation: "HRBR",
            awayTeamLogoURL: nil,
            homeTeamId: "100",
            homeTeamName: "Ridge Rams",
            homeTeamAbbreviation: "RIDGE",
            homeTeamLogoURL: nil,
            awayScore: 10,
            homeScore: 14,
            spreadLabel: "RIDGE -3.5",
            status: .inProgress,
            statusDetail: "Q2 5:12 · 10-14",
            kickoff: kickoff,
            isSlateGame: false,
            homeCuratedRank: nil,
            awayCuratedRank: nil,
            homeConferenceId: "8",
            awayConferenceId: "5",
            competitionEventNote: "ReliaQuest Bowl"
        )
    }

    private static var finalBowlGame: ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: "bowl-final",
            espnEventId: "bowl-final",
            awayTeamId: "101",
            awayTeamName: "Valley Vipers",
            awayTeamAbbreviation: "VLY",
            awayTeamLogoURL: nil,
            homeTeamId: "102",
            homeTeamName: "Coast Cougars",
            homeTeamAbbreviation: "CST",
            homeTeamLogoURL: nil,
            awayScore: 21,
            homeScore: 27,
            spreadLabel: "CST -6.5",
            status: .final,
            statusDetail: "Final · 21-27",
            kickoff: kickoff.addingTimeInterval(3600),
            isSlateGame: false,
            homeCuratedRank: 12,
            awayCuratedRank: nil,
            homeConferenceId: "4",
            awayConferenceId: "9",
            competitionEventNote: "Pop-Tarts Bowl"
        )
    }
}