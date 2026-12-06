import SwiftUI

struct GroupsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.themePalette) private var theme
    @State private var manageExpanded = false
    @State private var showLeaveConfirm = false
    @State private var leagueActionError: String?
    @State private var isRefreshing = false
    /// Lives on the tab, not `LeaderboardView`. Week snapshots replace `currentWeek`
    /// and can drop the leaderboard for a frame; `@State` there would snap back to This Week.
    @State private var leaderboardManual = LeaderboardScope.ManualChoice()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if appState.groupService.groups.isEmpty {
                        EmptyStateView(
                            icon: "trophy.fill",
                            title: "No Leagues Yet",
                            message: "Join or create a league to start competing.",
                            help: PickemsHelp.groupsOverview
                        )
                    } else {
                        groupPicker

                        if let groupId = appState.groupService.selectedGroup?.id {
                            selectedLeagueContent(groupId)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .pickemsScreenBackground()
            .navigationTitle("Leagues")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                LeagueSearchJoinToolbarItem { appState.present($0) }
                AlertCenterToolbarItem(unreadCount: appState.alertCenterService.unreadCount) {
                    appState.present(.alertCenter)
                }
            }
            .pickemsRefreshable(isRefreshing: $isRefreshing) {
                await appState.refreshLeagueData()
            }
            .task(id: appState.groupService.selectedGroup?.id) {
                await appState.syncSelectedWeek()
            }
            .alert("Leave this league?", isPresented: $showLeaveConfirm) {
                Button("Leave League", role: .destructive) { leaveSelectedLeague() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You’ll lose access until you rejoin with the invite code.")
            }
            .onChange(of: appState.pendingCommissionerSettings) { _, pending in
                presentPendingCommissionerSettings(pending)
            }
            .onChange(of: appState.requestedLeaderboardThisWeek) { _, _ in
                applyRequestedLeaderboardScope()
            }
            .onChange(of: appState.groupService.selectedGroup?.id) { (previous: String?, next: String?) in
                adoptLeaderboardLeagueChange(from: previous, to: next)
                applyRequestedLeaderboardScope()
            }
            .onAppear {
                presentPendingCommissionerSettings(appState.pendingCommissionerSettings)
                applyRequestedLeaderboardScope()
            }
        }
    }

    /// Derived so the first paint, a league chip, and a week-status change all
    /// use `defaultScope` unless the member already moved the picker on this league.
    private var leaderboardScope: LeaderboardScope.Scope {
        LeaderboardScope.resolvedScope(
            week: appState.groupService.currentWeek,
            leagueId: appState.groupService.selectedGroup?.id,
            manual: leaderboardManual
        )
    }

    private var leaderboardScopeBinding: Binding<LeaderboardScope.Scope> {
        Binding(
            get: { leaderboardScope },
            set: { (newScope: LeaderboardScope.Scope) in
                recordManualLeaderboardScope(newScope)
            }
        )
    }

    /// Branch identity is the league id. `if let group = selectedGroup` rebuilt
    /// this stack on every snapshot and popped Chat.
    @ViewBuilder
    private func selectedLeagueContent(_ groupId: String) -> some View {
        if let group = appState.groupService.selectedGroup, group.id == groupId {
            leagueDetails(group)
        }
    }

    @ViewBuilder
    private func leagueDetails(_ group: PickemGroup) -> some View {
        totalsHero(group)

        // Week progress sits under the summary, above the standings list.
        thisWeekCard(group)

        LeaderboardView(scope: leaderboardScopeBinding)

        primaryActions(group)

        manageSection(group)

        DynastySectionView()
            .padding(.horizontal)

        SocialShareCard(
            group: group,
            standings: appState.groupService.standings,
            includeInviteCode: group.canShareInvite(
                asCommissioner: appState.isCommissioner
            )
        )
        .padding(.horizontal)
    }

    private func recordManualLeaderboardScope(_ newScope: LeaderboardScope.Scope) {
        guard newScope != leaderboardScope else { return }
        leaderboardManual = LeaderboardScope.ManualChoice(
            leagueId: appState.groupService.selectedGroup?.id,
            scope: newScope
        )
    }

    private func adoptLeaderboardLeagueChange(from previous: String?, to next: String?) {
        leaderboardManual = LeaderboardScope.ManualChoice.afterLeagueChange(
            from: previous,
            to: next,
            current: leaderboardManual
        )
    }

    /// Lead-alert tap. Applied after a league change so the cleared choice does not win.
    private func applyRequestedLeaderboardScope() {
        guard appState.requestedLeaderboardThisWeek,
              let groupId = appState.groupService.selectedGroup?.id,
              groupId == appState.requestedLeaderboardGroupId else { return }
        leaderboardManual = NotificationLaunch.leaderboardChoice(leagueId: groupId)
        appState.requestedLeaderboardThisWeek = false
    }

    private func presentPendingCommissionerSettings(_ pending: Bool) {
        guard pending else { return }
        if appState.canOperateWeek, appState.groupService.selectedGroup != nil {
            appState.present(.commissionerSettings)
        } else {
            appState.pendingDeadlineEditor = nil
        }
        appState.pendingCommissionerSettings = false
    }

    private func leaveSelectedLeague() {
        guard let group = appState.groupService.selectedGroup,
              let userId = appState.authService.currentUser?.id else { return }
        leagueActionError = nil
        Task {
            do {
                try await appState.groupService.leaveGroup(groupId: group.id, userId: userId)
                PickemsHaptics.success()
            } catch {
                leagueActionError = UserFacingError.message(for: error, context: .write)
                    ?? error.localizedDescription
                PickemsHaptics.warning()
            }
        }
    }

    // MARK: - Context bar

    private var leaguesOverviewHelp: HelpTopic {
        let rules = appState.groupService.selectedGroup?.rules ?? .default
        return BowlSeasonLeagueExperience.groupsOverview(rules: rules)
    }

    private var groupPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            PickemsSectionHeader(title: "Your Leagues", help: leaguesOverviewHelp)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(appState.groupService.groups) { group in
                        GroupChip(
                            name: group.name,
                            isSelected: appState.groupService.selectedGroup?.id == group.id
                        ) {
                            PickemsHaptics.selection()
                            appState.groupService.selectGroup(group)
                            Task { await appState.syncSelectedWeek() }
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    // MARK: - Totals hero

    private var heroRankCopy: LeagueHeroRankCopy.Display? {
        guard let userId = appState.currentUserId else { return nil }
        let weeklyBoard = appState.rankedStandings(weekly: true)
        let seasonBoard = appState.rankedStandings(weekly: false)
        let weeklyEntry = weeklyBoard.first { $0.id == userId }
        let seasonEntry = seasonBoard.first { $0.id == userId }
        let seasonLabel = appState.groupService.selectedGroup?.rules.isBowlSeasonOnly == true
            ? BowlSeasonLeagueExperience.seasonColumnTitle
            : "Season"
        return LeagueHeroRankCopy.summary(
            weekly: weeklyEntry.map { heroMember($0, weeklyScope: true) },
            weeklyBoard: weeklyBoard.map { heroMember($0, weeklyScope: true) },
            season: seasonEntry.map { heroMember($0, weeklyScope: false) },
            seasonBoard: seasonBoard.map { heroMember($0, weeklyScope: false) },
            seasonScopeLabel: seasonLabel
        )
    }

    private func heroMember(_ entry: StandingEntry, weeklyScope: Bool) -> LeagueHeroRankCopy.Member {
        LeagueHeroRankCopy.member(
            id: entry.id,
            weeklyWins: entry.weeklyWins,
            weeklyLosses: entry.weeklyLosses,
            seasonWins: entry.seasonWins,
            seasonLosses: entry.seasonLosses,
            rank: entry.rank,
            isTied: entry.isTied,
            weeklyScope: weeklyScope
        )
    }

    private func totalsHero(_ group: PickemGroup) -> some View {
        PickemsCard {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.name)
                        .font(.title2.bold())
                        .foregroundStyle(PickemsColors.textPrimary)
                    Text(heroSubtitle(for: group))
                        .font(.subheadline)
                        .foregroundStyle(PickemsColors.textSecondary)
                }

                if let copy = heroRankCopy {
                    VStack(spacing: 14) {
                        HStack(alignment: .top, spacing: 0) {
                            totalsStat(value: copy.weeklyRecord.value, label: copy.weeklyRecord.label)
                            totalsDivider
                            totalsStat(
                                value: copy.weeklyRank.value,
                                label: copy.weeklyRank.label,
                                emphasize: true
                            )
                        }
                        HStack(alignment: .top, spacing: 0) {
                            totalsStat(value: copy.seasonRecord.value, label: copy.seasonRecord.label)
                            totalsDivider
                            totalsStat(
                                value: copy.seasonRank.value,
                                label: copy.seasonRank.label,
                                emphasize: true
                            )
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(copy.accessibilityLabel)
                } else {
                    Text("Standings appear after games are scored.")
                        .font(.subheadline)
                        .foregroundStyle(PickemsColors.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal)
    }

    /// Members + week/slate context only — invite code lives on Invite/Share.
    private func heroSubtitle(for group: PickemGroup) -> String {
        var parts = ["\(group.memberCount) members"]
        if let week = appState.groupService.currentWeek {
            let weekPart = BowlSeasonLeagueExperience.heroSubtitleWeekFragment(
                week: week,
                rules: group.rules
            )
            parts.append(weekPart)
            switch week.status {
            case .selection:
                parts.append(week.selectionMode.displayName)
            case .picking:
                parts.append("Pickems open")
            case .locked:
                parts.append("Pickems locked")
            case .scored:
                parts.append("Scored")
            }
        }
        return parts.joined(separator: " · ")
    }

    private func totalsStat(value: String, label: String, emphasize: Bool = false) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(emphasize ? PickemsTypography.rank : .title3.bold())
                .foregroundStyle(emphasize ? theme.accent : PickemsColors.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(PickemsColors.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var totalsDivider: some View {
        Rectangle()
            .fill(PickemsColors.hairline)
            .frame(width: 1, height: 36)
    }

    // MARK: - This Week (pre-kickoff)

    @ViewBuilder
    private func thisWeekCard(_ group: PickemGroup) -> some View {
        if let week = appState.groupService.currentWeek,
           week.status == .selection || week.status == .picking {
            // Prefer live slate/nomination listeners over the week-doc counter.
            let uniqueGames = Set(
                appState.pickService.nominations.map(\.espnEventId)
                    + appState.pickService.slateGames.map(\.espnEventId)
            ).count
            let liveSlateCount = max(
                uniqueGames,
                appState.pickService.slateGames.count,
                week.nominationCount
            )
            let perMember = max(
                week.selectionsPerMember > 0 ? week.selectionsPerMember : group.rules.selectionsPerMember,
                1
            )
            let memberCount = max(group.memberCount, 1)
            let targetSlate = appState.picksViewModel.effectiveWeekSlateSize(
                week: week,
                rules: group.rules,
                memberCount: memberCount
            )
            let scaledPerMember = ShortSlateCap.scaledSelectionsPerMember(
                selectionsPerMember: perMember,
                cappedSlate: targetSlate,
                memberCount: memberCount
            )
            let membersDone = appState.groupService.members.filter { member in
                appState.pickService.nominations.filter { $0.submittedBy == member.id }.count >= scaledPerMember
            }.count
            let statusCaption: String = {
                if week.status == .selection {
                    if group.rules.selectionMode == .member {
                        return "\(membersDone) of \(group.memberCount) done making Selections"
                    }
                    return "\(liveSlateCount)/\(targetSlate) slate"
                }
                let slateTotal = max(appState.pickService.slateGames.count, 1)
                let submittedCount = appState.groupService.members.filter { member in
                    if let sub = appState.pickService.submissions.first(where: { $0.userId == member.id }) {
                        if sub.isLocked { return true }
                        if sub.pickCount >= slateTotal { return true }
                    }
                    if let pick = appState.pickService.userPick, pick.userId == member.id {
                        if pick.isLocked { return true }
                        if pick.picks.count >= slateTotal { return true }
                    }
                    return false
                }.count
                return "\(submittedCount) of \(group.memberCount) submitted"
            }()

            PickemsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("This Week")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PickemsColors.textSecondary)
                        .accessibilityAddTraits(.isHeader)

                    Text(week.displayLabel)
                        .font(.headline)
                        .foregroundStyle(PickemsColors.textPrimary)

                    HStack(spacing: 16) {
                        if week.status == .selection, group.rules.selectionMode == .member {
                            Label(
                                "\(uniqueGames)/\(targetSlate) games",
                                systemImage: "american.football.fill"
                            )
                        } else if week.status == .selection {
                            Label(
                                "\(liveSlateCount)/\(targetSlate) slate",
                                systemImage: "american.football.fill"
                            )
                        } else {
                            Label(
                                "\(liveSlateCount) on slate",
                                systemImage: "american.football.fill"
                            )
                        }
                        Label(
                            statusCaption,
                            systemImage: "checkmark.circle"
                        )
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(PickemsColors.textSecondary)

                    if week.status == .selection,
                       let pickAllTitle = appState.picksViewModel.pickAllEligibleButtonTitle(
                           week: week,
                           appState: appState
                       ),
                       appState.canOperateWeek {
                        SecondaryButton(pickAllTitle, icon: "forward.fill") {
                            Task {
                                do {
                                    try await appState.picksViewModel.skipSelectionsPickAllEligible(
                                        appState: appState
                                    )
                                    await appState.refreshLeagueData()
                                } catch {
                                    appState.pickService.errorMessage = error.localizedDescription
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Primary actions

    private func primaryActions(_ group: PickemGroup) -> some View {
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

        return VStack(spacing: 12) {
            leaguePickemsEntry

            LazyVGrid(columns: columns, spacing: 12) {
                NavigationLink {
                    WeekRecapView()
                } label: {
                    gridActionLabel("Week Recap", systemImage: "text.quote")
                }
                .buttonStyle(.plain)
                .accessibilityHint("View this week's recap, awards, and share")

                NavigationLink {
                    MemberListView()
                } label: {
                    gridActionLabel("Members", systemImage: "person.3")
                }
                .buttonStyle(.plain)
                .accessibilityHint("View league members and season records")

                GroupChatEntryButton(groupId: group.id)

                NavigationLink {
                    RivalryView()
                } label: {
                    gridActionLabel("Rivalry", systemImage: "person.2.fill")
                }
                .buttonStyle(.plain)
                .accessibilityHint("Compare your record head-to-head with another member")
            }

            if group.canShareInvite(asCommissioner: appState.isCommissioner) {
                InviteShareButton(group: group)
                    .accessibilityHint("Share your invite code with friends")
            } else {
                CommissionerOnlyInviteNotice(
                    commissionerName: appState.groupService.members
                        .first { $0.id == group.commissionerId }?.displayName
                )
            }
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private var leaguePickemsEntry: some View {
        if let week = appState.groupService.currentWeek,
           WeekTransition.pickemsShouldShowLeagueBoard(week) {
            NavigationLink {
                LeaguePickemsEntryView()
            } label: {
                leaguePickemsCard(
                    subtitle: appState.selectedPickMode.leagueChartSubtitle,
                    showsChevron: true
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View League Pickems")
            .accessibilityHint("View this week's league Pickems chart")
        } else {
            leaguePickemsCountdownCard
        }
    }

    private func leaguePickemsCard(subtitle: String, showsChevron: Bool) -> some View {
        PickemsCard {
            HStack(spacing: 12) {
                Image(systemName: "person.3")
                    .font(.title3)
                    .foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("View League Pickems")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(PickemsColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PickemsColors.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var leaguePickemsCountdownCard: some View {
        let week = appState.groupService.currentWeek
        return PickemsCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "person.3")
                        .font(.title3)
                        .foregroundStyle(theme.accent)
                        .accessibilityHidden(true)
                    Text("View League Pickems")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    Spacer(minLength: 0)
                }

                if let deadline = week?.pickDeadline {
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(PickDeadlineCalculator.countdownLabel(to: deadline))
                                .font(.title3.weight(.semibold).monospacedDigit())
                                .foregroundStyle(PickemsColors.textPrimary)
                            Text(week?.isRollingLock == true
                                ? "First lock \(PickDeadlineCalculator.lockTimeLabel(for: deadline))"
                                : "Locks \(PickDeadlineCalculator.lockTimeLabel(for: deadline))")
                                .font(.caption)
                                .foregroundStyle(PickemsColors.textSecondary)
                        }
                    }
                } else if week?.status == .selection {
                    Text(week?.isRollingLock == true
                        ? "Games lock at each kickoff. Everyone's picks show here as each game starts."
                        : "Pickems lock after the slate is set. Everyone's picks show here after lock.")
                        .font(.caption)
                        .foregroundStyle(PickemsColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Everyone's Pickems show here after they lock.")
                        .font(.caption)
                        .foregroundStyle(PickemsColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("View League Pickems")
        .accessibilityHint("Countdown until Pickems lock. The league chart opens after lock.")
    }

    private func gridActionLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(PickemsColors.cardBackground)
            .foregroundStyle(theme.accent)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(PickemsColors.hairlineSubtle, lineWidth: 1)
            )
    }

    // MARK: - Manage / secondary

    private func manageSection(_ group: PickemGroup) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    manageExpanded.toggle()
                }
            } label: {
                HStack {
                    Label("Manage", systemImage: "ellipsis.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PickemsColors.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PickemsColors.textSecondary)
                        .rotationEffect(.degrees(manageExpanded ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(PickemsColors.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(PickemsColors.hairlineSubtle, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint(manageExpanded ? "Hide league tools" : "Show league tools and settings")
            .accessibilityAddTraits(.isButton)

            if manageExpanded {
                VStack(spacing: 8) {
                    if appState.isCommissioner {
                        manageRow(
                            title: "Commissioner Settings",
                            systemImage: "gearshape.fill",
                            hint: "Configure slate rules, deadlines, and tie-breakers"
                        ) {
                            appState.present(.commissionerSettings)
                        }
                    } else if appState.canOperateWeek {
                        manageRow(
                            title: "Week Operations",
                            systemImage: "calendar.badge.clock",
                            hint: "Set deadlines, open the week, and handle the slate"
                        ) {
                            appState.present(.commissionerSettings)
                        }
                    }

                    manageNavRow(
                        title: "Discover Public Leagues",
                        systemImage: "globe",
                        hint: "Browse public leagues you can join"
                    ) {
                        DiscoverLeaguesView()
                    }

                    manageRow(
                        title: "Join League",
                        systemImage: "person.badge.plus",
                        hint: "Enter an invite code for a different league"
                    ) {
                        appState.present(LeagueSearchJoin.sheet)
                    }

                    manageRow(
                        title: "Create League",
                        systemImage: "plus.circle",
                        hint: "Start a brand new league you commission"
                    ) {
                        appState.present(.createLeague)
                    }

                    if group.canShareInvite(asCommissioner: appState.isCommissioner) {
                        ShareAppButton(leagueName: group.name, label: "Invite via X")
                    }

                    if !appState.isCommissioner {
                        manageRow(
                            title: "Leave League",
                            systemImage: "rectangle.portrait.and.arrow.right",
                            hint: "Leave this league; you can rejoin with the invite code"
                        ) {
                            showLeaveConfirm = true
                        }
                    }

                    if let leagueActionError {
                        Text(leagueActionError)
                            .font(.caption)
                            .foregroundStyle(PickemsColors.warning)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                }
                .padding(.top, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal)
    }

    private func manageRow(
        title: String,
        systemImage: String,
        hint: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(PickemsColors.cardBackground)
                .foregroundStyle(theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
    }

    private func manageNavRow<Destination: View>(
        title: String,
        systemImage: String,
        hint: String,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(PickemsColors.cardBackground)
                .foregroundStyle(theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
    }
}

struct GroupChip: View {
    @Environment(\.themePalette) private var theme
    let name: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(isSelected ? theme.accent : PickemsColors.cardBackground)
                .foregroundStyle(isSelected ? theme.onAccent : PickemsColors.textPrimary)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isSelected ? Color.clear : PickemsColors.hairline,
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint("Switch to this league")
    }
}

private struct LeaderboardScopePicker: View {
    @Environment(AppState.self) private var appState
    @Binding var scope: LeaderboardScope.Scope

    private var showsBowl: Bool {
        guard let rules = appState.groupService.selectedGroup?.rules else { return false }
        return LeaderboardScope.showsBowlScope(rules: rules)
    }

    private var seasonPickerTitle: String {
        if appState.groupService.selectedGroup?.rules.isBowlSeasonOnly == true {
            return BowlSeasonLeagueExperience.seasonStandingsPickerTitle
        }
        return "Season"
    }

    var body: some View {
        Picker("Standings", selection: $scope) {
            Text("This Week").tag(LeaderboardScope.Scope.thisWeek)
            Text(seasonPickerTitle).tag(LeaderboardScope.Scope.season)
            if showsBowl {
                Text(CFBBowlSeason.userFacingBowlWeekName).tag(LeaderboardScope.Scope.bowl)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Standings period")
    }
}

struct LeaderboardView: View {
    static let previewLimit = 10

    @Environment(AppState.self) private var appState
    @Environment(\.themePalette) private var theme
    @Binding var scope: LeaderboardScope.Scope

    private var showWeekly: Bool { scope.showsWeeklyRecord }
    private var showBowl: Bool { scope.showsBowlRecord }

    private var allEntries: [StandingEntry] {
        appState.rankedStandings(scope: scope)
    }

    private var previewEntries: [StandingEntry] {
        Array(allEntries.prefix(Self.previewLimit))
    }

    private var rosterCount: Int {
        if let count = appState.groupService.selectedGroup?.memberCount, count > 0 {
            return count
        }
        return max(allEntries.count, appState.groupService.members.count)
    }

    private var showsFullRanking: Bool {
        rosterCount > Self.previewLimit
    }

    private var leaderWins: Int? {
        guard let first = allEntries.first(where: { $0.rank == 1 }) ?? allEntries.first else {
            return nil
        }
        if showWeekly { return first.weeklyWins }
        if showBowl { return first.seasonWins }
        return first.seasonWins
    }

    private var standingsSubtitle: String {
        let rules = appState.groupService.selectedGroup?.rules ?? .default
        if showWeekly {
            return "This week's Pickem record"
        }
        return BowlSeasonLeagueExperience.seasonStandingsSubtitle(
            rules: rules,
            showBowlSegment: showBowl
        )
    }

    var body: some View {
        Group {
            if showBowl {
                bowlLeaderboardStack
            } else {
                defaultLeaderboardStack
            }
        }
        .task(id: appState.groupService.currentWeek?.id) {
            await loadWeekPicks()
        }
    }

    /// Bowl Bonanza only — tighter picker-to-rows gap and zero-spacing row stack.
    private var bowlLeaderboardStack: some View {
        VStack(alignment: .leading, spacing: 0) {
            leaderboardHeader
            LeaderboardScopePicker(scope: $scope)
                .padding(.horizontal)
                .padding(.top, PickemsSpacing.sm)
            if showsFullRanking {
                fullRankingLink
                    .padding(.top, PickemsSpacing.sm)
            }
            bowlStandingsBody
                .padding(.top, PickemsSpacing.xs)
        }
    }

    /// This Week / Season — unchanged from main.
    private var defaultLeaderboardStack: some View {
        VStack(alignment: .leading, spacing: 12) {
            leaderboardHeader
            LeaderboardScopePicker(scope: $scope)
                .padding(.horizontal)
            if showsFullRanking {
                fullRankingLink
            }
            defaultStandingsBody
        }
    }

    private var leaderboardHeader: some View {
        PickemsSectionHeader(
            title: "Leaderboard",
            subtitle: standingsSubtitle
        ) {
            leaderboardTrailingControls
        }
    }

    @ViewBuilder
    private var leaderboardTrailingControls: some View {
        HStack(spacing: 8) {
            seasonLedgerCapsule
                .opacity(showBowl ? 0 : 1)
                .allowsHitTesting(!showBowl)
                .accessibilityHidden(showBowl)
            if !allEntries.isEmpty,
               let group = appState.groupService.selectedGroup {
                ShareScreenButton(
                    accessibilityLabel: "Share leaderboard",
                    style: .headerAccessory,
                    buildContent: {
                        ScreenShareContent.makeLeaderboard(
                            groupId: group.id,
                            leagueName: group.name,
                            scope: scope,
                            entries: allEntries,
                            viewerId: appState.currentUserId,
                            leaderWins: leaderWins
                        )
                    }
                )
            }
        }
    }

    @ViewBuilder
    private var seasonLedgerCapsule: some View {
        if appState.groupService.selectedGroup != nil {
            NavigationLink {
                SeasonLedgerView()
            } label: {
                Label("Season Ledger", systemImage: "tablecells")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.accent)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Open season ledger")
        }
    }

    @ViewBuilder
    private var defaultStandingsBody: some View {
        if allEntries.isEmpty {
            leaderboardEmptyState
        } else {
            defaultStandingsRows
        }
    }

    @ViewBuilder
    private var bowlStandingsBody: some View {
        if allEntries.isEmpty {
            leaderboardEmptyState
        } else {
            LeaderboardStandingsList(
                entries: previewEntries,
                showWeekly: showWeekly,
                showBowl: showBowl,
                leaderWins: leaderWins
            )
        }
    }

    private var leaderboardEmptyState: some View {
        EmptyStateView(
            icon: "chart.bar.fill",
            title: "No Standings Yet",
            message: "Invite members to see an interim ranking by join order.",
            help: PickemsHelp.leaderboard(for: appState.selectedPickMode)
        )
    }

    private var defaultStandingsRows: some View {
        ForEach(previewEntries) { (entry: StandingEntry) in
            LeaderboardStandingRow(
                entry: entry,
                showWeekly: showWeekly,
                showBowl: showBowl,
                isCommissioner: entry.id == appState.groupService.selectedGroup?.commissionerId,
                coordinatorRole: appState.groupService.selectedGroup?.coordinatorRole(for: entry.id),
                canCompare: entry.id != appState.currentUserId,
                leaderWins: leaderWins
            )
        }
    }

    private func loadWeekPicks() async {
        guard let group = appState.groupService.selectedGroup,
              let week = appState.groupService.currentWeek else { return }
        await appState.pickService.loadAllPicks(groupId: group.id, weekId: week.id)
    }

    private var fullRankingLink: some View {
        NavigationLink {
            FullLeaderboardView(scope: $scope)
        } label: {
            fullRankingLabel
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
        .accessibilityLabel("View full ranking")
        .accessibilityHint("See every member in this league")
        .accessibilityValue("\(rosterCount) members")
    }

    private var fullRankingLabel: some View {
        PickemsCard {
            HStack(spacing: 12) {
                Image(systemName: "list.number")
                    .font(.title3)
                    .foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Full ranking")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    Text("All \(rosterCount) members")
                        .font(.caption)
                        .foregroundStyle(PickemsColors.textSecondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct FullLeaderboardView: View {
    @Environment(AppState.self) private var appState
    @Binding var scope: LeaderboardScope.Scope

    private var showWeekly: Bool { scope.showsWeeklyRecord }
    private var showBowl: Bool { scope.showsBowlRecord }

    private var entries: [StandingEntry] {
        appState.rankedStandings(scope: scope)
    }

    private var leaderWins: Int? {
        guard let first = entries.first(where: { $0.rank == 1 }) ?? entries.first else {
            return nil
        }
        if showWeekly { return first.weeklyWins }
        return first.seasonWins
    }

    var body: some View {
        ScrollView {
            fullRankingList
        }
        .pickemsScreenBackground()
        .navigationTitle("Full Ranking")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 4) {
                    if !entries.isEmpty,
                       let group = appState.groupService.selectedGroup {
                        ShareScreenButton(
                            accessibilityLabel: "Share leaderboard",
                            buildContent: {
                                ScreenShareContent.makeLeaderboard(
                                    groupId: group.id,
                                    leagueName: group.name,
                                    scope: scope,
                                    entries: entries,
                                    viewerId: appState.currentUserId,
                                    leaderWins: leaderWins
                                )
                            }
                        )
                    }
                }
            }
            AlertCenterToolbarItem(unreadCount: appState.alertCenterService.unreadCount) {
                appState.present(.alertCenter)
            }
        }
    }

    private var fullRankingList: some View {
        Group {
            if showBowl {
                VStack(alignment: .leading, spacing: 0) {
                    LeaderboardScopePicker(scope: $scope)
                        .padding(.horizontal)
                        .padding(.top, PickemsSpacing.xs)
                    LeaderboardStandingsList(
                        entries: entries,
                        showWeekly: showWeekly,
                        showBowl: showBowl,
                        leaderWins: leaderWins
                    )
                    .padding(.top, PickemsSpacing.xs)
                }
                .padding(.bottom, PickemsSpacing.xs)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    LeaderboardScopePicker(scope: $scope)
                        .padding(.horizontal)
                        .padding(.top, 8)
                    fullRankingRows
                }
                .padding(.vertical, 8)
            }
        }
    }

    private var fullRankingRows: some View {
        ForEach(entries) { (entry: StandingEntry) in
            LeaderboardStandingRow(
                entry: entry,
                showWeekly: showWeekly,
                showBowl: showBowl,
                isCommissioner: entry.id == appState.groupService.selectedGroup?.commissionerId,
                coordinatorRole: appState.groupService.selectedGroup?.coordinatorRole(for: entry.id),
                canCompare: entry.id != appState.currentUserId,
                leaderWins: leaderWins
            )
        }
    }
}

private struct LeaderboardStandingsList: View {
    @Environment(AppState.self) private var appState

    let entries: [StandingEntry]
    let showWeekly: Bool
    let showBowl: Bool
    let leaderWins: Int?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(entries) { (entry: StandingEntry) in
                LeaderboardStandingRow(
                    entry: entry,
                    showWeekly: showWeekly,
                    showBowl: showBowl,
                    isCommissioner: entry.id == appState.groupService.selectedGroup?.commissionerId,
                    coordinatorRole: appState.groupService.selectedGroup?.coordinatorRole(for: entry.id),
                    canCompare: entry.id != appState.currentUserId,
                    leaderWins: leaderWins
                )
            }
        }
    }
}

private struct LeaderboardStandingRow: View {
    let entry: StandingEntry
    let showWeekly: Bool
    var showBowl: Bool = false
    let isCommissioner: Bool
    var coordinatorRole: LeagueCoordinatorRole? = nil
    let canCompare: Bool
    var leaderWins: Int? = nil

    var body: some View {
        HStack(spacing: 0) {
            LeaderboardRow(
                entry: entry,
                showWeekly: showWeekly,
                showBowl: showBowl,
                isCommissioner: isCommissioner,
                coordinatorRole: coordinatorRole,
                showsDisclosure: false,
                reservesDisclosureSpace: false,
                leaderWins: leaderWins,
                opensProfile: true
            )
            compareLink
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private var compareLink: some View {
        if canCompare {
            NavigationLink {
                LeaguePickemsComparisonView(opponent: entry)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textSecondary)
                    .frame(width: 28, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Compare Pickems with \(entry.displayName)")
        } else {
            Color.clear
                .frame(width: 28, height: 44)
                .accessibilityHidden(true)
        }
    }
}
