import Foundation
import Testing
@testable import Pickems

struct PlayoffPickAccentTests {
    private let glassInk = PlayoffPickAccent.glassInk
    private let oregonYellow = ColorContrast.RGB.from(hex: "#FEE123")

    private func hexClose(_ actual: String, _ expected: String, tolerance: Int = 1) -> Bool {
        let a = ColorContrast.RGB.from(hex: actual)
        let e = ColorContrast.RGB.from(hex: expected)
        let channels = [
            (Int(a.r * 255), Int(e.r * 255)),
            (Int(a.g * 255), Int(e.g * 255)),
            (Int(a.b * 255), Int(e.b * 255))
        ]
        return channels.allSatisfy { abs($0.0 - $0.1) <= tolerance }
    }

    @Test func oregonResolvesLightenedGreenNotYellow() {
        let resolved = PlayoffPickAccent.resolvedRGB(forTeamId: "2483")
        #expect(hexClose(resolved.hex, "#66877A"))
        #expect(resolved != oregonYellow)
        #expect(ColorContrast.contrastRatio(resolved, glassInk) >= ColorContrast.minimumAccentContrast)
    }

    @Test func alabamaResolvesLightenedCrimsonNotWhite() {
        let resolved = PlayoffPickAccent.resolvedRGB(forTeamId: "333")
        #expect(hexClose(resolved.hex, "#BE6575"))
        #expect(resolved.hex.uppercased() != "#FFFFFF")
    }

    @Test func pennStateResolvesLightenedNavy() {
        let resolved = PlayoffPickAccent.resolvedRGB(forTeamId: "213")
        #expect(hexClose(resolved.hex, "#738195"))
        #expect(resolved.hex.uppercased() != "#FFFFFF")
        #expect(resolved.hex.uppercased() != "#041E42")
    }

    @Test func auburnUsesChromaticOrangeSecondary() {
        let resolved = PlayoffPickAccent.resolvedRGB(forTeamId: "2")
        #expect(hexClose(resolved.hex, "#E87722"))
    }

    @Test func unknownTeamFallsBackToDefaultAccent() {
        let resolved = PlayoffPickAccent.resolvedRGB(forTeamId: "not-a-real-team")
        #expect(resolved == PickemsSurfaces.dark.accent)
    }

    @Test func emptyTeamIdFallsBackToDefaultAccent() {
        let resolved = PlayoffPickAccent.resolvedRGB(forTeamId: "")
        #expect(resolved == PickemsSurfaces.dark.accent)
    }

    @Test func missingBothColorsFallsBackToDefault() {
        let resolved = PlayoffPickAccent.resolvedRGB(primary: nil, secondary: nil)
        #expect(resolved == PickemsSurfaces.dark.accent)
    }

    @Test func primaryOnlyUnreadableLightensPrimary() {
        let crimson = ColorContrast.RGB.from(hex: "#9E1B32")
        #expect(ColorContrast.contrastRatio(crimson, glassInk) < ColorContrast.minimumAccentContrast)
        let lightened = PlayoffPickAccent.resolvedRGB(primary: crimson, secondary: nil)
        #expect(lightened != crimson)
        #expect(ColorContrast.contrastRatio(lightened, glassInk) >= ColorContrast.minimumAccentContrast)
    }

    @Test func nearBlackBoundaryUsesSecondaryWhenReadable() {
        let navy = ColorContrast.RGB.from(hex: "#0C2340")
        let orange = ColorContrast.RGB.from(hex: "#E87722")
        #expect(navy.luminance < PlayoffPickAccent.nearBlackLuminance)
        let resolved = PlayoffPickAccent.resolvedRGB(primary: navy, secondary: orange)
        #expect(hexClose(resolved.hex, "#E87722"))
    }

    @Test func missingPrimaryUsesReadableChromaticSecondary() {
        let orange = ColorContrast.RGB.from(hex: "#E87722")
        let resolved = PlayoffPickAccent.resolvedRGB(primary: nil, secondary: orange)
        #expect(ColorContrast.contrastRatio(resolved, glassInk) >= ColorContrast.minimumAccentContrast)
    }

    @Test func catalogTeamsMeetMinimumContrastOnGlass() {
        for team in TeamThemeCatalog.teams {
            let resolved = PlayoffPickAccent.resolvedRGB(forTeamId: team.id)
            let ratio = ColorContrast.contrastRatio(resolved, glassInk)
            #expect(ratio >= ColorContrast.minimumAccentContrast, "Team \(team.abbreviation) contrast \(ratio)")
        }
    }
}
