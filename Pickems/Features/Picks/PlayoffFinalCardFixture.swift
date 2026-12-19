#if DEBUG
import Foundation

/// Shared fixture for final CFP comfortable-row previews, renders, and snapshot tests.
enum PlayoffFinalCardFixture {
    static let kickoff = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 20))
        ?? Date()

    static let game = SlateGame(
        id: "cfp-final-iu-byu",
        espnEventId: "cfp-final-iu-byu",
        homeTeamId: "252",
        homeTeamName: "BYU",
        homeTeamAbbreviation: "BYU",
        homeTeamLogoURL: nil,
        awayTeamId: "84",
        awayTeamName: "Indiana",
        awayTeamAbbreviation: "IU",
        awayTeamLogoURL: nil,
        spread: 3.5,
        spreadTeamId: "252",
        kickoff: kickoff,
        status: .final,
        homeScore: 31,
        awayScore: 21,
        winnerTeamId: "252",
        isNeutralSite: true,
        isPlayoff: true,
        playoffRound: "quarterfinal",
        eventNote: "College Football Playoff Quarterfinal"
    )

    static let liveCard = ESPNLiveGameCard(
        id: game.id,
        espnEventId: game.espnEventId,
        awayTeamId: game.awayTeamId,
        awayTeamName: game.awayTeamName,
        awayTeamAbbreviation: game.awayTeamAbbreviation,
        awayTeamLogoURL: nil,
        homeTeamId: game.homeTeamId,
        homeTeamName: game.homeTeamName,
        homeTeamAbbreviation: game.homeTeamAbbreviation,
        homeTeamLogoURL: nil,
        awayScore: 21,
        homeScore: 31,
        spreadLabel: game.favoriteSpreadDisplay,
        status: .final,
        statusDetail: "Final",
        kickoff: kickoff,
        isSlateGame: true,
        homeCuratedRank: nil,
        awayCuratedRank: nil,
        homeConferenceId: nil,
        awayConferenceId: nil,
        userPickTeamAbbreviation: "BYU",
        pickResult: .win
    )
}
#endif
