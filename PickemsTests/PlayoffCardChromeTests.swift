import Foundation
import Testing
@testable import Pickems

struct PlayoffCardChromeTests {
    private let minimum = ColorContrast.minimumAccentContrast

    @Test func activeGlassLightestStopMeetsForegroundContrast() {
        let ink = PlayoffChrome.glassLightestInk(completed: false)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textPrimary, ink) >= minimum)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textSecondary, ink) >= minimum)
        let gold = PlayoffChrome.goldHighlightRGB(completed: false)
        #expect(ColorContrast.contrastRatio(gold, ink) >= minimum)
    }

    @Test func completedGlassLightestStopMeetsForegroundContrast() {
        let ink = PlayoffChrome.glassLightestInk(completed: true)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textPrimary, ink) >= minimum)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textSecondary, ink) >= minimum)
        let gold = PlayoffChrome.goldHighlightRGB(completed: true)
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
