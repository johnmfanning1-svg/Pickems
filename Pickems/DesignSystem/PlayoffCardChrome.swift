import SwiftUI

/// Option B playoff card: black glass fill, 2 pt gold gradient border, seal, event-note header.
struct PlayoffCardChrome<Content: View>: View {
    let eventNote: String?
    var isCompleted: Bool = false
    @Environment(\.colorScheme) private var hostAppearance
    @Environment(\.playoffContrastMeasurementHidesLabelText) private var hidesLabelTextForContrast
    private let padding = EdgeInsets(top: 13, leading: 15, bottom: 12, trailing: 15)
    private let content: Content

    init(eventNote: String?, isCompleted: Bool = false, @ViewBuilder content: () -> Content) {
        self.eventNote = eventNote
        self.isCompleted = isCompleted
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
                PlayoffCardSheen.AnimatedSweep(
                    hostAppearance: hostAppearance,
                    completed: isCompleted
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(PlayoffChrome.goldBorderGradient(completed: isCompleted), lineWidth: 2)
        }
        .shadow(color: PlayoffChrome.goldGlow.opacity(isCompleted ? 0.08 : 0.14), radius: 14, x: 0, y: 0)
        // Card stays black-and-gold in light mode; force dark semantic colors for labels on glass.
        .environment(\.colorScheme, .dark)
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
                    : PlayoffChrome.goldHighlight(completed: isCompleted)
            )
            .shadow(color: hidesLabelTextForContrast ? .clear : .black.opacity(0.55), radius: 2, x: 0, y: 1)

            PlayoffSeal(size: 34)
                .opacity(hidesLabelTextForContrast ? 0.001 : 1)
                .shadow(color: hidesLabelTextForContrast ? .clear : .black.opacity(0.45), radius: 2, x: 0, y: 1)
                .accessibilityHidden(hidesLabelTextForContrast)
        }
        .frame(minHeight: 34)
    }
}

/// Dense playoff rows use the same black glass surface as comfortable cards (even in light mode).
struct PlayoffDenseRowChrome: ViewModifier {
    let isPlayoff: Bool
    var isCompleted: Bool = false
    @Environment(\.colorScheme) private var hostAppearance

    func body(content: Content) -> some View {
        if isPlayoff {
            content
                .background {
                    ZStack {
                        PlayoffChrome.glassFill(completed: isCompleted, hostAppearance: hostAppearance)
                        PlayoffCardSheen.AnimatedSweep(
                            hostAppearance: hostAppearance,
                            completed: isCompleted
                        )
                    }
                }
                .environment(\.colorScheme, .dark)
        } else {
            content
        }
    }
}

/// 2 pt gold leading accent for dense playoff rows inside a shared grouped card.
struct PlayoffDenseLeadingBar: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.91, green: 0.82, blue: 0.48),
                Color(red: 0.79, green: 0.64, blue: 0.30),
                Color(red: 0.55, green: 0.43, blue: 0.16)
            ],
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

enum PlayoffChrome {
    static let glassInk = ColorContrast.RGB.from(hex: "#0B0B0D")
    static let goldGlow = Color(red: 0.79, green: 0.64, blue: 0.30)
    static let pickFillOpacity = 0.25
    static let teamNameInk = PickemsSurfaces.dark.textPrimary.color
    /// WCAG pick-stroke outline when a team accent still fails on the palest glass tone.
    static let pickStrokeHalo = Color.white.opacity(0.42)

    static func goldHighlightRGB(completed: Bool = false) -> ColorContrast.RGB {
        goldHighlightRGB(backgroundPeak: 0, completed: completed)
    }

    /// Gold header ink composited against measured glass peak (sheen-on sweep).
    static func goldHighlightRGB(backgroundPeak: CGFloat, completed: Bool = false) -> ColorContrast.RGB {
        let base = completed
            ? ColorContrast.RGB(r: 0.82, g: 0.73, b: 0.42)
            : ColorContrast.RGB(r: 0.91, g: 0.82, b: 0.48)
        let peak = min(1, max(0, backgroundPeak))
        guard peak > 0.01 else { return base }
        let target = ColorContrast.minimumAccentContrast
        func ratio(foreground: ColorContrast.RGB) -> Double {
            ColorContrast.contrastRatio(foreground, ColorContrast.RGB(r: Double(peak), g: Double(peak), b: Double(peak)))
        }
        if ratio(foreground: base) >= target {
            return base
        }
        let white = ColorContrast.RGB(r: 1, g: 1, b: 1)
        var low = 0.0
        var high = 1.0
        var best = base
        for _ in 0..<16 {
            let mid = (low + high) / 2
            let candidate = base.mixed(toward: white, amount: mid)
            if ratio(foreground: candidate) >= target {
                best = candidate
                high = mid
            } else {
                low = mid
            }
        }
        if ratio(foreground: best) < target {
            return white
        }
        return best
    }

