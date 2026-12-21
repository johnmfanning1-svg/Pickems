import SwiftUI
import Testing
@testable import Pickems

struct PlayoffTeamColorSplitDecoTests {
    @Test func missingTeamIdUsesNeutralTintFallback() {
        let rgb = PlayoffTeamColorSplitDeco.tintSourceRGB(forTeamId: "")
        #expect(abs(rgb.r - 0.5) < 0.01)
    }

    @Test func finalWinnerSideProducesBrighterWorstCaseDark() {
        let awayWinsPeak = PlayoffTeamColorSplitDeco.worstGlassPeakUnderTint(
            awayTeamId: "2390",
            homeTeamId: "254",
            winnerTeamId: "2390",
            isFinal: true,
            hostAppearance: .dark,
            glassCompleted: true
        )
        let awayLosesPeak = PlayoffTeamColorSplitDeco.worstGlassPeakUnderTint(
            awayTeamId: "2390",
            homeTeamId: "254",
            winnerTeamId: "254",
            isFinal: true,
            hostAppearance: .dark,
            glassCompleted: true
        )
        #expect(awayWinsPeak >= awayLosesPeak)
    }

    @Test func finalWinnerSideProducesDarkerWorstCaseLight() {
        let awayWinsPeak = PlayoffTeamColorSplitDeco.worstGlassPeakUnderTint(
            awayTeamId: "2390",
            homeTeamId: "254",
            winnerTeamId: "2390",
            isFinal: true,
            hostAppearance: .light,
            glassCompleted: true
        )
        let awayLosesPeak = PlayoffTeamColorSplitDeco.worstGlassPeakUnderTint(
            awayTeamId: "2390",
            homeTeamId: "254",
            winnerTeamId: "254",
            isFinal: true,
            hostAppearance: .light,
            glassCompleted: true
        )
        #expect(awayWinsPeak <= awayLosesPeak)
    }

    @Test func sameColorMatchupStillProducesTintRGB() {
        let left = PlayoffTeamColorSplitDeco.worstGlassRGBUnderTint(
            awayTeamId: "2390",
            homeTeamId: "2390",
            winnerTeamId: nil,
            isFinal: false,
            hostAppearance: .dark,
            glassCompleted: false
        )
        #expect(left.luminance > 0.05)
    }
}