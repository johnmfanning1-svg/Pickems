import SwiftUI

/// Concept 1: diagonal team-primary tints under card content (z below labels).
struct PlayoffTeamColorSplitDeco: View {
    let awayTeamId: String
    let homeTeamId: String
    let winnerTeamId: String?
    let isFinal: Bool
    @Environment(\.colorScheme) private var hostAppearance

    var body: some View {
        GeometryReader { geo in
            let leftRGB = Self.tintSourceRGB(forTeamId: awayTeamId)
            let rightRGB = Self.tintSourceRGB(forTeamId: homeTeamId)
            let leftWinner = isFinal && winnerTeamId == awayTeamId
            let rightWinner = isFinal && winnerTeamId == homeTeamId
            let leftAlphas = Self.radialAlphas(hostAppearance: hostAppearance, isWinner: leftWinner, isFinal: isFinal)
            let rightAlphas = Self.radialAlphasRight(
                hostAppearance: hostAppearance,
                isWinner: rightWinner,
                isFinal: isFinal
            )
            ZStack {
                radialHalf(
                    color: leftRGB.color,
                    alphas: leftAlphas,
                    center: UnitPoint(x: 0.08, y: 0.60),
                    isLeft: true
                )
                radialHalf(
                    color: rightRGB.color,
                    alphas: rightAlphas,
                    center: UnitPoint(x: 0.92, y: 0.40),
                    isLeft: false
                )
                goldSeam(in: geo.size)
            }
            .padding(-geo.size.height * 0.20)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .mask(verticalDecoMask)
        .allowsHitTesting(false)
    }

    private func radialHalf(
        color: Color,
        alphas: (peak: CGFloat, mid: CGFloat),
        center: UnitPoint,
        isLeft: Bool
    ) -> some View {
        RadialGradient(
            stops: [
                .init(color: color.opacity(alphas.peak), location: 0),
                .init(color: color.opacity(alphas.mid), location: 0.40),
                .init(color: color.opacity(0), location: 0.70)
            ],
            center: center,
            startRadius: 0,
            endRadius: 1.20
        )
        .clipShape(DiagonalTeamHalfClip(isLeft: isLeft))
    }

    private func goldSeam(in size: CGSize) -> some View {
        let peak: CGFloat = hostAppearance == .light ? 0.55 : 0.28
        let gold = hostAppearance == .light
            ? Color(red: 160 / 255, green: 124 / 255, blue: 44 / 255)
            : Color(red: 232 / 255, green: 209 / 255, blue: 122 / 255)
        return Rectangle()
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: gold.opacity(0), location: 0),
                        .init(color: gold.opacity(peak), location: 0.30),
                        .init(color: gold.opacity(peak), location: 0.70),
                        .init(color: gold.opacity(0), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1.5, height: size.height * 1.60)
            .rotationEffect(.degrees(17.5))
            .position(x: size.width * 0.50, y: size.height * 0.50)
            .offset(y: -size.height * 0.08)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.62),
                        .init(color: .clear, location: 0.76)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
    }

    private var verticalDecoMask: some View {
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.56),
                .init(color: .black.opacity(0.55), location: 0.70),
                .init(color: .clear, location: 0.82)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - Team tint colors & contrast helpers

extension PlayoffTeamColorSplitDeco {
    static func tintSourceRGB(forTeamId teamId: String) -> ColorContrast.RGB {
        guard let team = TeamThemeCatalog.team(id: teamId) else {
            return ColorContrast.RGB(r: 0.5, g: 0.5, b: 0.5)
        }
        return normalizeForTint(ColorContrast.RGB.from(hex: team.primaryHex))
    }

  /// Keeps pale navies and near-whites from blowing out subtle tints.
    static func normalizeForTint(_ rgb: ColorContrast.RGB) -> ColorContrast.RGB {
        let l = rgb.luminance
        let dark = ColorContrast.RGB(r: 0.12, g: 0.12, b: 0.14)
        let light = ColorContrast.RGB(r: 0.92, g: 0.92, b: 0.92)
        if l > 0.72 {
            return rgb.mixed(toward: dark, amount: 0.30)
        }
        if l < 0.06 {
            return rgb.mixed(toward: light, amount: 0.28)
        }
        if l < 0.12 {
            return rgb.mixed(toward: light, amount: 0.15)
        }
        return rgb
    }

    private static func radialAlphas(
        hostAppearance: ColorScheme,
        isWinner: Bool,
        isFinal: Bool
    ) -> (peak: CGFloat, mid: CGFloat) {
        if hostAppearance == .light {
            if isFinal {
                return isWinner ? (0.40, 0.22) : (0.13, 0.06)
            }
            return (0.26, 0.13)
        }
        if isFinal {
            return isWinner ? (0.42, 0.26) : (0.24, 0.12)
        }
        return (0.26, 0.14)
    }

    /// Right-side upcoming uses slightly different alphas in dark mode.
    static func radialAlphasRight(
        hostAppearance: ColorScheme,
        isWinner: Bool,
        isFinal: Bool
    ) -> (peak: CGFloat, mid: CGFloat) {
        if hostAppearance == .light {
            if isFinal {
                return isWinner ? (0.40, 0.22) : (0.13, 0.06)
            }
            return (0.17, 0.085)
        }
        if isFinal {
            return isWinner ? (0.42, 0.26) : (0.24, 0.12)
        }
        return (0.28, 0.15)
    }

    /// Conservative peak luminance behind labels (tint @ radial peak over palest glass).
    static func worstGlassPeakUnderTint(
        awayTeamId: String,
        homeTeamId: String,
        winnerTeamId: String?,
        isFinal: Bool,
        hostAppearance: ColorScheme,
        glassCompleted: Bool
    ) -> CGFloat {
        let glass = PlayoffChrome.glassLightestInk(completed: glassCompleted, hostAppearance: hostAppearance).luminance
        let leftRGB = tintSourceRGB(forTeamId: awayTeamId)
        let rightRGB = tintSourceRGB(forTeamId: homeTeamId)
        let leftWinner = isFinal && winnerTeamId == awayTeamId
        let rightWinner = isFinal && winnerTeamId == homeTeamId
        let leftA = radialAlphas(hostAppearance: hostAppearance, isWinner: leftWinner, isFinal: isFinal).peak
        let rightA = radialAlphasRight(
            hostAppearance: hostAppearance,
            isWinner: rightWinner,
            isFinal: isFinal
        ).peak
        let leftPeak = compositeLuminance(foreground: leftRGB, backgroundLuminance: glass, alpha: leftA)
        let rightPeak = compositeLuminance(foreground: rightRGB, backgroundLuminance: glass, alpha: rightA)
        return max(leftPeak, rightPeak, glass)
    }

    private static func compositeLuminance(
        foreground: ColorContrast.RGB,
        backgroundLuminance: Double,
        alpha: CGFloat
    ) -> CGFloat {
        let a = Double(alpha)
        let fg = foreground.luminance
        return CGFloat(a * fg + (1 - a) * backgroundLuminance)
    }
}

private struct DiagonalTeamHalfClip: Shape {
    let isLeft: Bool

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        if isLeft {
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: w * 0.62, y: 0))
            path.addLine(to: CGPoint(x: w * 0.38, y: h))
            path.addLine(to: CGPoint(x: 0, y: h))
        } else {
            path.move(to: CGPoint(x: w * 0.62, y: 0))
            path.addLine(to: CGPoint(x: w, y: 0))
            path.addLine(to: CGPoint(x: w, y: h))
            path.addLine(to: CGPoint(x: w * 0.38, y: h))
        }
        path.closeSubpath()
        return path
    }
}