    static func goldHighlight(completed: Bool = false) -> Color {
        goldHighlightRGB(completed: completed).color
    }

    /// Worst gamma-encoded glass peak behind Q3 caption (16-phase sheen-on, ink hidden, Iowa–Tenn).
    /// Calibrated on main #257 softLight sheen (CI A-only run ~0.093), not option-1 plusLighter.
    /// Kept in sync by `liveQuarterCaptionGlassPeakMatchesMeasurementDerivedConstant`.
    static let liveQuarterCaptionSweepWorstGlassPeak: CGFloat = 0.093

    /// Capsule stroke opacity on CFP locked spread pill (`LockedSpreadLabel`).
    static let lockedSpreadPillStrokeOpacity: CGFloat = 0.55

    /// Live quarter caption on glass — foreground tuned against `liveQuarterCaptionSweepWorstGlassPeak`.
    static func liveQuarterCaptionRGB(completed: Bool = false) -> ColorContrast.RGB {
        _ = completed
        let backgroundPeak = liveQuarterCaptionSweepWorstGlassPeak
        let target = ColorContrast.minimumAccentContrast
        func ratio(foreground: ColorContrast.RGB) -> Double {
            let lighter = max(foreground.luminance, backgroundPeak)
            let darker = min(foreground.luminance, backgroundPeak)
            return Double((lighter + 0.05) / (darker + 0.05))
        }
        let base = PickemsSurfaces.dark.warning
        if ratio(foreground: base) >= target {
            return base
        }
        let white = PickemsSurfaces.dark.textPrimary
        var low = 0.0
        var high = 1.0
        var best = base
        for _ in 0..<12 {
            let mid = (low + high) / 2
            let candidate = base.mixed(toward: white, amount: mid)
            if ratio(foreground: candidate) >= target {
                best = candidate
                high = mid
            } else {
                low = mid
            }
        }
        return best
    }

    static func liveQuarterCaptionColor(completed: Bool = false) -> Color {
        liveQuarterCaptionRGB(completed: completed).color
    }

    /// Capsule stroke as composited on glass (`lockedColor` @ strokeOpacity over gamma-encoded background).
    static func lockedSpreadPillStrokeRGB(
        backgroundPeak: CGFloat,
        lockedColor: ColorContrast.RGB = PickemsSurfaces.dark.textPrimary,
        strokeOpacity: CGFloat = lockedSpreadPillStrokeOpacity
    ) -> ColorContrast.RGB {
        let peak = min(1, max(0, backgroundPeak))
        let bg = ColorContrast.RGB(r: Double(peak), g: Double(peak), b: Double(peak))
        let ink = min(1, max(0, strokeOpacity))
        return lockedColor.mixed(toward: bg, amount: Double(1 - ink))
    }

    /// Top gradient stop — palest glass tone (contrast reference for foreground on the card).
    static func glassLightestInk(completed: Bool) -> ColorContrast.RGB {
        completed
            ? ColorContrast.RGB(r: 0.085, g: 0.070, b: 0.050)
            : ColorContrast.RGB(r: 0.11, g: 0.09, b: 0.063)
    }

    static func glassFill(completed: Bool = false, hostAppearance: ColorScheme = .dark) -> LinearGradient {
        let points = (
            start: UnitPoint(x: 0.85, y: 0),
            end: UnitPoint(x: 0.15, y: 1)
        )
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
        let midStopOpacity: CGFloat = hostAppearance == .light ? 1 : 0.36
        return LinearGradient(
            stops: [
                .init(color: Color(red: 0.11, green: 0.09, blue: 0.063), location: 0),
                .init(color: Color(red: 0.078, green: 0.075, blue: 0.094).opacity(midStopOpacity), location: 0.36),
                .init(color: Color(red: 0.047, green: 0.047, blue: 0.055), location: 0.70),
                .init(color: Color(red: 0.043, green: 0.043, blue: 0.051), location: 1)
            ],
            startPoint: points.start,
            endPoint: points.end
        )
    }

    static func goldBorderGradient(completed: Bool = false) -> LinearGradient {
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
