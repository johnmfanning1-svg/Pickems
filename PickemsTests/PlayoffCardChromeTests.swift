import Foundation
import SwiftUI
import Testing
@testable import Pickems

struct PlayoffCardChromeTests {
    private let minimum = ColorContrast.minimumAccentContrast

    @Test func activeGlassLightestStopMeetsForegroundContrastDark() {
        let ink = PlayoffChrome.glassLightestInk(completed: false, hostAppearance: .dark)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textPrimary, ink) >= minimum)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textSecondary, ink) >= minimum)
        let gold = PlayoffChrome.goldHighlightRGB(completed: false, hostAppearance: .dark)
        #expect(ColorContrast.contrastRatio(gold, ink) >= minimum)
    }

    @Test func activeGlassLightestStopMeetsForegroundContrastLight() {
        let ink = PlayoffChrome.glassLightestInk(completed: false, hostAppearance: .light)
        let tokens = PlayoffChrome.ink(hostAppearance: .light)
        #expect(ColorContrast.contrastRatio(tokens.textPrimary, ink) >= minimum)
        #expect(ColorContrast.contrastRatio(tokens.headerNote, ink) >= minimum)
    }

    @Test func completedGlassLightestStopMeetsForegroundContrast() {
        let ink = PlayoffChrome.glassLightestInk(completed: true, hostAppearance: .dark)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textPrimary, ink) >= minimum)
        let gold = PlayoffChrome.goldHighlightRGB(completed: true, hostAppearance: .dark)
        #expect(ColorContrast.contrastRatio(gold, ink) >= minimum)
    }

    @Test func byuPickAccentOnLightestGlassStops() {
        let accentActive = PlayoffPickAccent.resolvedRGB(
            forTeamId: "252",
            glassCompleted: false,
            hostAppearance: .dark
        )
        let accentDone = PlayoffPickAccent.resolvedRGB(
            forTeamId: "252",
            glassCompleted: true,
            hostAppearance: .dark
        )
        #expect(
            ColorContrast.contrastRatio(
                accentActive,
                PlayoffChrome.glassLightestInk(completed: false, hostAppearance: .dark)
            ) >= minimum
        )
        #expect(
            ColorContrast.contrastRatio(
                accentDone,
                PlayoffChrome.glassLightestInk(completed: true, hostAppearance: .dark)
            ) >= minimum
        )
    }

    @Test func successBadgeContrastOnCompletedLightestGlass() {
        let ink = PlayoffChrome.glassLightestInk(completed: true, hostAppearance: .dark)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.success, ink) >= minimum)
    }

    @Test func glassLightestInkTracksCompletionState() {
        #expect(PlayoffChrome.glassLightestInk(completed: false, hostAppearance: .dark).hex == "#1C1710")
        #expect(PlayoffChrome.glassLightestInk(completed: true, hostAppearance: .dark).hex == "#16120D")
    }
}