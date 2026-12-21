import SwiftUI

/// Games as rows, members as columns. Cell color tracks live cover vs final result.
struct LeaguePickemsBoard: View {
    let members: [GroupMember]
    let games: [SlateGame]
    let picksByUserId: [String: UserPick]
    var liveCards: [String: ESPNLiveGameCard] = [:]
    var teamRanks: TeamRankLookup = .empty
    var currentUserId: String?
    var allowsExpand: Bool = true
    var isExpandedLayout: Bool = false
    /// Rolling lock: games that have not kicked off yet. Cells show a lock, not a pick.
    var hiddenGameIds: Set<String> = []
    /// Head-to-head: stretch the two pick columns across the remaining width.
    var fillsAvailableWidth: Bool = false
    var pickMode: PickMode = .ats
    /// Screen root presents the fullscreen chart. Nil hides the expand control.
    var onExpand: (() -> Void)? = nil
    var shareGroupId: String? = nil
    var shareLeagueName: String? = nil
    var sharePeriodLabel: String? = nil

    @Environment(\.themePalette) private var theme
    @AppStorage(DensityPicker.leagueChartStorageKey) private var isDense = DensityPicker.leagueChartDefaultsDense

    private var gameColumnWidth: CGFloat {
        switch (isDense, isExpandedLayout) {
        case (true, true): return 140
        case (true, false): return 128
        case (false, true): return 168
        case (false, false): return 152
        }
    }

    private var pickColumnWidth: CGFloat {
        switch (isDense, isExpandedLayout) {
        case (true, true): return 60
        case (true, false): return 52
        case (false, true): return 88
        case (false, false): return 76
        }
    }

    private var headerHeight: CGFloat { isDense ? 32 : 44 }
    private var rowHeight: CGFloat {
        if pickMode.showsSpreads {
            return isDense ? (isExpandedLayout ? 64 : 58) : 88
        }
        return isDense ? (isExpandedLayout ? 48 : 44) : 76
    }

    private var columns: [GroupMember] {
        members.sorted { lhs, rhs in
            let leftOwn = lhs.id == currentUserId
            let rightOwn = rhs.id == currentUserId
            if leftOwn != rightOwn { return leftOwn && !rightOwn }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    private var ownMember: GroupMember? {
        guard let currentUserId else { return nil }
        return columns.first { $0.id == currentUserId }
    }

    private var otherMembers: [GroupMember] {
        columns.filter { $0.id != currentUserId }
    }

    private var allowsShare: Bool {
        shareGroupId != nil
            && shareLeagueName != nil
            && sharePeriodLabel != nil
            && !members.isEmpty
            && !games.isEmpty
    }

    private var chartShareContent: ScreenShareContent? {
        guard let shareGroupId, let shareLeagueName, let sharePeriodLabel else { return nil }
        return ScreenShareContent.makePickemsChart(
            groupId: shareGroupId,
            leagueName: shareLeagueName,
            periodLabel: sharePeriodLabel,
            members: members,
            games: games,
            picksByUserId: picksByUserId,
            hiddenGameIds: hiddenGameIds,
            pickMode: pickMode,
            currentUserId: currentUserId,
            liveCards: liveCards
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            colorKey
            board
            chartFootnote
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chartHeaderPlacement: LeaguePickemsChartHeaderLayout.Placement {
        LeaguePickemsChartHeaderLayout.placement(
            allowsExpand: allowsExpand,
            hasExpandHandler: onExpand != nil,
            allowsShare: allowsShare
        )
    }

    private func expandChartButton(_ expand: @escaping () -> Void) -> some View {
        Button {
            expand()
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accent)
                .padding(8)
                .background(PickemsColors.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(
            minWidth: LeaguePickemsChartHeaderLayout.accessoryHitSize,
            minHeight: LeaguePickemsChartHeaderLayout.accessoryHitSize
        )
        .accessibilityLabel("Expand chart")
        .accessibilityHint("Opens a landscape fullscreen view of the league Pickems chart")
        .leaguePickemsChartHeaderLayoutAnchor(LeaguePickemsChartHeaderLayout.expandAccessibilityId)
    }

    private var colorKey: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text("Color key")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textSecondary)
                Spacer(minLength: 8)
                densityPicker
                if chartHeaderPlacement.shows(.expand), let onExpand {
                    expandChartButton(onExpand)
                }
            }
            .leaguePickemsChartHeaderLayoutAnchor(LeaguePickemsChartHeaderLayout.densityRowAccessibilityId)
            HStack(alignment: .center, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        keyChips
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            keyChip(PickBoardStatus.trailing.label(for: pickMode), fill: PickemsColors.warning, ink: PickemsColors.onWarning)
                            keyChip(PickBoardStatus.covering.label(for: pickMode), fill: PickemsColors.covering, ink: PickemsColors.onCovering)
                            keyChip("Won", fill: PickemsColors.success, ink: PickemsColors.onSuccess)
                        }
                        HStack(spacing: 6) {
                            keyChip("Lost", fill: PickemsColors.lost, ink: PickemsColors.onLost)
                            keyChip("Push", fill: PickemsColors.push, ink: PickemsColors.onPush)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)

                if chartHeaderPlacement.shows(.share) {
                    chartShareButton
                }
            }
            .leaguePickemsChartHeaderLayoutAnchor(LeaguePickemsChartHeaderLayout.colorKeyRowAccessibilityId)
        }
    }

