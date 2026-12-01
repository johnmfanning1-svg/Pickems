import SwiftUI

/// Option B playoff card: black glass fill, 2 pt gold gradient border, seal, event-note header.
struct PlayoffCardChrome<Content: View>: View {
    let eventNote: String?
    private let padding = EdgeInsets(top: 13, leading: 15, bottom: 12, trailing: 15)
    private let content: Content

    init(eventNote: String?, @ViewBuilder content: () -> Content) {
        self.eventNote = eventNote
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PickemsSpacing.xs) {
            eventNoteHeader
            content
        }
        .padding(padding)
        .background { glassFill }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(goldBorderGradient, lineWidth: 2)
        }
        .shadow(color: Color(red: 0.79, green: 0.64, blue: 0.30).opacity(0.14), radius: 14, x: 0, y: 0)
        .overlay(alignment: .topTrailing) {
            PlayoffSeal(size: 34)
                .padding(.top, 6)
                .padding(.trailing, 6)
                .shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1)
        }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var eventNoteHeader: some View {
        if let note = eventNote?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            Text(note)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(PlayoffChrome.goldHighlight)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 42)
        }
    }

    private var glassFill: some View {
        LinearGradient(
            stops: [
                .init(color: Color(red: 0.11, green: 0.09, blue: 0.063), location: 0),
                .init(color: Color(red: 0.078, green: 0.075, blue: 0.094).opacity(0.36), location: 0.36),
                .init(color: Color(red: 0.047, green: 0.047, blue: 0.055), location: 0.70),
                .init(color: Color(red: 0.043, green: 0.043, blue: 0.051), location: 1)
            ],
            startPoint: UnitPoint(x: 0.85, y: 0),
            endPoint: UnitPoint(x: 0.15, y: 1)
        )
    }

    private var goldBorderGradient: LinearGradient {
        LinearGradient(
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