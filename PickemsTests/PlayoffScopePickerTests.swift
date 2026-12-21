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

    @Test func preferenceStoreUsesIndependentDefaultsSuite() {
        let suite = "pickems.playoffScope.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(
            PickemsPlayoffScopePreferenceStore.scope(
                forKey: PlayoffScopePicker.pickemsCardsStorageKey,
                default: PlayoffScopePicker.pickemsCardsDefaultScope,
                defaults: defaults
            ) == .all
        )
        #expect(defaults.object(forKey: PlayoffScopePicker.pickemsCardsStorageKey) == nil)

        PickemsPlayoffScopePreferenceStore.setScope(.playoffs, forKey: PlayoffScopePicker.pickemsCardsStorageKey, defaults: defaults)
        #expect(
            PickemsPlayoffScopePreferenceStore.scope(
                forKey: PlayoffScopePicker.pickemsCardsStorageKey,
                default: PlayoffScopePicker.pickemsCardsDefaultScope,
                defaults: defaults
            ) == .playoffs
        )

        PickemsPlayoffScopePreferenceStore.setScope(.all, forKey: PlayoffScopePicker.pickemsCardsStorageKey, defaults: defaults)
        #expect(
            PickemsPlayoffScopePreferenceStore.scope(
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