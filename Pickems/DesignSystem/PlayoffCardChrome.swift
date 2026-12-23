import SwiftUI

/// Option B playoff card: glass fill, gold border, team-color split deco, seal, event-note header.
struct PlayoffCardChrome<Content: View>: View {
    let eventNote: String?
    var isCompleted: Bool = false
    var awayTeamId: String = ""
    var homeTeamId: String = ""
    var winnerTeamId: String? = nil
    @Environment(\.colorScheme) private var hostAppearance
    @Environment(\.playoffContrastMeasurementHidesLabelText) private var hidesLabelTextForContrast
    private let padding = EdgeInsets(top: 13, leading: 15, bottom: 12, trailing: 15)
    private let content: Content

    init(
        eventNote: String?,
        isCompleted: Bool = false,
        awayTeamId: String = "",
        homeTeamId: String = "",
        winnerTeamId: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.eventNote = eventNote
        self.isCompleted = isCompleted
        self.awayTeamId = awayTeamId
        self.homeTeamId = homeTeamId
        self.winnerTeamId = winnerTeamId
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PickemsSpacing.xs) {
            playoffHeader
            content
        }
        .padding(padding)
        .background {
            ZStack {
                PlayoffChrome.glassFill(completed: isCompleted, hostAppearance: hostAppearance)
                if !awayTeamId.isEmpty, !homeTeamId.isEmpty {
                    PlayoffTeamColorSplitDeco(
                        awayTeamId: awayTeamId,
                        homeTeamId: homeTeamId,
                        winnerTeamId: winnerTeamId,
                        isFinal: isCompleted
                    )
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    PlayoffChrome.goldBorderGradient(completed: isCompleted, hostAppearance: hostAppearance),
                    lineWidth: 2
                )
        }
        .shadow(
            color: PlayoffChrome.cardShadow(hostAppearance: hostAppearance, completed: isCompleted),
            radius: hostAppearance == .light ? 9 : 14,
            x: 0,
            y: hostAppearance == .light ? 3 : 0
        )
    }

    private var trimmedEventNote: String? {
        guard let note = eventNote?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else {
            return nil
        }
        return note
    }

    /// Always reserves seal space so matchup checkmarks never sit under the 34pt mark.
    private var playoffHeader: some View {
        HStack(alignment: .top, spacing: 8) {
            Group {
                if let note = trimmedEventNote {
                    Text(note)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(
                hidesLabelTextForContrast
                    ? Color.clear
                    : PlayoffChrome.headerNoteColor(hostAppearance: hostAppearance, completed: isCompleted)
            )

            PlayoffSeal(size: 34, lightFill: hostAppearance == .light)
                .opacity(hidesLabelTextForContrast ? 0.001 : 1)
                .modifier(
                    PlayoffSealDropShadow(
                        color: hidesLabelTextForContrast
                            ? .clear
                            : PlayoffChrome.sealDropShadowColor(hostAppearance: hostAppearance),
                        radius: hostAppearance == .light ? 1.5 : 2
                    )
                )
                .accessibilityHidden(hidesLabelTextForContrast)
        }
        .frame(minHeight: 34)
    }
}

/// Dense playoff rows share fill + team-color split on the row surface.
struct PlayoffDenseRowChrome: ViewModifier {
    let isPlayoff: Bool
    var isCompleted: Bool = false
    var awayTeamId: String = ""
    var homeTeamId: String = ""
    var winnerTeamId: String? = nil
    @Environment(\.colorScheme) private var hostAppearance

    func body(content: Content) -> some View {
        if isPlayoff {
            content
                .background {
                    ZStack {
                        PlayoffChrome.glassFill(completed: isCompleted, hostAppearance: hostAppearance)
                        if !awayTeamId.isEmpty, !homeTeamId.isEmpty {
                            PlayoffTeamColorSplitDeco(
                                awayTeamId: awayTeamId,
                                homeTeamId: homeTeamId,
                                winnerTeamId: winnerTeamId,
                                isFinal: isCompleted
                            )
                        }
                    }
                }
        } else {
            content
        }
    }
}

/// 2 pt gold leading accent for dense playoff rows inside a shared grouped card.
struct PlayoffDenseLeadingBar: View {
    @Environment(\.colorScheme) private var hostAppearance

    var body: some View {
        LinearGradient(
            colors: PlayoffChrome.goldBarColors(hostAppearance: hostAppearance),
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(width: 2)
    }
}

/// Plain pick controls stay full-strength when `.disabled(true)` on playoff glass (system still dims plain buttons).
struct PlayoffLockedPickButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(1)
    }
}

private struct PlayoffSealDropShadow: ViewModifier {
    let color: Color
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.shadow(color: color, radius: radius, x: 0, y: 1)
    }
}

