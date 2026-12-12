import SwiftUI

struct BowlKickoffDayHeader: View {
    let title: String
    let gameCount: Int
    var pickedCount: Int?
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        Button {
            onToggle()
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PickemsColors.textPrimary)
                    HStack(spacing: 6) {
                        Text(gameCount == 1 ? "1 game" : "\(gameCount) games")
                        if let pickedCount, let line = pickProgressLine(picked: pickedCount, total: gameCount) {
                            Text("·")
                            Text(line)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textSecondary)
                    .rotationEffect(.degrees(isExpanded ? 0 : -90))
            }
            .padding(.horizontal, PickemsSpacing.md)
            .padding(.vertical, 10)
            .background(PickemsColors.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(PickemsColors.hairlineSubtle, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .accessibilityHint(isExpanded ? "Collapse games for this day" : "Expand games for this day")
    }

    private func pickProgressLine(picked: Int, total: Int) -> String? {
        guard total > 0 else { return nil }
        return "\(picked)/\(total) picked"
    }
}

struct BowlLivePickTallyStrip: View {
    let tally: BowlPickListChrome.LiveSideTally

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "person.2.fill")
                .font(.caption2)
                .foregroundStyle(PickemsColors.textSecondary)
            Text(tally.line)
                .font(.caption.weight(.medium))
                .foregroundStyle(PickemsColors.textSecondary)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, PickemsSpacing.md)
        .padding(.bottom, 4)
        .accessibilityLabel(BowlPickListChrome.accessibilityLabel(for: tally))
    }
}