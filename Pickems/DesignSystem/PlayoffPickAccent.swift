import SwiftUI

enum PlayoffPickAccent {
    /// Darkest playoff glass tone — kept for legacy call sites.
    static let glassInk = PlayoffChrome.glassInk
    /// Primaries darker than this are "near-black navies": try a chromatic secondary first.
    static let nearBlackLuminance = 0.04

    private static let defaultAccent = PickemsSurfaces.dark.accent

    static func resolvedRGB(
        forTeamId teamId: String,
        glassCompleted: Bool = false,
        hostAppearance: ColorScheme = .dark
    ) -> ColorContrast.RGB {
        guard !teamId.isEmpty, let team = TeamThemeCatalog.team(id: teamId) else {
            return defaultAccent
        }
        let primary = ColorContrast.RGB.from(hex: team.primaryHex)
        let secondary = ColorContrast.RGB.from(hex: team.secondaryHex)
        let background = PlayoffChrome.glassLightestInk(completed: glassCompleted, hostAppearance: hostAppearance)
        return resolvedRGB(primary: primary, secondary: secondary, onGlass: background)
    }

    static func resolved(forTeamId teamId: String, glassCompleted: Bool = false, hostAppearance: ColorScheme = .dark) -> Color {
        resolvedRGB(forTeamId: teamId, glassCompleted: glassCompleted, hostAppearance: hostAppearance).color
    }

    static func resolvedRGB(primary: ColorContrast.RGB?, secondary: ColorContrast.RGB?) -> ColorContrast.RGB {
        resolvedRGB(
            primary: primary,
            secondary: secondary,
            onGlass: PlayoffChrome.glassLightestInk(completed: false)
        )
    }

    static func resolvedRGB(
        primary: ColorContrast.RGB?,
        secondary: ColorContrast.RGB?,
        onGlass background: ColorContrast.RGB
    ) -> ColorContrast.RGB {
        guard primary != nil || secondary != nil else {
            return defaultAccent
        }

        if let primary {
            if ColorContrast.contrastRatio(primary, background) >= ColorContrast.minimumAccentContrast {
                return primary
            }
            if primary.luminance < nearBlackLuminance,
               let secondary,
               ColorContrast.isChromaticAccent(secondary) {
                if ColorContrast.contrastRatio(secondary, background) >= ColorContrast.minimumAccentContrast {
                    return secondary
                }
                return lightenedUntilReadable(secondary, against: background)
            }
            return lightenedUntilReadable(primary, against: background)
        }

        if let secondary, ColorContrast.isChromaticAccent(secondary) {
            return lightenedUntilReadable(secondary, against: background)
        }
        return defaultAccent
    }

    /// Mirrors `ColorContrast` lightening without modifying that module.
    private static func lightenedUntilReadable(
        _ color: ColorContrast.RGB,
        against background: ColorContrast.RGB
    ) -> ColorContrast.RGB {
        let minimumRatio = ColorContrast.minimumAccentContrast
        if ColorContrast.contrastRatio(color, background) >= minimumRatio {
            return color
        }
        var best = color
        var low = 0.0
        var high = 1.0
        let white = ColorContrast.RGB(r: 1, g: 1, b: 1)
        for _ in 0..<12 {
            let mid = (low + high) / 2
            let candidate = color.mixed(toward: white, amount: mid)
            if ColorContrast.contrastRatio(candidate, background) >= minimumRatio {
                high = mid
                best = candidate
            } else {
                low = mid
            }
        }
        return best
    }
}
