import SwiftUI

struct LiveGameRow: View {
    let card: ESPNLiveGameCard
    @Environment(\.themePalette) private var theme
    @Environment(\.colorScheme) private var hostAppearance
    @Environment(\.playoffContrastMeasurementHidesLabelText) private var hidesLabelTextForContrast

    private var playoffInfo: CFBBowlPlayoff.Info {
        card.playoffInfo()
    }

    private var isPlayoffCompleted: Bool {
        playoffInfo.isPlayoff && card.status == .final
    }

    private var playoffInk: PlayoffChrome.PlayoffInkTokens {
        PlayoffChrome.ink(hostAppearance: hostAppearance)
    }

    private var awayTeamId: String {
        card.awayTeamId ?? ""
    }

    private var homeTeamId: String {
        card.homeTeamId ?? ""
    }

    var body: some View {
        Group {
            if playoffInfo.isPlayoff {
                PlayoffCardChrome(
                    eventNote: playoffInfo.eventNote ?? card.competitionEventNote,
                    isCompleted: isPlayoffCompleted,
                    awayTeamId: awayTeamId,
                    homeTeamId: homeTeamId,
                    winnerTeamId: card.inferredWinnerTeamId
                ) {
                    rowContent
                }
            } else {
                PickemsCard {
                    rowContent
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var rowContent: some View {
        VStack(spacing: PickemsSpacing.sm) {
            HStack(spacing: PickemsSpacing.sm) {
                    teamColumn(
                        teamId: awayTeamId,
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
                        .foregroundStyle(scheduledKickoffColor)
                        .multilineTextAlignment(.center)
                        .accessibilityHidden(true)
                    } else {
                        Text(card.homeClockLine)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(liveClockColor)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.8)
                            .lineLimit(2)
                            .accessibilityHidden(true)
                    }
                    Text(GameKickoffLine.networkLabel(card.broadcastLabel))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(secondaryLabelColor)
                        .multilineTextAlignment(.center)
                        .accessibilityHidden(true)
                    if let spread = card.spreadLabel {
                        if card.isSlateGame {
                            LockedSpreadLabel(
                                lockedText: spread,
                                liveText: card.liveSpreadLabel,
                                isLocked: true,
                                isFinal: card.status == .final,
                                lockedColor: playoffInfo.isPlayoff ? playoffInk.textPrimary.color : PickemsColors.textSecondary,
                                lockedPillColor: playoffInfo.isPlayoff ? playoffInk.pillText.color : nil,
                                pillStrokeOpacity: playoffInfo.isPlayoff ? playoffInk.pillStrokeOpacity : 0.55,
                                keepsSpreadOnOneLine: true
                            )
                            .multilineTextAlignment(.center)
                        } else {
                            Text(spread)
                                .font(.caption2)
                                .foregroundStyle(secondaryLabelColor)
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
                        teamId: homeTeamId,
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

    private var scheduledKickoffColor: Color {
        if hidesLabelTextForContrast { return .clear }
        return playoffInfo.isPlayoff ? playoffInk.textSecondary.color : PickemsColors.textSecondary
    }

    private var secondaryLabelColor: Color {
        if hidesLabelTextForContrast { return .clear }
        return playoffInfo.isPlayoff ? playoffInk.textSecondary.color : PickemsColors.textSecondary
    }

    private var liveClockColor: Color {
        if hidesLabelTextForContrast { return .clear }
        if card.status == .inProgress {
            if playoffInfo.isPlayoff {
                return PlayoffChrome.liveQuarterCaptionColor(
                    awayTeamId: awayTeamId,
                    homeTeamId: homeTeamId,
                    winnerTeamId: card.inferredWinnerTeamId,
                    isFinal: isPlayoffCompleted,
                    hostAppearance: hostAppearance,
                    glassCompleted: isPlayoffCompleted
                )
            }
            return PickemsColors.warning
        }
        if playoffInfo.isPlayoff, isPlayoffCompleted {
            return playoffInk.textPrimary.color
        }
        return playoffInfo.isPlayoff ? playoffInk.textSecondary.color : PickemsColors.textSecondary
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
        if hidesLabelTextForContrast { return .clear }
        switch card.pickResult {
        case .win:
            guard playoffInfo.isPlayoff else { return PickemsColors.success }
            return PlayoffChrome.pickWinRGB(
                awayTeamId: awayTeamId,
                homeTeamId: homeTeamId,
                winnerTeamId: card.inferredWinnerTeamId,
                isFinal: isPlayoffCompleted,
                hostAppearance: hostAppearance,
                glassCompleted: isPlayoffCompleted
            ).color
        case .loss:
            guard playoffInfo.isPlayoff else {
                return GamePickRowPresentation.pickResultTone(.loss).color
            }
            return PlayoffChrome.pickLossRGB(
                awayTeamId: awayTeamId,
                homeTeamId: homeTeamId,
                winnerTeamId: card.inferredWinnerTeamId,
                isFinal: isPlayoffCompleted,
                hostAppearance: hostAppearance,
                glassCompleted: isPlayoffCompleted
            ).color
        case .push:
            return playoffInfo.isPlayoff ? playoffInk.textSecondary.color : PickemsColors.textSecondary
        case .voided:
            guard playoffInfo.isPlayoff else {
                return GamePickRowPresentation.pickResultTone(.voided).color
            }
            return GamePickRowPresentation.voidedStatusLabelColor(
                hostAppearance: hostAppearance,
                onPlayoffGlass: true
            )
        case .pending, .none:
            return playoffInfo.isPlayoff ? playoffInk.textSecondary.color : PickemsColors.warning
        }
    }

    private func teamColumn(
        teamId: String,
        name: String,
        logo: String?,
        rank: Int?,
        score: Int?,
        caption: String
    ) -> some View {
        let inkHidden = hidesLabelTextForContrast
        let captionColor: Color = {
            guard playoffInfo.isPlayoff, !teamId.isEmpty else { return secondaryLabelColor }
            return PlayoffChrome.sideColumnCaptionRGB(
                teamId: teamId,
                awayTeamId: awayTeamId,
                homeTeamId: homeTeamId,
                winnerTeamId: card.inferredWinnerTeamId,
                isFinal: isPlayoffCompleted,
                hostAppearance: hostAppearance,
                glassCompleted: isPlayoffCompleted
            ).color
        }()
        return VStack(spacing: 2) {
            TeamMark(logoURL: logo, abbreviation: name, rank: rank, size: 32)
                .opacity(inkHidden ? 0.001 : 1)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(inkHidden ? .clear : captionColor)
            if let score {
                Text("\(score)")
                    .font(.title3.bold())
                    .foregroundStyle(
                        inkHidden
                            ? .clear
                            : (playoffInfo.isPlayoff
                                ? PlayoffChrome.teamNameInk(hostAppearance: hostAppearance)
                                : PickemsColors.textPrimary)
                    )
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
        .onChange(of: games.map(\.id)) { _, _ in
            reconcileScoreboardFilterIfNeeded()
        }
    }

    private func reconcileScoreboardFilterIfNeeded() {
        guard let scoreboardFilter else { return }
        let next = HomeScoreboardFilter.reconciled(scoreboardFilter.wrappedValue, for: games)
        if next != scoreboardFilter.wrappedValue {
            scoreboardFilter.wrappedValue = next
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
                ForEach(HomeScoreboardFilter.visiblePrimaryChips(for: games), id: \.self) { filter in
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
        case .playoff: return "No playoff games this week."
        case .bowls: return "No bowl games this week."
        case .myPicks: return "No Pickems selected yet."
        case .groupSlate: return "No games on your group slate."
        case .conference(let id):
            let name = ESPNConferenceCatalog.conference(id: id)?.shortName ?? "conference"
            return "No \(name) games this week."
        case .all: return "No games this week."
        }
    }
}

#if DEBUG
enum LiveScoreboardSectionSnapshotRenderer {
    static let width: CGFloat = 390
    static let height: CGFloat = 390

    @MainActor
    static func render(
        games: [ESPNLiveGameCard],
        filter: HomeScoreboardFilter,
        colorScheme: ColorScheme
    ) -> UIImage? {
        let content = LiveScoreboardSection(
            games: games,
            title: "CFB This Week",
            subtitle: filter == .playoff ? "Playoff games this week" : "Bowl games this week",
            scoreboardFilter: .constant(filter)
        )
        .frame(width: width, height: height, alignment: .topLeading)
        .pickemsScreenBackground()
        .environment(\.themePalette, .pickemsDefault)
        .environment(\.colorScheme, colorScheme)
        .preferredColorScheme(colorScheme)

        return ShareCardRenderer.render(
            content,
            proposedSize: ProposedViewSize(width: width, height: height),
            scale: 3,
            colorScheme: colorScheme
        )
    }
}

enum LiveGameRowSnapshotRenderer {
    static let contentWidth: CGFloat = 361
    static let rowPairHeight: CGFloat = 420

    @MainActor
    static func renderPlayoffAndRegularPair(
        playoffCard: ESPNLiveGameCard,
        regularCard: ESPNLiveGameCard,
        colorScheme: ColorScheme
    ) -> UIImage? {
        let content = VStack(alignment: .leading, spacing: PickemsSpacing.md) {
            LiveGameRow(card: playoffCard)
            LiveGameRow(card: regularCard)
        }
        .padding(.horizontal, PickemsSpacing.md)
        .frame(width: contentWidth + PickemsSpacing.md * 2, alignment: .leading)
        .pickemsScreenBackground()
        .environment(\.themePalette, .pickemsDefault)
        .environment(\.colorScheme, colorScheme)
        .preferredColorScheme(colorScheme)

        return ShareCardRenderer.render(
            content,
            proposedSize: ProposedViewSize(
                width: contentWidth + PickemsSpacing.md * 2,
                height: rowPairHeight
            ),
            scale: 3,
            colorScheme: colorScheme
        )
    }

    static let singleRowHeight: CGFloat = 220

    @MainActor
    static func renderRow(
        card: ESPNLiveGameCard,
        colorScheme: ColorScheme
    ) -> UIImage? {
        let content = LiveGameRow(card: card)
            .padding(.horizontal, PickemsSpacing.md)
            .frame(width: contentWidth + PickemsSpacing.md * 2, alignment: .leading)
            .pickemsScreenBackground()
            .environment(\.themePalette, .pickemsDefault)
            .environment(\.colorScheme, colorScheme)
            .preferredColorScheme(colorScheme)

        return ShareCardRenderer.render(
            content,
            proposedSize: ProposedViewSize(
                width: contentWidth + PickemsSpacing.md * 2,
                height: singleRowHeight
            ),
            scale: 3,
            colorScheme: colorScheme
        )
    }
}
#endif