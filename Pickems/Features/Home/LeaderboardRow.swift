import SwiftUI

struct LeaderboardRow: View {
    let entry: StandingEntry
    var showWeekly: Bool = false
    var showBowl: Bool = false
    var streak: Int = 0
    var isPerfectSaturday: Bool = false
    var isCommissioner: Bool = false
    var coordinatorRole: LeagueCoordinatorRole? = nil
    var showsDisclosure: Bool = false
    /// Keep the chevron's width even when the chevron is hidden so records line up with tappable rows.
    var reservesDisclosureSpace: Bool = false
    /// When set, ranks after first place show games back of this win total instead of batting average.
    var leaderWins: Int? = nil
    /// Name and avatar push this member's league profile. The record column stays put.
    var opensProfile: Bool = false
    @Environment(\.themePalette) private var theme

    private var recordWins: Int {
        if showWeekly { return entry.weeklyWins }
        return entry.seasonWins
    }

    private var recordLosses: Int {
        if showWeekly { return entry.weeklyLosses }
        return entry.seasonLosses
    }

    private var secondaryCaption: String {
        StandingsGap.leaderboardCaption(
            rank: entry.rank,
            wins: recordWins,
            losses: recordLosses,
            leaderWins: leaderWins
        )
    }

    var body: some View {
        HStack(spacing: PickemsSpacing.sm) {
            rankLabel

            if opensProfile {
                LeagueMemberProfileLink(userId: entry.id) {
                    memberIdentity
                }
                .accessibilityLabel(accessibilityLabel)
            } else {
                memberIdentity
            }

            Spacer(minLength: 8)

            recordColumn
                .accessibilityHidden(opensProfile)

            if showsDisclosure || reservesDisclosureSpace {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textSecondary)
                    .opacity(showsDisclosure ? 1 : 0)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .modifier(LeaderboardRowAccessibility(opensProfile: opensProfile, label: accessibilityLabel))
    }

    private var rankLabel: some View {
        Text("#\(entry.rank)")
            .font(PickemsTypography.display(18).monospacedDigit())
            .foregroundStyle(theme.accent)
            .frame(width: 36, alignment: .leading)
            .accessibilityHidden(opensProfile)
            .pickemsRankMotion(trigger: entry.rank)
    }

    private var memberIdentity: some View {
        HStack(spacing: PickemsSpacing.sm) {
            InitialsAvatar(
                initials: String(entry.displayName.prefix(2)).uppercased(),
                colorHex: entry.avatarColorHex,
                imageURL: entry.avatarImageURL,
                size: 36
            )
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.displayName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(PickemsColors.textPrimary)
                        .lineLimit(1)
                    if isCommissioner {
                        Image(systemName: "gavel")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.accent)
                            .accessibilityLabel("Commissioner")
                    }
                    if let coordinatorRole {
                        LeagueRoleBadge(role: coordinatorRole)
                    }
                }
                HStack(spacing: 6) {
                    if entry.isTied {
                        Text("Tied")
                            .font(.caption)
                            .foregroundStyle(PickemsColors.warning)
                    }
                    StreakBadgeView(streak: streak, isPerfect: isPerfectSaturday)
                }
            }
        }
    }

    private var recordColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(recordWins)-\(recordLosses)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(PickemsColors.textPrimary)
            Text(secondaryCaption)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(PickemsColors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var accessibilityLabel: String {
        let record = recordAccessibilityPhrase
        let tied = entry.isTied ? ", tied for rank" : ""
        let coordinator = coordinatorRole.map { ", \($0.title)" } ?? ""
        let role = (isCommissioner ? ", commissioner" : "") + coordinator
        return "Rank \(entry.rank), \(entry.displayName)\(role), \(record), \(accessibilitySecondary)\(tied)"
    }

    private var recordAccessibilityPhrase: String {
        if showWeekly {
            return "\(entry.weeklyWins) wins, \(entry.weeklyLosses) losses this week"
        }
        return "\(entry.seasonWins) wins, \(entry.seasonLosses) losses this season"
    }

    private var accessibilitySecondary: String {
        if recordWins + recordLosses == 0 {
            return spokenGamesBack
        }
        if entry.rank <= 1 || leaderWins == nil {
            return "batting average \(secondaryCaption)"
        }
        return spokenGamesBack
    }

    private var spokenGamesBack: String {
        guard let leaderWins, entry.rank > 1 else { return "Even" }
        let back = leaderWins - recordWins
        if back == 0 { return "Even" }
        return "\(back) games back"
    }
}

private struct LeaderboardRowAccessibility: ViewModifier {
    let opensProfile: Bool
    let label: String

    func body(content: Content) -> some View {
        if opensProfile {
            content.accessibilityElement(children: .contain)
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        }
    }
}
