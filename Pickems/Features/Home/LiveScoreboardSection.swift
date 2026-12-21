import SwiftUI

struct LiveGameRow: View {
    let card: ESPNLiveGameCard
    @Environment(\.themePalette) private var theme

    var body: some View {
        // `.contain` so VoiceOver can reach LockedSpreadLabel's "Line info" button.
        // Away column carries the row summary; the spread chip keeps its own children.
        PickemsCard {
            VStack(spacing: PickemsSpacing.sm) {
                HStack(spacing: PickemsSpacing.sm) {
                    teamColumn(
                        name: card.awayTeamAbbreviation,
                        logo: card.awayTeamLogoURL,
                        rank: card.awayCuratedRank,
                        score: card.awayScore,
                        caption: "Away"
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityLabel)

                    VStack(spacing: PickemsSpacing.xxs) {
                        if card.status == .scheduled {
                            Text(
                                GameKickoffLine.make(
                                    kickoff: card.kickoff,
                                    broadcastLabel: nil,
                                    dateStyle: .compactMonthDay,
                                    includeBroadcast: false
                                )
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PickemsColors.textSecondary)
                            .multilineTextAlignment(.center)
                            .accessibilityHidden(true)
                        } else {
                            Text(card.homeClockLine)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(card.status == .inProgress ? PickemsColors.warning : PickemsColors.textSecondary)
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(0.8)
                                .lineLimit(2)
                                .accessibilityHidden(true)
                        }
                        Text(GameKickoffLine.networkLabel(card.broadcastLabel))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(PickemsColors.textSecondary)
                            .multilineTextAlignment(.center)
                            .accessibilityHidden(true)
                        if let spread = card.spreadLabel {
                            if card.isSlateGame {
                                LockedSpreadLabel(
                                    lockedText: spread,
                                    liveText: card.liveSpreadLabel,
                                    isLocked: true,
                                    isFinal: card.status == .final
                                )
                                .multilineTextAlignment(.center)
                            } else {
                                Text(spread)
                                    .font(.caption2)
                                    .foregroundStyle(PickemsColors.textSecondary)
                                    .accessibilityHidden(true)
                            }
                        }
                        if card.isSlateGame, let pick = card.userPickTeamAbbreviation {
                            HStack(spacing: PickemsSpacing.xxs) {
                                Text("Pick: \(pick)")
                                    .font(.caption2)
                                pickResultIcon
                            }
                            .foregroundStyle(pickResultColor)
                            .accessibilityHidden(true)
                        }
                    }
                    .frame(minWidth: 80)

                    teamColumn(
                        name: card.homeTeamAbbreviation,
                        logo: card.homeTeamLogoURL,
                        rank: card.homeCuratedRank,
                        score: card.homeScore,
                        caption: "Home"
                    )
                    .accessibilityHidden(true)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var accessibilityLabel: String {
        var parts: [String] = []
        let awayScore = card.awayScore.map { "\($0)" } ?? "not started"
        let homeScore = card.homeScore.map { "\($0)" } ?? "not started"
        let awayName = TeamDisplay.rankedLabel(
            abbreviation: card.awayTeamAbbreviation,
            rank: card.awayCuratedRank
        )
        let homeName = TeamDisplay.rankedLabel(
            abbreviation: card.homeTeamAbbreviation,
            rank: card.homeCuratedRank
        )
        parts.append("\(awayName) \(awayScore), \(homeName) \(homeScore)")
        if card.status == .scheduled {
            parts.append(
                GameKickoffLine.make(
                    kickoff: card.kickoff,
                    broadcastLabel: nil,
                    dateStyle: .compactMonthDay,
                    includeBroadcast: false
                )
            )
        } else {
            parts.append(card.homeClockLine)
        }
        parts.append(GameKickoffLine.networkLabel(card.broadcastLabel))
        // Slate spread copy comes from LockedSpreadLabel so its "Line info" button stays reachable.
        if let spread = card.spreadLabel, !card.isSlateGame {
            parts.append(spread)
        }
        if card.isSlateGame, let pick = card.userPickTeamAbbreviation {
            parts.append("Your pick: \(pick)")
            if let result = card.pickResult {
                switch result {
                case .win: parts.append("pick won")
                case .loss: parts.append("pick lost")
                case .push: parts.append("push")
                case .voided: parts.append(SlateGame.GameStatus.voidedDisplayTitle.lowercased())
                case .pending: parts.append("result pending")
                }
            }
        }
        return parts.joined(separator: ". ")
    }

    @ViewBuilder
    private var pickResultIcon: some View {
        switch card.pickResult {
        case .win: Image(systemName: "checkmark.circle.fill")
        case .loss: Image(systemName: "xmark.circle.fill")
        case .push: Image(systemName: "minus.circle.fill")
        case .voided: Image(systemName: "slash.circle")
        case .pending, .none: EmptyView()
        }
    }

    private var pickResultColor: Color {
        switch card.pickResult {
        case .win: return PickemsColors.success
        case .loss: return GamePickRowPresentation.pickResultTone(.loss).color
        case .push: return PickemsColors.textSecondary
        case .voided: return GamePickRowPresentation.pickResultTone(.voided).color
        case .pending, .none: return PickemsColors.warning
        }
    }

    private func teamColumn(name: String, logo: String?, rank: Int?, score: Int?, caption: String) -> some View {
        VStack(spacing: 2) {
            TeamMark(logoURL: logo, abbreviation: name, rank: rank, size: 32)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(PickemsColors.textSecondary)
            if let score {
                Text("\(score)")
                    .font(.title3.bold())
                    .foregroundStyle(PickemsColors.textPrimary)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct LiveScoreboardSection: View {
    let games: [ESPNLiveGameCard]
    let title: String
    var subtitle: String? = nil
    var help: HelpTopic? = nil
    /// When non-nil, shows filter chips and filters `games` before display.
    var scoreboardFilter: Binding<HomeScoreboardFilter>? = nil
    /// Optional week picker (replaces the section help “i” when provided).
    var seasonWeeks: [CFBSeasonWeek] = []
    var selectedWeek: CFBSeasonWeek? = nil
    var weekMenuTitle: String = "This Week"
    var onSelectWeek: ((CFBSeasonWeek?) -> Void)? = nil
    var showsRefreshSpinner: Bool = false

    @Environment(\.themePalette) private var theme

    private var filteredGames: [ESPNLiveGameCard] {
        guard let scoreboardFilter else { return games }
        return games.filter { $0.matches(scoreboardFilter.wrappedValue) }
    }

    /// My Picks / Group must show the full slate. Broad filters stay capped as a preview.
    private var displayedGames: [ESPNLiveGameCard] {
        HomeScoreboardDisplay.games(filteredGames, filter: scoreboardFilter?.wrappedValue)
    }

    private var usesWeekMenu: Bool {
        onSelectWeek != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PickemsSpacing.sm) {
            if usesWeekMenu {
                scoreboardHeaderWithWeekMenu
            } else {
                PickemsSectionHeader(title: title, subtitle: subtitle, help: help)
            }

            if scoreboardFilter != nil {
                filterBar
            }

            if filteredGames.isEmpty {
                Text(emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .padding(.horizontal)
                    .accessibilityLabel(emptyMessage)
            } else {
                ForEach(displayedGames) { card in
                    LiveGameRow(card: card)
                        .padding(.horizontal)
                }
            }
        }
    }

    private var scoreboardHeaderWithWeekMenu: some View {
        HStack(alignment: .firstTextBaseline, spacing: PickemsSpacing.xs) {
            VStack(alignment: .leading, spacing: PickemsSpacing.xxs) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(PickemsColors.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(PickemsColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if showsRefreshSpinner {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.accent)
                    .accessibilityLabel("Refreshing scores")
            }
            weekMenu
        }
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
    }

    private var weekMenu: some View {
        Menu {
            Button {
                onSelectWeek?(nil)
            } label: {
                if selectedWeek == nil {
                    Label("Current week", systemImage: "checkmark")
                } else {
                    Text("Current week")
                }
            }
            Divider()
            ForEach(seasonWeeks) { week in
                Button {
                    onSelectWeek?(week)
                } label: {
                    let label = "Week \(week.weekNumber) · \(week.dateRangeLabel)"
                    if selectedWeek?.id == week.id {
                        Label(label, systemImage: "checkmark")
                    } else {
                        Text(label)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(weekMenuTitle)
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(PickemsColors.cardBackground)
            .clipShape(Capsule())
        }
        .accessibilityLabel("Select CFB week")
        .accessibilityValue(weekMenuTitle)
        .accessibilityHint("Choose which week’s games to show")
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: PickemsSpacing.xs) {
                ForEach(HomeScoreboardFilter.primaryChips, id: \.self) { filter in
                    filterChip(filter)
                }
                ForEach(ESPNConferenceCatalog.fbs) { conference in
                    filterChip(.conference(id: conference.id))
                }
            }
            .padding(.horizontal)
        }
        .accessibilityLabel("Scoreboard filters")
    }

    private func filterChip(_ filter: HomeScoreboardFilter) -> some View {
        let selected = scoreboardFilter?.wrappedValue == filter
        return Button {
            PickemsHaptics.selection()
            scoreboardFilter?.wrappedValue = filter
        } label: {
            Text(filter.title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected == true ? theme.accent : PickemsColors.cardBackground)
                .foregroundStyle(selected == true ? theme.onAccent : PickemsColors.textPrimary)
                .clipShape(Capsule())
        }
        .accessibilityAddTraits(selected == true ? [.isSelected] : [])
    }

    private var emptyMessage: String {
        guard let filter = scoreboardFilter?.wrappedValue else {
            return "No games this week."
        }
        switch filter {
        case .power4: return "No Power 4 games this week."
        case .top25: return "No Top 25 games this week."
        case .myPicks: return "No Pickems selected yet."
        case .groupSlate: return "No games on your group slate."
        case .conference(let id):
            let name = ESPNConferenceCatalog.conference(id: id)?.shortName ?? "conference"
            return "No \(name) games this week."
        case .all: return "No games this week."
        }
    }
}
