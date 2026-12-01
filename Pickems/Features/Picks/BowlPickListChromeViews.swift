import SwiftUI

struct BowlKickoffDayHeader: View {
    let title: String
    let gameCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PickemsColors.textPrimary)
            Text(gameCount == 1 ? "1 game" : "\(gameCount) games")
                .font(.caption)
                .foregroundStyle(PickemsColors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, PickemsSpacing.md)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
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