    @ViewBuilder
    private var chartShareButton: some View {
        ShareScreenButton(
            accessibilityLabel: "Share league Pickems chart",
            style: .chartAccessory,
            buildContent: { chartShareContent }
        )
        .leaguePickemsChartHeaderLayoutAnchor(LeaguePickemsChartHeaderLayout.shareAccessibilityId)
    }

    private var densityPicker: some View {
        DensityPicker(
            isDense: $isDense,
            accessibilityLabel: "Chart density",
            hint: "Dense shows more members and games on screen"
        )
    }

    @ViewBuilder
    private var keyChips: some View {
        keyChip(PickBoardStatus.trailing.label(for: pickMode), fill: PickemsColors.warning, ink: PickemsColors.onWarning)
        keyChip(PickBoardStatus.covering.label(for: pickMode), fill: PickemsColors.covering, ink: PickemsColors.onCovering)
        keyChip("Won", fill: PickemsColors.success, ink: PickemsColors.onSuccess)
        keyChip("Lost", fill: PickemsColors.lost, ink: PickemsColors.onLost)
        keyChip("Push", fill: PickemsColors.push, ink: PickemsColors.onPush)
    }

    private func keyChip(_ title: String, fill: Color, ink: Color) -> some View {
        Text(title)
            .font(.caption2.weight(.bold))
            .foregroundStyle(ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(fill)
            .clipShape(Capsule())
            .accessibilityLabel(title)
    }

    private var chartFootnote: some View {
        VStack(alignment: .leading, spacing: 4) {
            if pickMode.showsSpreads {
                Text("* Favored team — the spread applies to this team.")
                Text("Locked is the Pickems line used for scoring. Current / Closing line is Vegas for reference only.")
            } else {
                Text("Pick the outright winner. A tied game is a push.")
            }
        }
        .font(.caption2)
        .foregroundStyle(PickemsColors.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var board: some View {
        Group {
            if fillsAvailableWidth {
                HStack(alignment: .top, spacing: 1) {
                    gameColumn
                    ForEach(columns) { member in
                        memberColumn(member)
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    gameColumn
                    if let you = ownMember {
                        memberColumn(you, showsPinDivider: true)
                    }
                    ScrollView(.horizontal, showsIndicators: true) {
                        VStack(spacing: 0) {
                            memberHeaderRow(otherMembers)
                            ForEach(games) { game in
                                pickRow(for: game, members: otherMembers)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(PickemsColors.hairline, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            ownMember == nil
                ? "League Pickems board. Games as rows, members as columns."
                : "League Pickems board. Games as rows, members as columns. Your picks stay visible while scrolling other members."
        )
    }

    private var gameColumn: some View {
        VStack(spacing: 0) {
            Text("Game")
                .font(.caption.weight(.bold))
                .foregroundStyle(PickemsColors.textSecondary)
                .padding(.horizontal, isDense ? 8 : 10)
                .frame(width: gameColumnWidth, height: headerHeight, alignment: .leading)
                .background(PickemsColors.cardBackground)
            ForEach(games) { game in
                gameLabel(game)
                    .padding(.horizontal, isDense ? 8 : 10)
                    .frame(width: gameColumnWidth, height: rowHeight, alignment: .leading)
                    .background(PickemsColors.cardBackground)
            }
        }
    }

    private func memberColumn(_ member: GroupMember, showsPinDivider: Bool = false) -> some View {
        VStack(spacing: 0) {
            memberHeaderCell(member)
            ForEach(games) { game in
                pickCell(game: game, member: member)
            }
        }
        .overlay(alignment: .trailing) {
            if showsPinDivider {
                Rectangle()
                    .fill(PickemsColors.separator)
                    .frame(width: 1)
                    .accessibilityHidden(true)
            }
        }
    }

    private func memberHeaderRow(_ members: [GroupMember]) -> some View {
        HStack(spacing: 1) {
            ForEach(members) { member in
                memberHeaderCell(member)
            }
        }
    }

    private func memberHeaderCell(_ member: GroupMember) -> some View {
        LeagueMemberProfileLink(userId: member.id) {
            Text(columnTitle(for: member))
                .font((isDense ? Font.caption2 : Font.caption).weight(.bold))
                .foregroundStyle(PickemsColors.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: fillsAvailableWidth ? nil : pickColumnWidth, height: headerHeight)
        .frame(maxWidth: fillsAvailableWidth ? .infinity : nil)
        .background(PickemsColors.cardBackground)
        .accessibilityLabel(member.displayName)
    }

    private func pickRow(for game: SlateGame, members: [GroupMember]) -> some View {
        HStack(spacing: 1) {
            ForEach(members) { member in
                pickCell(game: game, member: member)
            }
        }
    }

    private func gameLabel(_ game: SlateGame) -> some View {
        let live = liveCards[game.espnEventId]
        let status = live?.status ?? game.status
        let awayRank = live?.awayCuratedRank ?? teamRanks.rank(for: game.awayTeamId)
        let homeRank = live?.homeCuratedRank ?? teamRanks.rank(for: game.homeTeamId)
        let matchup = TeamDisplay.matchupLabel(
            awayAbbreviation: game.awayTeamAbbreviation,
            awayRank: awayRank,
            homeAbbreviation: game.homeTeamAbbreviation,
            homeRank: homeRank,
            separator: game.matchupSeparator,
            favoredSide: pickMode.showsSpreads ? game.favoredSide : nil
        )
        let statusLine = gameStatusLine(
            game: game,
            live: live,
            status: status,
            compactFinal: isDense
        )
        // `.contain` so VoiceOver can reach LockedSpreadLabel's "Line info" button.
        // Matchup Text carries matchup + favored + status; the spread chip keeps its own children.
        let summary = gameAccessibilityLabel(
            game: game,
            matchup: matchup,
            live: live,
            status: status
        )
        return VStack(alignment: .leading, spacing: isDense ? 1 : 2) {
            Text(matchup)
                .font((isDense ? Font.caption2 : Font.caption).weight(.semibold))
                .foregroundStyle(PickemsColors.textPrimary)
                .lineLimit(isDense ? 1 : 2)
                .minimumScaleFactor(0.7)
                .accessibilityLabel(summary)
            if pickMode.showsSpreads {
                LockedSpreadLabel(
                    lockedText: game.favoriteSpreadDisplay,
                    liveText: live?.liveSpreadLabel,
                    isLocked: true,
                    isFinal: status == .final,
                    font: (isDense ? Font.caption2 : Font.caption).weight(.semibold)
                )
                .lineLimit(isDense ? 3 : 4)
                .minimumScaleFactor(0.75)
                Text(statusLine)
                    .font(.caption2)
                    .foregroundStyle(status == .inProgress ? PickemsColors.warning : PickemsColors.textSecondary)
                    .lineLimit(1)
                    .accessibilityHidden(true)
            } else {
                Text(statusLine)
                    .font(.caption2)
                    .foregroundStyle(status == .inProgress ? PickemsColors.warning : PickemsColors.textSecondary)
                    .lineLimit(1)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func gameAccessibilityLabel(
        game: SlateGame,
        matchup: String,
        live: ESPNLiveGameCard?,
        status: SlateGame.GameStatus
    ) -> String {
        var parts = [matchup]
        if pickMode.showsSpreads, let side = game.favoredSide {
            let name = side == .home ? game.homeTeamAbbreviation : game.awayTeamAbbreviation
            parts.append("\(name) is favored — the spread applies to this team")
        }
        // Spread line copy comes from LockedSpreadLabel so its "Line info" button stays reachable.
        parts.append(
            gameStatusLine(game: game, live: live, status: status, compactKickoff: false)
        )
        return parts.joined(separator: ". ")
    }

    private func gameStatusLine(
        game: SlateGame,
        live: ESPNLiveGameCard?,
        status: SlateGame.GameStatus,
        compactKickoff: Bool = true,
        compactFinal: Bool = false
    ) -> String {
        switch status {
        case .inProgress:
            if let detail = live?.statusDetail, !detail.isEmpty {
                return detail
            }
            if let away = live?.awayScore ?? game.awayScore,
               let home = live?.homeScore ?? game.homeScore {
                return "Live \(away)–\(home)"
            }
            return "Live"
        case .final:
            if let away = live?.awayScore ?? game.awayScore,
               let home = live?.homeScore ?? game.homeScore {
                return compactFinal ? "F \(away)–\(home)" : "Final \(away)–\(home)"
            }
            return compactFinal ? "F" : "Final"
        case .scheduled:
            return GameKickoffLine.make(
                kickoff: game.kickoff,
                broadcastLabel: game.broadcastLabel,
                dateStyle: compactKickoff ? .compactMonthDay : .abbreviated
            )
        case .voided:
            return SlateGame.GameStatus.voidedDisplayTitle
        }
    }

    @ViewBuilder
    private func pickCell(game: SlateGame, member: GroupMember) -> some View {
        if hiddenGameIds.contains(game.id) {
            Image(systemName: "lock.fill")
                .font((isDense ? Font.caption2 : Font.caption).weight(.bold))
                .foregroundStyle(PickemsColors.textSecondary)
                .frame(width: fillsAvailableWidth ? nil : pickColumnWidth, height: rowHeight)
                .frame(maxWidth: fillsAvailableWidth ? .infinity : nil)
                .background(PickemsColors.cardBackground)
                .accessibilityLabel("\(member.displayName) pick hidden until kickoff")
        } else {
            let pickedId = picksByUserId[member.id]?.picks[game.id]
            let live = liveCards[game.espnEventId]
            let status = ScoringEngine.pickBoardStatus(
                pickedTeamId: pickedId,
                game: game,
                homeScore: live?.homeScore ?? game.homeScore,
                awayScore: live?.awayScore ?? game.awayScore,
                status: live?.status ?? game.status,
                pickMode: pickMode
            )
            let label = pickAbbreviation(game: game, pickedTeamId: pickedId)
            Text(label)
                .font((isDense ? Font.caption2 : Font.caption).weight(.bold))
                .foregroundStyle(status.foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: fillsAvailableWidth ? nil : pickColumnWidth, height: rowHeight)
                .frame(maxWidth: fillsAvailableWidth ? .infinity : nil)
                .background(status.fill)
                .accessibilityLabel(
                    "\(member.displayName) picked \(label == "—" ? "nothing" : label), \(status.label(for: pickMode))"
                )
        }
    }

    private func pickAbbreviation(game: SlateGame, pickedTeamId: String?) -> String {
        guard let pickedTeamId, !pickedTeamId.isEmpty else { return "—" }
        if pickedTeamId == game.homeTeamId { return game.homeTeamAbbreviation }
        if pickedTeamId == game.awayTeamId { return game.awayTeamAbbreviation }
        return "PICK"
    }

    private func columnTitle(for member: GroupMember) -> String {
        if member.id == currentUserId { return "You" }
        let parts = member.displayName.split(separator: " ")
        if let first = parts.first { return String(first) }
        return member.displayName
    }
}

/// Landscape fullscreen chart. Portrait lock is restored on dismiss.
struct LeaguePickemsExpandedBoard: View {
    let members: [GroupMember]
    let games: [SlateGame]
    let picksByUserId: [String: UserPick]
    var liveCards: [String: ESPNLiveGameCard] = [:]
    var teamRanks: TeamRankLookup = .empty
    var currentUserId: String?
    var hiddenGameIds: Set<String> = []
    var fillsAvailableWidth: Bool = false
    var pickMode: PickMode = .ats
    var shareGroupId: String? = nil
    var shareLeagueName: String? = nil
    var sharePeriodLabel: String? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LeaguePickemsBoard(
                    members: members,
                    games: games,
                    picksByUserId: picksByUserId,
                    liveCards: liveCards,
                    teamRanks: teamRanks,
                    currentUserId: currentUserId,
                    allowsExpand: false,
                    isExpandedLayout: true,
                    hiddenGameIds: hiddenGameIds,
                    fillsAvailableWidth: fillsAvailableWidth,
                    pickMode: pickMode,
                    shareGroupId: shareGroupId,
                    shareLeagueName: shareLeagueName,
                    sharePeriodLabel: sharePeriodLabel
                )
                .padding()
            }
            .pickemsScreenBackground()
            .navigationTitle("League Pickems")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .statusBarHidden(true)
        .onAppear { InterfaceOrientationLock.set(.landscape) }
        .onDisappear { InterfaceOrientationLock.set(.portrait) }
    }
}

private extension PickBoardStatus {
    var fill: Color {
        switch self {
        case .covering: return PickemsColors.covering
        case .trailing: return PickemsColors.warning
        case .won: return PickemsColors.success
        case .lost: return PickemsColors.lost
        case .push: return PickemsColors.push
        case .none, .pending: return PickemsColors.cardBackground
        }
    }

    var foreground: Color {
        switch self {
        case .covering: return PickemsColors.onCovering
        case .trailing: return PickemsColors.onWarning
        case .won: return PickemsColors.onSuccess
        case .lost: return PickemsColors.onLost
        case .push: return PickemsColors.onPush
        case .none, .pending: return PickemsColors.textPrimary
        }
    }
}
