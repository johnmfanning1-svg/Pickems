import Foundation
import Testing
@testable import Pickems

struct BowlPickListChromeTests {
    private var eastern: Calendar { BowlPickListChrome.easternCalendar() }

    private func bowlWeek(status: WeekStatus = .picking) -> WeekSummary {
        WeekSummary(
            id: "2026-BOWL",
            seasonYear: 2026,
            weekNumber: 1,
            status: status,
            slateSize: 20,
            selectionMode: .commissioner,
            selectionsPerMember: 1,
            pickLockMode: .rolling,
            nominationCount: 0,
            seasonType: CFBBowlSeason.postseasonSeasonType,
            bowlSlot: CFBBowlSeason.Slot.bowlAll.rawValue
        )
    }

    private func game(
        id: String,
        kickoff: Date,
        away: String = "A",
        home: String = "H",
        awayId: String = "a",
        homeId: String = "h"
    ) -> SlateGame {
        SlateGame(
            id: id,
            espnEventId: id,
            homeTeamId: homeId,
            homeTeamName: "Home",
            homeTeamAbbreviation: home,
            homeTeamLogoURL: nil,
            awayTeamId: awayId,
            awayTeamName: "Away",
            awayTeamAbbreviation: away,
            awayTeamLogoURL: nil,
            spread: 3,
            spreadTeamId: homeId,
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil
        )
    }

    private func easternKickoff(year: Int, month: Int, day: Int, hour: Int) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.timeZone = BowlPickListChrome.easternTimeZone
        return eastern.date(from: parts)!
    }

    @Test func showsChromeForConfiguredBowlWeek() {
        let rules = GroupRules.bowlSeasonOnly()
        #expect(BowlPickListChrome.showsPickListChrome(week: bowlWeek(), rules: rules))
    }

    @Test func hidesChromeForRegularSeasonWeek() {
        let week = WeekSummary(
            id: "2026-W7",
            seasonYear: 2026,
            weekNumber: 7,
            status: .picking,
            slateSize: 8,
            selectionMode: .member,
            selectionsPerMember: 1,
            nominationCount: 0
        )
        #expect(!BowlPickListChrome.showsPickListChrome(week: week, rules: .default))
    }

    @Test func kickoffDaySectionsSplitOnEasternMidnight() {
        let dec28Morning = easternKickoff(year: 2026, month: 12, day: 28, hour: 12)
        let dec28Night = easternKickoff(year: 2026, month: 12, day: 28, hour: 20)
        let dec29 = easternKickoff(year: 2026, month: 12, day: 29, hour: 15)
        let games = [
            game(id: "2", kickoff: dec29),
            game(id: "1", kickoff: dec28Morning),
            game(id: "3", kickoff: dec28Night),
        ]
        let sections = BowlPickListChrome.kickoffDaySections(games: games, calendar: eastern)
        #expect(sections.count == 2)
        #expect(sections[0].games.map(\.id) == ["1", "3"])
        #expect(sections[1].games.map(\.id) == ["2"])
        #expect(sections[0].dayKey == "2026-12-28")
    }

    @Test func dayHeaderTitleIncludesWeekdayAndDate() {
        let kickoff = easternKickoff(year: 2026, month: 12, day: 28, hour: 15)
        let title = BowlPickListChrome.dayHeaderTitle(for: kickoff, calendar: eastern)
        #expect(title.contains("December"))
        #expect(title.contains("28"))
    }

    @Test func liveTallyCountsFromRevealedPicks() {
        let week = bowlWeek()
        let kickoff = Date().addingTimeInterval(-60)
        let g = game(id: "g1", kickoff: kickoff)
        let revealed = RevealedGamePicks(
            id: "g1",
            picks: ["u1": "a", "u2": "a", "u3": "h"],
            confidenceUserIds: []
        )
        let tally = BowlPickListChrome.liveSideTally(
            game: g,
            revealed: revealed,
            allPicks: [],
            week: week,
            now: Date()
        )
        #expect(tally?.awayCount == 2)
        #expect(tally?.homeCount == 1)
        #expect(tally?.line == "A 2 · H 1")
    }

    @Test func liveTallyHidesBeforeKickoffWithoutRevealedDoc() {
        let week = bowlWeek()
        let future = Date().addingTimeInterval(86_400)
        let g = game(id: "g1", kickoff: future)
        #expect(
            BowlPickListChrome.liveSideTally(
                game: g,
                revealed: nil,
                allPicks: [],
                week: week,
                now: Date()
            ) == nil
        )
    }

    @Test func liveTallyUsesAllPicksWhenWeekIsFullyPublic() {
        var week = bowlWeek(status: .locked)
        let g = game(id: "g1", kickoff: Date().addingTimeInterval(-3_600))
        let picks = [
            UserPick(id: "u1", userId: "u1", displayName: "A", picks: ["g1": "a"], submittedAt: nil, isLocked: true),
            UserPick(id: "u2", userId: "u2", displayName: "B", picks: ["g1": "h"], submittedAt: nil, isLocked: true),
        ]
        let tally = BowlPickListChrome.liveSideTally(
            game: g,
            revealed: nil,
            allPicks: picks,
            week: week,
            now: Date()
        )
        #expect(tally?.awayCount == 1)
        #expect(tally?.homeCount == 1)
    }

    @Test func accessibilityLabelDescribesLeagueSplits() {
        let tally = BowlPickListChrome.LiveSideTally(
            awayAbbreviation: "UGA",
            homeAbbreviation: "BAMA",
            awayCount: 4,
            homeCount: 7
        )
        #expect(BowlPickListChrome.accessibilityLabel(for: tally).contains("UGA 4"))
        #expect(BowlPickListChrome.accessibilityLabel(for: tally).contains("BAMA 7"))
    }
}