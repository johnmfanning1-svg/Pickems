import Foundation
import Testing
@testable import Pickems

struct PlayoffScopePickerTests {
    @Test func pickemsCardsStorageKeyIsDistinct() {
        #expect(PlayoffScopePicker.pickemsCardsStorageKey == "pickems.cardsPlayoffScope")
        #expect(PlayoffScopePicker.pickemsCardsStorageKey != DensityPicker.pickemsCardsStorageKey)
    }

    @Test func pickemsCardsDefaultToAll() {
        #expect(PlayoffScopePicker.pickemsCardsDefaultScope == .all)
    }

    @Test func storedScopeUsesIndependentDefaultsSuite() {
        let suite = "pickems.playoffScope.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(
            PickemsPlayoffScope.storedScope(
                forKey: PlayoffScopePicker.pickemsCardsStorageKey,
                default: PlayoffScopePicker.pickemsCardsDefaultScope,
                defaults: defaults
            ) == .all
        )
        #expect(defaults.object(forKey: PlayoffScopePicker.pickemsCardsStorageKey) == nil)

        PickemsPlayoffScope.storeScope(.playoffs, forKey: PlayoffScopePicker.pickemsCardsStorageKey, defaults: defaults)
        #expect(
            PickemsPlayoffScope.storedScope(
                forKey: PlayoffScopePicker.pickemsCardsStorageKey,
                default: PlayoffScopePicker.pickemsCardsDefaultScope,
                defaults: defaults
            ) == .playoffs
        )

        PickemsPlayoffScope.storeScope(.all, forKey: PlayoffScopePicker.pickemsCardsStorageKey, defaults: defaults)
        #expect(
            PickemsPlayoffScope.storedScope(
                forKey: PlayoffScopePicker.pickemsCardsStorageKey,
                default: PlayoffScopePicker.pickemsCardsDefaultScope,
                defaults: defaults
            ) == .all
        )
    }

    @Test func allScopeLeavesGamesUnchanged() {
        let games = PlayoffScopeFilterSamples.mixedSlate
        let filtered = PickemsPlayoffScopeFiltering.filteredGames(games, scope: .all)
        #expect(filtered.map(\.id) == games.map(\.id))
    }

    @Test func playoffsScopeKeepsOnlyPlayoffGames() {
        let games = PlayoffScopeFilterSamples.mixedSlate
        let filtered = PickemsPlayoffScopeFiltering.filteredGames(games, scope: .playoffs)
        #expect(filtered.map(\.id) == ["cfp-1"])
        #expect(filtered.allSatisfy { $0.isPlayoff == true })
    }

    @Test func playoffsScopeDropsEmptyKickoffDaySections() {
        let eastern = BowlPickListChrome.easternCalendar()
        let dec28 = easternKickoff(year: 2026, month: 12, day: 28, hour: 12, calendar: eastern)
        let dec29 = easternKickoff(year: 2026, month: 12, day: 29, hour: 15, calendar: eastern)
        let games = [
            PlayoffScopeFilterSamples.game(id: "bowl", kickoff: dec28, isPlayoff: false),
            PlayoffScopeFilterSamples.game(id: "cfp", kickoff: dec29, isPlayoff: true),
        ]
        let allSections = BowlPickListChrome.kickoffDaySections(games: games, calendar: eastern)
        #expect(allSections.count == 2)

        let filtered = PickemsPlayoffScopeFiltering.filteredGames(games, scope: .playoffs)
        let playoffSections = BowlPickListChrome.kickoffDaySections(games: filtered, calendar: eastern)
        #expect(playoffSections.count == 1)
        #expect(playoffSections[0].games.map(\.id) == ["cfp"])
    }

    @Test func kickoffDaySectionsUseFullSlateWhilePlayoffsFiltersDisplay() {
        let eastern = BowlPickListChrome.easternCalendar()
        let dec28 = easternKickoff(year: 2026, month: 12, day: 28, hour: 12, calendar: eastern)
        let dec29 = easternKickoff(year: 2026, month: 12, day: 29, hour: 15, calendar: eastern)
        let dec29Late = easternKickoff(year: 2026, month: 12, day: 29, hour: 18, calendar: eastern)
        let slate = [
            PlayoffScopeFilterSamples.game(id: "bowl", kickoff: dec28, isPlayoff: false),
            PlayoffScopeFilterSamples.game(id: "cfp-a", kickoff: dec29, isPlayoff: true),
            PlayoffScopeFilterSamples.game(id: "cfp-b", kickoff: dec29Late, isPlayoff: true),
        ]
        let display = PickemsPlayoffScopeFiltering.filteredGames(slate, scope: .playoffs)
        #expect(BowlPickListChrome.kickoffDaySections(games: display, calendar: eastern).count == 1)
        #expect(BowlPickListChrome.kickoffDaySections(games: slate, calendar: eastern).count > 1)
        #expect(BowlPickListChrome.kickoffDaySections(games: display, calendar: eastern).count <= 1)
    }

    @Test func submitAndIncompleteCountsUseFullSlateWhilePlayoffsIsSelected() {
        let slate = PlayoffScopeFilterSamples.mixedSlate
        let display = PickemsPlayoffScopeFiltering.filteredGames(slate, scope: .playoffs)
        #expect(display.count == 1)
        #expect(slate.count == 3)

        let openGames = PickemsPlayoffScopeSubmitPolicy.openGamesForSubmit(
            slateGames: slate,
            isGameLocked: { _ in false },
            allowsPicks: { _ in true }
        )
        #expect(openGames.count == slate.count)

        let progress = PickemsPlayoffScopeSubmitPolicy.openPickProgress(
            draftPicks: ["bowl-1": "a"],
            openGames: openGames,
            slateGames: slate
        )
        #expect(progress.openTotal == 3)
        #expect(progress.slateTotal == 3)
        #expect(progress.openPicked == 1)
        #expect(
            PickemsPlayoffScopeSubmitPolicy.hasIncompletePickems(
                draftPicks: ["bowl-1": "a"],
                openGames: openGames
            )
        )
    }

    private func easternKickoff(year: Int, month: Int, day: Int, hour: Int, calendar: Calendar) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.timeZone = BowlPickListChrome.easternTimeZone
        return calendar.date(from: parts)!
    }
}

private enum PlayoffScopeFilterSamples {
    static func game(id: String, kickoff: Date, isPlayoff: Bool? = nil) -> SlateGame {
        SlateGame(
            id: id,
            espnEventId: id,
            homeTeamId: "h",
            homeTeamName: "Home",
            homeTeamAbbreviation: "H",
            homeTeamLogoURL: nil,
            awayTeamId: "a",
            awayTeamName: "Away",
            awayTeamAbbreviation: "A",
            awayTeamLogoURL: nil,
            spread: 3,
            spreadTeamId: "h",
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil,
            isPlayoff: isPlayoff
        )
    }

    static var mixedSlate: [SlateGame] {
        let kickoff = Date(timeIntervalSince1970: 1_735_372_800)
        return [
            game(id: "bowl-1", kickoff: kickoff, isPlayoff: false),
            game(id: "cfp-1", kickoff: kickoff.addingTimeInterval(3600), isPlayoff: true),
            game(id: "bowl-2", kickoff: kickoff.addingTimeInterval(7200), isPlayoff: nil),
        ]
    }
}