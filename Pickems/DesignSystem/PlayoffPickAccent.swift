import SwiftUI

/// Shared playoff card color tokens (glass ink, gold stops).
enum PlayoffChrome {
    static let glassInk = ColorContrast.RGB.from(hex: "#0B0B0D")
    static let goldHighlight = Color(red: 0.91, green: 0.82, blue: 0.48) // #E8D07A
    static let goldMuted = Color(red: 0.65, green: 0.65, blue: 0.65) // #A6A6A6
    static let pickFillOpacity = 0.25
}

enum PlayoffPickAccent {
    /// Glass card ink — contrast target for playoff pick strokes and checks.
    static let glassInk = PlayoffChrome.glassInk
    /// Primaries darker than this are "near-black navies": try a chromatic secondary first.
    static let nearBlackLuminance = 0.04

    private static let defaultAccent = PickemsSurfaces.dark.accent

    static func resolved(forTeamId teamId: String) -> Color {
        resolvedRGB(forTeamId: teamId).color
    }

    static func resolvedRGB(forTeamId teamId: String) -> ColorContrast.RGB {
        guard !teamId.isEmpty, let team = TeamThemeCatalog.team(id: teamId) else {
            return defaultAccent
        }
        let primary = ColorContrast.RGB.from(hex: team.primaryHex)
        let secondary = ColorContrast.RGB.from(hex: team.secondaryHex)
        return resolvedRGB(primary: primary, secondary: secondary)
    }

    static func resolvedRGB(primary: ColorContrast.RGB?, secondary: ColorContrast.RGB?) -> ColorContrast.RGB {
        guard primary != nil || secondary != nil else {
            return defaultAccent
        }

        if let primary {
            if ColorContrast.contrastRatio(primary, glassInk) >= ColorContrast.minimumAccentContrast {
                return primary
            }
            if primary.luminance < nearBlackLuminance,
               let secondary,
               isChromatic(secondary),
               ColorContrast.contrastRatio(secondary, glassInk) >= ColorContrast.minimumAccentContrast {
                return secondary
            }
            return lightenedUntilReadable(primary, against: glassInk)
        }

        if let secondary, isChromatic(secondary) {
            return lightenedUntilReadable(secondary, against: glassInk)
        }
        return defaultAccent
    }

    private static func isChromatic(_ color: ColorContrast.RGB) -> Bool {
        let luminance = color.luminance
        return luminance > 0.08 && luminance < 0.85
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