enum PlayoffChrome {
    static let glassInk = ColorContrast.RGB.from(hex: "#0B0B0D")
    static let goldGlow = Color(red: 0.79, green: 0.64, blue: 0.30)
    static let pickFillOpacity = 0.25
    static let pickStrokeHalo = Color.white.opacity(0.42)

    static func teamNameInk(hostAppearance: ColorScheme) -> Color {
        ink(hostAppearance: hostAppearance).textPrimary.color
    }

    static func ink(hostAppearance: ColorScheme) -> PlayoffInkTokens {
        hostAppearance == .light ? .light : .dark
    }

    struct PlayoffInkTokens {
        let textPrimary: ColorContrast.RGB
        let textSecondary: ColorContrast.RGB
        let headerNote: ColorContrast.RGB
        let quarterCaption: ColorContrast.RGB
        let covered: ColorContrast.RGB
        let pillText: ColorContrast.RGB
        let pillStrokeOpacity: CGFloat

        static let dark = PlayoffInkTokens(
            textPrimary: PickemsSurfaces.dark.textPrimary,
            textSecondary: PickemsSurfaces.dark.textSecondary,
            headerNote: ColorContrast.RGB(r: 0.91, g: 0.82, b: 0.48),
            quarterCaption: PickemsSurfaces.dark.warning,
            covered: PickemsSurfaces.dark.success,
            pillText: PickemsSurfaces.dark.textPrimary,
            pillStrokeOpacity: 0.55
        )

        static let light = PlayoffInkTokens(
            textPrimary: ColorContrast.RGB(r: 20 / 255, g: 20 / 255, b: 26 / 255),
            textSecondary: ColorContrast.RGB(r: 60 / 255, g: 60 / 255, b: 67 / 255),
            headerNote: ColorContrast.RGB(r: 96 / 255, g: 72 / 255, b: 18 / 255),
            quarterCaption: ColorContrast.RGB(r: 128 / 255, g: 96 / 255, b: 24 / 255),
            covered: ColorContrast.RGB(r: 22 / 255, g: 120 / 255, b: 60 / 255),
            pillText: ColorContrast.RGB(r: 40 / 255, g: 40 / 255, b: 46 / 255),
            pillStrokeOpacity: 0.62
        )
    }

    static func headerNoteColor(hostAppearance: ColorScheme, completed: Bool) -> Color {
        let tokens = ink(hostAppearance: hostAppearance)
        if hostAppearance == .dark, completed {
            return ColorContrast.RGB(r: 0.82, g: 0.73, b: 0.42).color
        }
        return tokens.headerNote.color
    }

    static func sealDropShadowColor(hostAppearance: ColorScheme) -> Color {
        hostAppearance == .light
            ? Color(red: 90 / 255, green: 70 / 255, blue: 20 / 255).opacity(0.28)
            : .black.opacity(0.45)
    }

    static func cardShadow(hostAppearance: ColorScheme, completed: Bool) -> Color {
        if hostAppearance == .light {
            return Color(red: 120 / 255, green: 96 / 255, blue: 40 / 255).opacity(0.14)
        }
        return goldGlow.opacity(completed ? 0.08 : 0.14)
    }

    static func goldBarColors(hostAppearance: ColorScheme) -> [Color] {
        if hostAppearance == .light {
            return [
                Color(red: 214 / 255, green: 182 / 255, blue: 92 / 255),
                Color(red: 184 / 255, green: 146 / 255, blue: 60 / 255),
                Color(red: 132 / 255, green: 102 / 255, blue: 36 / 255)
            ]
        }
        return [
            Color(red: 0.91, green: 0.82, blue: 0.48),
            Color(red: 0.79, green: 0.64, blue: 0.30),
            Color(red: 0.55, green: 0.43, blue: 0.16)
        ]
    }

    static func goldHighlightRGB(completed: Bool = false, hostAppearance: ColorScheme = .dark) -> ColorContrast.RGB {
        if hostAppearance == .light {
            return ink(hostAppearance: .light).headerNote
        }
        return completed
            ? ColorContrast.RGB(r: 0.82, g: 0.73, b: 0.42)
            : ColorContrast.RGB(r: 0.91, g: 0.82, b: 0.48)
    }

    static func goldHighlight(completed: Bool = false, hostAppearance: ColorScheme = .dark) -> Color {
        goldHighlightRGB(completed: completed, hostAppearance: hostAppearance).color
    }

