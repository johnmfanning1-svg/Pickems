import Foundation
import Testing
@testable import Pickems

struct PlayoffCardChromeTests {
    private let minimum = ColorContrast.minimumAccentContrast

    @Test func activeGlassUsesOpaqueStops() {
        let ink = PlayoffChrome.activeGlassInk
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textPrimary, ink) >= minimum)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textSecondary, ink) >= minimum)
    }

    @Test func completedGlassMeetsForegroundContrast() {
        let ink = PlayoffChrome.completedGlassInk
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textPrimary, ink) >= minimum)
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.textSecondary, ink) >= minimum)
        let gold = ColorContrast.RGB(r: 0.82, g: 0.73, b: 0.42)
        #expect(ColorContrast.contrastRatio(gold, ink) >= minimum)
    }

    @Test func completedGoldHighlightContrast() {
        let ink = PlayoffChrome.completedGlassInk
        let gold = ColorContrast.RGB(r: 0.82, g: 0.73, b: 0.42)
        #expect(ColorContrast.contrastRatio(gold, ink) >= minimum)
    }

    @Test func activeGoldHighlightContrast() {
        let ink = PlayoffChrome.activeGlassInk
        let gold = ColorContrast.RGB(r: 0.91, g: 0.82, b: 0.48)
        #expect(ColorContrast.contrastRatio(gold, ink) >= minimum)
    }

    @Test func byuPickAccentOnActiveAndCompletedGlass() {
        let accent = PlayoffPickAccent.resolvedRGB(forTeamId: "252")
        #expect(ColorContrast.contrastRatio(accent, PlayoffChrome.activeGlassInk) >= minimum)
        #expect(ColorContrast.contrastRatio(accent, PlayoffChrome.completedGlassInk) >= minimum)
    }

    @Test func successBadgeContrastOnPlayoffGlass() {
        let ink = PlayoffChrome.completedGlassInk
        #expect(ColorContrast.contrastRatio(PickemsSurfaces.dark.success, ink) >= minimum)
    }

    @Test func glassBackgroundInkMatchesCompletionState() {
        #expect(PlayoffChrome.glassBackgroundInk(completed: false) == PlayoffChrome.activeGlassInk)
        #expect(PlayoffChrome.glassBackgroundInk(completed: true) == PlayoffChrome.completedGlassInk)
    }
}