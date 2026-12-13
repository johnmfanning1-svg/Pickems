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

/// Comfortable / Dense picker with an optional Expand all control aligned under the Dense side.
struct KickoffDaySectionsDensityAccessory: View {
    @Binding var isDense: Bool
    var densityAccessibilityLabel: String
    var densityHint: String
    let weekId: String
    let sections: [BowlPickListChrome.KickoffDaySection]
    @Binding var expansion: KickoffDaySectionExpansion

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            DensityPicker(
                isDense: $isDense,
                accessibilityLabel: densityAccessibilityLabel,
                hint: densityHint
            )
            if !sections.isEmpty {
                KickoffDaySectionsExpansionButton(
                    weekId: weekId,
                    sections: sections,
                    expansion: $expansion
                )
            }
        }
    }
}

struct KickoffDaySectionsExpansionButton: View {
    @Environment(\.themePalette) private var theme
    @Environment(\.calendar) private var calendar

    let weekId: String
    let sections: [BowlPickListChrome.KickoffDaySection]
    @Binding var expansion: KickoffDaySectionExpansion

    private var sectionKeys: Set<String> {
        Set(sections.map { KickoffDaySectionExpansion.sectionKey(weekId: weekId, dayKey: $0.dayKey) })
    }

    private var allExpanded: Bool {
        let now = Date()
        return sections.allSatisfy { section in
            let key = KickoffDaySectionExpansion.sectionKey(weekId: weekId, dayKey: section.dayKey)
            let gameDay = section.games[0].kickoff
            return expansion.isExpanded(
                sectionKey: key,
                gameDay: gameDay,
                now: now,
                calendar: calendar
            )
        }
    }

    var body: some View {
        Button {
            PickemsHaptics.selection()
            withAnimation(.easeInOut(duration: 0.2)) {
                expansion.setAll(sectionKeys, expanded: !allExpanded)
            }
        } label: {
            Text(allExpanded ? "Collapse all" : "Expand all")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(theme.accent.opacity(0.12), in: Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(allExpanded ? "Collapse all kickoff days" : "Expand all kickoff days")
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