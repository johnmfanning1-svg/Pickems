import Foundation
import SwiftUI
import Testing
@testable import Pickems

struct HomeLiveGameRowPlayoffContrastTests {
    private let minimumText = ColorContrast.minimumAccentContrast
    private let minimumBorder = 3.0

    @Test func livePlayoffScoreInkOnLightGlass() {
        let ink = PlayoffChrome.glassLightestInk(completed: false, hostAppearance: .light)
        let tokens = PlayoffChrome.ink(hostAppearance: .light)
        #expect(ColorContrast.contrastRatio(tokens.textPrimary, ink) >= minimumText)
    }

    @Test func livePlayoffScoreInkOnDarkGlass() {
        let ink = PlayoffChrome.glassLightestInk(completed: false, hostAppearance: .dark)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textPrimary, ink) >= minimumText)
    }

    @Test func livePlayoffQuarterCaptionMeetsContrastOnTeamSplit() {
        let caption = PlayoffChrome.liveQuarterCaptionRGB(
            awayTeamId: "2294",
            homeTeamId: "2633",
            winnerTeamId: nil,
            isFinal: false,
            hostAppearance: .light,
            glassCompleted: false
        )
        let background = PlayoffTeamColorSplitDeco.worstGlassRGBUnderTint(
            awayTeamId: "2294",
            homeTeamId: "2633",
            winnerTeamId: nil,
            isFinal: false,
            hostAppearance: .light,
            glassCompleted: false
        )
        #expect(ColorContrast.contrastRatio(caption, background) >= minimumText)
    }

    @Test func finalPlayoffSpreadPillStrokeMeetsBorderContrast() {
        let ink = PlayoffChrome.glassLightestInk(completed: true, hostAppearance: .light)
        let tokens = PlayoffChrome.ink(hostAppearance: .light)
        let stroke = PlayoffChrome.lockedSpreadPillStrokeRGB(
            background: ink,
            strokeColor: tokens.pillText,
            strokeOpacity: tokens.pillStrokeOpacity
        )
        #expect(ColorContrast.contrastRatio(stroke, ink) >= minimumBorder)
    }

    @Test func playoffInfoFromCompetitionHeadlineOnLiveCard() {
        let card = HomeScoreboardSnapshotContrastFixtures.livePlayoffCard
        let info = card.playoffInfo()
        #expect(info.isPlayoff)
        #expect(info.playoffRound == .firstRound)
    }

    @Test func regularBowlHeadlineIsNotPlayoffOnLiveCard() {
        let card = HomeScoreboardSnapshotContrastFixtures.liveRegularCard
        #expect(!card.playoffInfo().isPlayoff)
    }

    @Test func playoffPickLossMeetsContrastOnWorstGlass() {
        let background = PlayoffTeamColorSplitDeco.worstGlassRGBUnderTint(
            awayTeamId: "2294",
            homeTeamId: "2633",
            winnerTeamId: nil,
            isFinal: false,
            hostAppearance: .dark,
            glassCompleted: false
        )
        let ink = PlayoffChrome.pickLossRGB(
            awayTeamId: "2294",
            homeTeamId: "2633",
            winnerTeamId: nil,
            isFinal: false,
            hostAppearance: .dark,
            glassCompleted: false
        )
        #expect(ColorContrast.contrastRatio(ink, background) >= minimumText)
    }

    @Test func playoffPickWinMeetsContrastOnWorstGlass() {
        let background = PlayoffTeamColorSplitDeco.worstGlassRGBUnderTint(
            awayTeamId: "2294",
            homeTeamId: "2633",
            winnerTeamId: nil,
            isFinal: false,
            hostAppearance: .light,
            glassCompleted: false
        )
        let ink = PlayoffChrome.pickWinRGB(
            awayTeamId: "2294",
            homeTeamId: "2633",
            winnerTeamId: nil,
            isFinal: false,
            hostAppearance: .light,
            glassCompleted: false
        )
        #expect(ColorContrast.contrastRatio(ink, background) >= minimumText)
    }

    @Test func playoffSideCaptionMeetsContrastOverTeamTint() {
        let ink = PlayoffChrome.sideColumnCaptionRGB(
            teamId: "2294",
            awayTeamId: "2294",
            homeTeamId: "2633",
            winnerTeamId: nil,
            isFinal: false,
            hostAppearance: .dark,
            glassCompleted: false
        )
        let glass = PlayoffChrome.glassLightestInk(completed: false, hostAppearance: .dark)
        let tint = PlayoffTeamColorSplitDeco.tintSourceRGB(forTeamId: "2294")
        let alphas = PlayoffTeamColorSplitDeco.radialAlphas(
            hostAppearance: .dark,
            isWinner: false,
            isFinal: false
        )
        let background = glass.mixed(toward: tint, amount: Double(alphas.peak))
        #expect(ColorContrast.contrastRatio(ink, background) >= minimumText)
    }
}

private enum HomeScoreboardSnapshotContrastFixtures {
    static var livePlayoffCard: ESPNLiveGameCard {
        var card = PlayoffCFPCardSamples.liveIowaTennesseeCard
        card.competitionEventNote = "College Football Playoff First Round"
        return card
    }

    static var liveRegularCard: ESPNLiveGameCard {
        ESPNLiveGameCard(
            id: "regular-live",
            espnEventId: "regular-live",
            awayTeamId: "99",
            awayTeamName: "Away",
            awayTeamAbbreviation: "AWY",
            awayTeamLogoURL: nil,
            homeTeamId: "100",
            homeTeamName: "Home",
            homeTeamAbbreviation: "HOM",
            homeTeamLogoURL: nil,
            awayScore: 10,
            homeScore: 14,
            spreadLabel: nil,
            status: .inProgress,
            statusDetail: "Q2",
            kickoff: Date(),
            isSlateGame: false,
            homeCuratedRank: nil,
            awayCuratedRank: nil,
            homeConferenceId: nil,
            awayConferenceId: nil,
            competitionEventNote: "ReliaQuest Bowl"
        )
    }
}