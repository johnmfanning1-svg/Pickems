#if DEBUG
import Foundation

/// Representative CFP rows for contrast evidence exports (live / upcoming / final).
enum PlayoffCFPCardSamples {
    static let kickoff = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 17)) ?? Date()

    static let liveIowaTennessee = SlateGame(
        id: "cfp-live-iowa-tenn",
        espnEventId: "cfp-live-iowa-tenn",
        homeTeamId: "2633",
        homeTeamName: "Tennessee",
        homeTeamAbbreviation: "TENN",
        homeTeamLogoURL: nil,
        awayTeamId: "2294",
        awayTeamName: "Iowa",
        awayTeamAbbreviation: "IOWA",
        awayTeamLogoURL: nil,
        spread: 2.5,
        spreadTeamId: "2633",
        kickoff: kickoff,
        status: .inProgress,
        homeScore: 17,
        awayScore: 14,
        winnerTeamId: nil,
        isNeutralSite: true,
        isPlayoff: true,
        playoffRound: "firstRound",
        eventNote: "CFP First Round"
    )

    static let liveIowaTennesseeCard = ESPNLiveGameCard(
        id: liveIowaTennessee.id,
        espnEventId: liveIowaTennessee.espnEventId,
        awayTeamId: liveIowaTennessee.awayTeamId,
        awayTeamName: liveIowaTennessee.awayTeamName,
        awayTeamAbbreviation: liveIowaTennessee.awayTeamAbbreviation,
        awayTeamLogoURL: nil,
        homeTeamId: liveIowaTennessee.homeTeamId,
        homeTeamName: liveIowaTennessee.homeTeamName,
        homeTeamAbbreviation: liveIowaTennessee.homeTeamAbbreviation,
        homeTeamLogoURL: nil,
        awayScore: 14,
        homeScore: 17,
        spreadLabel: liveIowaTennessee.favoriteSpreadDisplay,
        status: .inProgress,
        statusDetail: "Q3 8:42",
        kickoff: kickoff,
        isSlateGame: true,
        homeCuratedRank: nil,
        awayCuratedRank: nil,
        homeConferenceId: nil,
        awayConferenceId: nil,
        userPickTeamAbbreviation: "IOWA",
        pickResult: .pending
    )

    static let voidedBoiseTexas = SlateGame(
        id: "cfp-voided-bois-tex",
        espnEventId: "cfp-voided-bois-tex",
        homeTeamId: "251",
        homeTeamName: "Texas",
        homeTeamAbbreviation: "TEX",
        homeTeamLogoURL: nil,
        awayTeamId: "68",
        awayTeamName: "Boise State",
        awayTeamAbbreviation: "BOIS",
        awayTeamLogoURL: nil,
        spread: 7.5,
        spreadTeamId: "251",
        kickoff: kickoff.addingTimeInterval(86_400),
        status: .voided,
        homeScore: nil,
        awayScore: nil,
        winnerTeamId: nil,
        isNeutralSite: true,
        isPlayoff: true,
        playoffRound: "quarterfinal",
        eventNote: "CFP Quarterfinal"
    )

    static let upcomingBoiseTexas = SlateGame(
        id: "cfp-upcoming-bois-tex",
        espnEventId: "cfp-upcoming-bois-tex",
        homeTeamId: "251",
        homeTeamName: "Texas",
        homeTeamAbbreviation: "TEX",
        homeTeamLogoURL: nil,
        awayTeamId: "68",
        awayTeamName: "Boise State",
        awayTeamAbbreviation: "BOIS",
        awayTeamLogoURL: nil,
        spread: 7.5,
        spreadTeamId: "251",
        kickoff: kickoff.addingTimeInterval(86_400),
        status: .scheduled,
        homeScore: nil,
        awayScore: nil,
        winnerTeamId: nil,
        isNeutralSite: true,
        isPlayoff: true,
        playoffRound: "quarterfinal",
        eventNote: "CFP Quarterfinal · Cotton Bowl"
    )

    static let finalIUByu = PlayoffFinalCardFixture.game
    static let finalIUByuCard = PlayoffFinalCardFixture.liveCard

    static let finalMiamiUtahKickoff = kickoff.addingTimeInterval(172_800)

    static let finalMiamiUtah = SlateGame(
        id: "cfp-final-mia-utah",
        espnEventId: "cfp-final-mia-utah",
        homeTeamId: "254",
        homeTeamName: "Utah",
        homeTeamAbbreviation: "UTAH",
        homeTeamLogoURL: nil,
        awayTeamId: "2390",
        awayTeamName: "Miami",
        awayTeamAbbreviation: "MIA",
        awayTeamLogoURL: nil,
        spread: 1.5,
        spreadTeamId: "2390",
        kickoff: finalMiamiUtahKickoff,
        status: .final,
        homeScore: 24,
        awayScore: 31,
        winnerTeamId: "2390",
        isNeutralSite: true,
        isPlayoff: true,
        playoffRound: "quarterfinal",
        eventNote: "College Football Playoff Quarterfinal at the Vrbo Fiesta Bowl"
    )

    static let finalMiamiUtahCard = ESPNLiveGameCard(
        id: finalMiamiUtah.id,
        espnEventId: finalMiamiUtah.espnEventId,
        awayTeamId: finalMiamiUtah.awayTeamId,
        awayTeamName: finalMiamiUtah.awayTeamName,
        awayTeamAbbreviation: finalMiamiUtah.awayTeamAbbreviation,
        awayTeamLogoURL: nil,
        homeTeamId: finalMiamiUtah.homeTeamId,
        homeTeamName: finalMiamiUtah.homeTeamName,
        homeTeamAbbreviation: finalMiamiUtah.homeTeamAbbreviation,
        homeTeamLogoURL: nil,
        awayScore: 31,
        homeScore: 24,
        spreadLabel: finalMiamiUtah.favoriteSpreadDisplay,
        status: .final,
        statusDetail: "Final",
        kickoff: finalMiamiUtahKickoff,
        isSlateGame: true,
        homeCuratedRank: 2,
        awayCuratedRank: 7,
        homeConferenceId: nil,
        awayConferenceId: nil,
        userPickTeamAbbreviation: "MIA",
        pickResult: .win
    )
}
#endif
