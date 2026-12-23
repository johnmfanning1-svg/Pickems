import SwiftUI
import XCTest
@testable import Pickems

/// Playoff vs regular Home scoreboard rows (`LiveGameRow`) for layout regression.
final class HomeScoreboardSnapshotTests: XCTestCase {
    private func outputDirectory() throws -> URL {
        if let custom = ProcessInfo.processInfo.environment["HOME_SCOREBOARD_SNAPSHOT_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("build/home-scoreboard-cfp", isDirectory: true)
    }

    @MainActor
    func testExportsLivePlayoffAndRegularScoreboardSnapshots() throws {
        try exportPair(
            namePrefix: "home-scoreboard-live",
            playoff: HomeScoreboardSnapshotFixtures.livePlayoffCard,
            regular: HomeScoreboardSnapshotFixtures.liveRegularCard
        )
    }

    @MainActor
    func testExportsFinalPlayoffAndRegularScoreboardSnapshots() throws {
        try exportPair(
            namePrefix: "home-scoreboard-final",
            playoff: HomeScoreboardSnapshotFixtures.finalPlayoffCard,
            regular: HomeScoreboardSnapshotFixtures.finalRegularCard
        )
    }

    @MainActor
    func testExportsRegularSlateLockedSpreadScoreboardSnapshots() throws {
        let base = try outputDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let card = HomeScoreboardSnapshotFixtures.regularSlateLockedSpreadCard
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let suffix = scheme == .dark ? "dark" : "light"
            guard let image = LiveGameRowSnapshotRenderer.renderRow(card: card, colorScheme: scheme) else {
                XCTFail("Failed to render home-scoreboard-slate-regular-\(suffix)")
                continue
            }
            guard let data = image.pngData() else {
                XCTFail("Missing PNG for home-scoreboard-slate-regular-\(suffix)")
                continue
            }
            try data.write(
                to: base.appendingPathComponent("home-scoreboard-slate-regular-\(suffix).png"),
                options: .atomic
            )
        }
    }

    @MainActor
    private func exportPair(
        namePrefix: String,
        playoff: ESPNLiveGameCard,
        regular: ESPNLiveGameCard
    ) throws {
        let base = try outputDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let suffix = scheme == .dark ? "dark" : "light"
            guard let image = LiveGameRowSnapshotRenderer.renderPlayoffAndRegularPair(
                playoffCard: playoff,
                regularCard: regular,
                colorScheme: scheme
            ) else {
                XCTFail("Failed to render \(namePrefix)-\(suffix)")
                continue
            }
            guard let data = image.pngData() else {
                XCTFail("Missing PNG data for \(namePrefix)-\(suffix)")
                continue
            }
            try data.write(
                to: base.appendingPathComponent("\(namePrefix)-\(suffix).png"),
                options: .atomic
            )
        }
    }
}

private enum HomeScoreboardSnapshotFixtures {
    static let kickoff = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 19, minute: 30))!

    static var livePlayoffCard: ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: PlayoffCFPCardSamples.liveIowaTennessee.id,
            espnEventId: PlayoffCFPCardSamples.liveIowaTennessee.espnEventId,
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
            spreadLabel: PlayoffCFPCardSamples.liveIowaTennessee.favoriteSpreadDisplay,
            status: .inProgress,
            statusDetail: "Q3 8:42",
            kickoff: PlayoffCFPCardSamples.kickoff,
            isSlateGame: true,
            homeCuratedRank: nil,
            awayCuratedRank: nil,
            homeConferenceId: nil,
            awayConferenceId: nil,
            broadcastLabel: "ESPN",
            userPickTeamAbbreviation: "IOWA",
            pickResult: .loss,
            competitionEventNote: "College Football Playoff First Round"
        )
    }

    static var finalPlayoffCard: ESPNLiveGameCard {
        var card = PlayoffCFPCardSamples.finalMiamiUtahCard
        card.competitionEventNote = "College Football Playoff Quarterfinal"
        return card
    }

    static var liveRegularCard: ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: "regular-live",
            espnEventId: "regular-live",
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
            broadcastLabel: "FOX",
            competitionEventNote: "ReliaQuest Bowl"
        )
    }

    static var regularSlateLockedSpreadCard: ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: "regular-slate-live",
            espnEventId: "regular-slate-live",
            awayTeamId: "201",
            awayTeamName: "Harbor Hawks",
            awayTeamAbbreviation: "HRBR",
            awayTeamLogoURL: nil,
            homeTeamId: "202",
            homeTeamName: "Ridge Rams",
            homeTeamAbbreviation: "RIDGE",
            homeTeamLogoURL: nil,
            awayScore: 10,
            homeScore: 14,
            spreadLabel: "RIDGE -3.5",
            status: .inProgress,
            statusDetail: "Q2 5:12 · 10-14",
            kickoff: kickoff,
            isSlateGame: true,
            homeCuratedRank: nil,
            awayCuratedRank: nil,
            homeConferenceId: "8",
            awayConferenceId: "5",
            broadcastLabel: "FOX",
            userPickTeamAbbreviation: "HRBR",
            pickResult: .pending,
            liveSpreadLabel: "RIDGE -2.5",
            competitionEventNote: "ReliaQuest Bowl"
        )
    }

    static var finalRegularCard: ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: "regular-final",
            espnEventId: "regular-final",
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
            broadcastLabel: "ABC",
            competitionEventNote: "Pop-Tarts Bowl"
        )
    }
}