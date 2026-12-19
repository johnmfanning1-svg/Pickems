import Foundation
import Testing
@testable import Pickems

struct PlayoffCardChromeTests {
    private let minimum = ColorContrast.minimumAccentContrast

    @Test func activeGlassLightestStopMeetsForegroundContrast() {
        let ink = PlayoffChrome.glassLightestInk(completed: false)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textPrimary, ink) >= minimum)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textSecondary, ink) >= minimum)
        let gold = ColorContrast.RGB(r: 0.91, g: 0.82, b: 0.48)
        #expect(ColorContrast.contrastRatio(gold, ink) >= minimum)
    }

    @Test func completedGlassLightestStopMeetsForegroundContrast() {
        let ink = PlayoffChrome.glassLightestInk(completed: true)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textPrimary, ink) >= minimum)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textSecondary, ink) >= minimum)
        let gold = ColorContrast.RGB(r: 0.82, g: 0.73, b: 0.42)
        #expect(ColorContrast.contrastRatio(gold, ink) >= minimum)
    }

    @Test func byuPickAccentOnLightestGlassStops() {
        let accentActive = PlayoffPickAccent.resolvedRGB(forTeamId: "252", glassCompleted: false)
        let accentDone = PlayoffPickAccent.resolvedRGB(forTeamId: "252", glassCompleted: true)
        #expect(
            ColorContrast.contrastRatio(accentActive, PlayoffChrome.glassLightestInk(completed: false)) >= minimum
        )
        #expect(
            ColorContrast.contrastRatio(accentDone, PlayoffChrome.glassLightestInk(completed: true)) >= minimum
        )
    }

    @Test func successBadgeContrastOnCompletedLightestGlass() {
        let ink = PlayoffChrome.glassLightestInk(completed: true)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.success, ink) >= minimum)
    }

    @Test func glassLightestInkTracksCompletionState() {
        #expect(PlayoffChrome.glassLightestInk(completed: false).hex == "#1C1710")
        #expect(PlayoffChrome.glassLightestInk(completed: true).hex == "#16120D")
    }
}