    static let lockedSpreadPillStrokeOpacity: CGFloat = 0.55

    static func liveQuarterCaptionRGB(
        awayTeamId: String,
        homeTeamId: String,
        winnerTeamId: String?,
        isFinal: Bool,
        hostAppearance: ColorScheme,
        glassCompleted: Bool
    ) -> ColorContrast.RGB {
        let background = PlayoffTeamColorSplitDeco.worstGlassRGBUnderTint(
            awayTeamId: awayTeamId,
            homeTeamId: homeTeamId,
            winnerTeamId: winnerTeamId,
            isFinal: isFinal,
            hostAppearance: hostAppearance,
            glassCompleted: glassCompleted
        )
        let tokens = ink(hostAppearance: hostAppearance)
        let base = hostAppearance == .light ? tokens.quarterCaption : PickemsSurfaces.dark.warning
        return contrastAdjustedForeground(
            base: base,
            background: background,
            toward: tokens.textPrimary
        )
    }

    static func liveQuarterCaptionColor(
        awayTeamId: String,
        homeTeamId: String,
        winnerTeamId: String?,
        isFinal: Bool,
        hostAppearance: ColorScheme,
        glassCompleted: Bool
    ) -> Color {
        liveQuarterCaptionRGB(
            awayTeamId: awayTeamId,
            homeTeamId: homeTeamId,
            winnerTeamId: winnerTeamId,
            isFinal: isFinal,
            hostAppearance: hostAppearance,
            glassCompleted: glassCompleted
        ).color
    }

    static func pickWinRGB(
        awayTeamId: String,
        homeTeamId: String,
        winnerTeamId: String?,
        isFinal: Bool,
        hostAppearance: ColorScheme,
        glassCompleted: Bool
    ) -> ColorContrast.RGB {
        let background = PlayoffTeamColorSplitDeco.worstGlassRGBUnderTint(
            awayTeamId: awayTeamId,
            homeTeamId: homeTeamId,
            winnerTeamId: winnerTeamId,
            isFinal: isFinal,
            hostAppearance: hostAppearance,
            glassCompleted: glassCompleted
        )
        let base = ink(hostAppearance: hostAppearance).covered
        return contrastAdjustedForeground(
            base: base,
            background: background,
            toward: ink(hostAppearance: hostAppearance).textPrimary
        )
    }

    static func pickLossRGB(
        awayTeamId: String,
        homeTeamId: String,
        winnerTeamId: String?,
        isFinal: Bool,
        hostAppearance: ColorScheme,
        glassCompleted: Bool
    ) -> ColorContrast.RGB {
        let background = PlayoffTeamColorSplitDeco.worstGlassRGBUnderTint(
            awayTeamId: awayTeamId,
            homeTeamId: homeTeamId,
            winnerTeamId: winnerTeamId,
            isFinal: isFinal,
            hostAppearance: hostAppearance,
            glassCompleted: glassCompleted
        )
        let base = PickemsSurfaces.palette(for: hostAppearance).lost
        return contrastAdjustedForeground(
            base: base,
            background: background,
            toward: ink(hostAppearance: hostAppearance).textPrimary
        )
    }

    static func sideColumnCaptionRGB(
        teamId: String,
        awayTeamId: String,
        homeTeamId: String,
        winnerTeamId: String?,
        isFinal: Bool,
        hostAppearance: ColorScheme,
        glassCompleted: Bool
    ) -> ColorContrast.RGB {
        let glass = glassLightestInk(completed: glassCompleted, hostAppearance: hostAppearance)
        let tint = PlayoffTeamColorSplitDeco.tintSourceRGB(forTeamId: teamId)
        let isWinner = isFinal && winnerTeamId == teamId
        let alphas = teamId == homeTeamId
            ? PlayoffTeamColorSplitDeco.radialAlphasRight(
                hostAppearance: hostAppearance,
                isWinner: isWinner,
                isFinal: isFinal
            )
            : PlayoffTeamColorSplitDeco.radialAlphas(
                hostAppearance: hostAppearance,
                isWinner: isWinner,
                isFinal: isFinal
            )
        let background = glass.mixed(toward: tint, amount: Double(alphas.peak))
        let tokens = ink(hostAppearance: hostAppearance)
        return contrastAdjustedForeground(
            base: tokens.textSecondary,
            background: background,
            toward: tokens.textPrimary
        )
    }

