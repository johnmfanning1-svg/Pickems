import SwiftUI

/// Option B playoff card: black glass fill, 2 pt gold gradient border, seal, event-note header.
struct PlayoffCardChrome<Content: View>: View {
    let eventNote: String?
    var isCompleted: Bool = false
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
        .background { PlayoffChrome.glassFill(completed: isCompleted) }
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
            if let note = trimmedEventNote {
                Text(note)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PlayoffChrome.goldHighlight(completed: isCompleted))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
            PlayoffSeal(size: 34)
                .shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1)
        }
        .frame(minHeight: 34)
    }
}

/// Dense playoff rows use the same black glass surface as comfortable cards (even in light mode).
struct PlayoffDenseRowChrome: ViewModifier {
    let isPlayoff: Bool
    var isCompleted: Bool = false

    func body(content: Content) -> some View {
        if isPlayoff {
            content
                .background { PlayoffChrome.glassFill(completed: isCompleted) }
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

enum PlayoffChrome {
    static let glassInk = ColorContrast.RGB.from(hex: "#0B0B0D")
    /// WCAG reference surface for labels on active playoff glass (opaque stops only).
    static let activeGlassInk = ColorContrast.RGB.from(hex: "#0C0B0E")
    /// Slightly darker ink for completed playoff cards.
    static let completedGlassInk = ColorContrast.RGB.from(hex: "#08080A")
    static let goldGlow = Color(red: 0.79, green: 0.64, blue: 0.30)
    static let pickFillOpacity = 0.25

    static func goldHighlight(completed: Bool = false) -> Color {
        completed
            ? Color(red: 0.82, green: 0.73, blue: 0.42)
            : Color(red: 0.91, green: 0.82, blue: 0.48) // #E8D07A
    }

    static func glassBackgroundInk(completed: Bool) -> ColorContrast.RGB {
        completed ? completedGlassInk : activeGlassInk
    }

    static func glassFill(completed: Bool = false) -> LinearGradient {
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
        return LinearGradient(
            stops: [
                .init(color: Color(red: 0.11, green: 0.09, blue: 0.063), location: 0),
                .init(color: Color(red: 0.056, green: 0.054, blue: 0.066), location: 0.36),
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