    private static func contrastAdjustedForeground(
        base: ColorContrast.RGB,
        background: ColorContrast.RGB,
        toward highlight: ColorContrast.RGB,
        minimumRatio: Double = ColorContrast.minimumAccentContrast
    ) -> ColorContrast.RGB {
        func ratio(foreground: ColorContrast.RGB) -> Double {
            ColorContrast.contrastRatio(foreground, background)
        }
        if ratio(foreground: base) >= minimumRatio {
            return base
        }
        var low = 0.0
        var high = 1.0
        var best = base
        for _ in 0..<12 {
            let mid = (low + high) / 2
            let candidate = base.mixed(toward: highlight, amount: mid)
            if ratio(foreground: candidate) >= minimumRatio {
                best = candidate
                high = mid
            } else {
                low = mid
            }
        }
        return best
    }

    static func lockedSpreadPillStrokeRGB(
        background: ColorContrast.RGB,
        strokeColor: ColorContrast.RGB,
        strokeOpacity: CGFloat
    ) -> ColorContrast.RGB {
        let ink = min(1, max(0, strokeOpacity))
        return strokeColor.mixed(toward: background, amount: Double(1 - ink))
    }

    static func glassLightestInk(completed: Bool, hostAppearance: ColorScheme = .dark) -> ColorContrast.RGB {
        if hostAppearance == .light {
            return ColorContrast.RGB(r: 1, g: 253 / 255, b: 248 / 255)
        }
        return completed
            ? ColorContrast.RGB(r: 0.085, g: 0.070, b: 0.050)
            : ColorContrast.RGB(r: 0.11, g: 0.09, b: 0.063)
    }

    static func glassFill(completed: Bool = false, hostAppearance: ColorScheme = .dark) -> LinearGradient {
        let points = (
            start: UnitPoint(x: 0.85, y: 0),
            end: UnitPoint(x: 0.15, y: 1)
        )
        if hostAppearance == .light {
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 1, green: 250 / 255, blue: 236 / 255), location: 0),
                    .init(color: Color(red: 1, green: 253 / 255, blue: 248 / 255), location: 0.40),
                    .init(color: .white, location: 0.75),
                    .init(color: .white, location: 1)
                ],
                startPoint: points.start,
                endPoint: points.end
            )
        }
        if completed {
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 0.085, green: 0.070, blue: 0.050), location: 0),
                    .init(color: Color(red: 0.056, green: 0.054, blue: 0.064), location: 0.36),
                    .init(color: Color(red: 0.036, green: 0.036, blue: 0.043), location: 0.70),
                    .init(color: Color(red: 0.031, green: 0.031, blue: 0.038), location: 1)
                ],
                startPoint: points.start,
                endPoint: points.end
            )
        }
        return LinearGradient(
            stops: [
                .init(color: Color(red: 0.11, green: 0.09, blue: 0.063), location: 0),
                .init(color: Color(red: 0.078, green: 0.075, blue: 0.094).opacity(0.36), location: 0.36),
                .init(color: Color(red: 0.047, green: 0.047, blue: 0.055), location: 0.70),
                .init(color: Color(red: 0.043, green: 0.043, blue: 0.051), location: 1)
            ],
            startPoint: points.start,
            endPoint: points.end
        )
    }

    static func goldBorderGradient(completed: Bool = false, hostAppearance: ColorScheme = .dark) -> LinearGradient {
        if hostAppearance == .light {
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 214 / 255, green: 182 / 255, blue: 92 / 255), location: 0),
                    .init(color: Color(red: 184 / 255, green: 146 / 255, blue: 60 / 255), location: 0.40),
                    .init(color: Color(red: 132 / 255, green: 102 / 255, blue: 36 / 255), location: 0.80),
                    .init(color: Color(red: 214 / 255, green: 182 / 255, blue: 92 / 255), location: 1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        if completed {
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 0.78, green: 0.69, blue: 0.40), location: 0),
                    .init(color: Color(red: 0.64, green: 0.51, blue: 0.24), location: 0.40),
                    .init(color: Color(red: 0.45, green: 0.35, blue: 0.13), location: 0.80),
                    .init(color: Color(red: 0.78, green: 0.69, blue: 0.40), location: 1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            stops: [
                .init(color: Color(red: 0.91, green: 0.82, blue: 0.48), location: 0),
                .init(color: Color(red: 0.79, green: 0.64, blue: 0.30), location: 0.40),
                .init(color: Color(red: 0.55, green: 0.43, blue: 0.16), location: 0.80),
                .init(color: Color(red: 0.91, green: 0.82, blue: 0.48), location: 1)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// Legacy dark-only ink reference for tests that still sample dark glass.
extension PlayoffChrome {
    static var teamNameInk: Color { PlayoffInkTokens.dark.textPrimary.color }
}
