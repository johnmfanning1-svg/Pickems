import SwiftUI

enum PicksWorkspaceKind {
    case selections
    case pickems
}

struct PicksView: View {
    var kind: PicksWorkspaceKind = .pickems
    @Environment(AppState.self) private var appState
    @Environment(\.themePalette) private var theme
    @AppStorage(DensityPicker.pickemsCardsStorageKey) private var cardsAreDense = DensityPicker.pickemsCardsDefaultDense
    @AppStorage(PlayoffScopePicker.pickemsCardsStorageKey) private var playoffScopeRaw = PlayoffScopePicker.pickemsCardsDefaultScope.rawValue
    @State private var showIncompletePickemsAlert = false
    @State private var incompletePickemsAlertText = ""
    @State private var isRefreshing = false
    @State private var picksExpanded = false
    @State private var kickoffDayExpansion = KickoffDaySectionExpansion()
    /// Pickems tab lazy-mount: first `.onAppear` must mirror `handleSelectedTabChange` snap/carry.
    @State private var didHandleInitialPickemsAppear = false

    private var viewModel: PicksViewModel { appState.picksViewModel }

    private var playoffScope: PickemsPlayoffScope {
        get { PickemsPlayoffScope(rawValue: playoffScopeRaw) ?? PlayoffScopePicker.pickemsCardsDefaultScope }
        nonmutating set { playoffScopeRaw = newValue.rawValue }
    }

    private var playoffScopeBinding: Binding<PickemsPlayoffScope> {
        Binding(
            get: { playoffScope },
            set: { playoffScope = $0 }
        )
    }

    /// PicksView is mounted on both tabs. Scope each confirm to this copy so the
    /// other tab's presenter does not dismiss it.
    private var submitConfirmPresented: Binding<Bool> {
        Binding<Bool>(
            get: { kind == .pickems && viewModel.showConfirmSubmit },
            set: { (isPresented: Bool) in
                if !isPresented {
                    viewModel.showConfirmSubmit = false
                }
            }
        )
    }

    private var nominationsConfirmPresented: Binding<Bool> {
        Binding<Bool>(
            get: { kind == .selections && viewModel.showConfirmNominations },
            set: { (isPresented: Bool) in
                if !isPresented {
                    viewModel.showConfirmNominations = false
                }
            }
        )
    }

    private var showsGroupPicker: Bool {
        appState.groupService.groups.count > 1
    }

    // Split from one expression so Release/CI does not hit Swift's type-check time limit.
    var body: some View {
        NavigationStack {
            picksScrollScreen
        }
    }

    private var picksScrollScreen: some View {
        ScrollView {
            picksWorkspaceStack
        }
        .modifier(FocusedGameScrollModifier(
            gameId: appState.focusedGameId,
            gamesSignature: "\(picksExpanded)-\(appState.pickService.slateGames.map(\.id).joined(separator: ","))"
        ))
        .pickemsScreenBackground()
        .navigationTitle(kind == .selections ? "Selections" : "Pickems")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            AlertCenterToolbarItem(unreadCount: appState.alertCenterService.unreadCount) {
                appState.present(.alertCenter)
            }
        }
        .pickemsRefreshable(isRefreshing: $isRefreshing) {
            await reloadPicks()
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            picksPinnedServiceErrors
        }
        .onChange(of: workspaceWeek?.id) { _, _ in
            kickoffDayExpansion = KickoffDaySectionExpansion()
        }
        .alert("Submit your Pickems?", isPresented: submitConfirmPresented) {
            Button("Submit Pickems") {
                if let week = appState.groupService.currentWeek {
                    viewModel.submitPicks(week: week, appState: appState)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(submitPickemsAlertMessage)
        }
        .alert("Submit your Selections?", isPresented: nominationsConfirmPresented) {
            Button("Submit Selections") {
                viewModel.submitNominations(appState: appState)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(SelectionPhaseCopy.confirmSubmit)
        }
        .alert("Finish your Pickems", isPresented: $showIncompletePickemsAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(incompletePickemsAlertText)
        }
        .task(id: appState.groupService.selectedGroup?.id) {
            await reloadPicks()
        }
        .onChange(of: appState.groupService.currentWeek?.id) { _, newWeekId in
            picksExpanded = appState.focusedGameId != nil
            reobservePicks(weekId: newWeekId)
            viewModel.refreshNominationSubmissionState(appState: appState)
            appState.scheduleBowlSeasonExplainer()
        }
        .onAppear {
            appState.scheduleBowlSeasonExplainer()
            handleInitialPickemsAppearIfNeeded()
        }
        .onChange(of: appState.focusedGameId) { _, gameId in
            if gameId != nil { picksExpanded = true }
        }
        .syncPicksDraftFromServer()
        .onChange(of: appState.selectedTab) { oldTab, tab in
            handleSelectedTabChange(from: oldTab, to: tab)
        }
    }

    @ViewBuilder
    private var picksWorkspaceStack: some View {
        VStack(spacing: 16) {
            if showsGroupPicker {
                picksGroupPicker
            }

            if !displayedWeeks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    PickemsSectionHeader(
                        title: weekChipSectionCaption,
                        help: workspaceOverviewHelp
                    )
                    WeekChipBar(
                        weeks: displayedWeeks,
                        selectedWeekId: workspaceWeek?.id,
                        activeWeekId: activeESPNWeekId,
                        dateRangeLabel: { appState.groupService.dateRangeLabel(for: $0.id) },
                        showsCaption: false
                    ) { week in
                        selectWeek(week)
                    }
                }
            }

            if kind == .pickems, showsBowlSeasonExplainerLink {
                BowlSeasonExplainerButton()
                    .padding(.horizontal)
            }

            if let week = workspaceWeek {
                weekDeadlineHeader(for: week)
                statusContent(for: week)
            } else {
                noActiveWeekEmptyState
            }

            if kind == .pickems, appState.groupService.selectedGroup != nil {
                pickemsSeasonLinks
            }
        }
        .padding(.vertical)
    }

    @ViewBuilder
    private var picksPinnedServiceErrors: some View {
        if appState.pickService.errorMessage != nil || appState.groupService.errorMessage != nil {
            VStack(spacing: 8) {
                if let error = appState.pickService.errorMessage {
                    ContextualTipBanner(icon: "exclamationmark.triangle.fill", message: error)
                }
                if let error = appState.groupService.errorMessage {
                    ContextualTipBanner(icon: "exclamationmark.triangle.fill", message: error)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
            .background(PickemsColors.background)
        }
    }

    private var sortedSlateGames: [SlateGame] {
        appState.pickService.slateGames.sortedByKickoff
    }

    private func pickemsDisplayGames(for week: WeekSummary) -> [SlateGame] {
        PickemsPlayoffScopeFiltering.filteredGames(sortedSlateGames, scope: playoffScope)
    }

    private func kickoffDaySections(for week: WeekSummary, games: [SlateGame]? = nil) -> [BowlPickListChrome.KickoffDaySection] {
        let source = games ?? pickemsDisplayGames(for: week)
        return BowlPickListChrome.kickoffDaySections(games: source)
    }

    private func usesKickoffDaySections(for week: WeekSummary, games: [SlateGame]? = nil) -> Bool {
        let source = games ?? sortedSlateGames
        return PickemsKickoffGrouping.usesKickoffDaySections(
            games: source,
            bowlWeek: week,
            bowlRules: appState.groupService.selectedGroup?.rules
        )
    }

    private func pickemsFilteredEmptyMessage(for week: WeekSummary) -> String? {
        guard playoffScope == .playoffs, pickemsDisplayGames(for: week).isEmpty else { return nil }
        return PickemsPlayoffScopeFiltering.playoffsEmptyMessage
    }

    private var submitPickemsAlertMessage: String {
        workspaceWeek?.isRollingLock == true
            ? "You can still edit until each game kicks off."
            : "You can still edit your Pickems until the lock time shown on this week."
    }

    private func handleSelectedTabChange(from oldTab: AppTab, to tab: AppTab) {
        if tab != .pickems {
            appState.pendingPickemsObservedWeekId = nil
        }
        if kind == .selections, oldTab == .selections, tab != .selections {
            if tab == .pickems {
                return
            }
            snapToActiveWeek()
            return
        }
        guard isThisWorkspace(tab) else { return }
        if kind == .pickems, tab == .pickems {
            if !didHandleInitialPickemsAppear {
                didHandleInitialPickemsAppear = true
                pickemsWorkspaceDidBecomeVisible()
                return
            }
            viewModel.resyncWhenVisible(appState: appState)
            if oldTab == .selections,
               let weekId = appState.pendingPickemsObservedWeekId {
                appState.pendingPickemsObservedWeekId = nil
                reobservePicks(weekId: weekId)
                return
            }
            snapToActiveWeek()
            return
        }
        viewModel.resyncWhenVisible(appState: appState)
        snapToActiveWeek()
    }

    private func handleInitialPickemsAppearIfNeeded() {
        guard kind == .pickems, !didHandleInitialPickemsAppear else { return }
        guard appState.selectedTab == .pickems else { return }
        didHandleInitialPickemsAppear = true
        pickemsWorkspaceDidBecomeVisible()
    }

    private func pickemsWorkspaceDidBecomeVisible() {
        guard !appState.groupService.isHoldingDeepLinkWeek else { return }
        viewModel.resyncWhenVisible(appState: appState)
        if let weekId = appState.pendingPickemsObservedWeekId {
            appState.pendingPickemsObservedWeekId = nil
            reobservePicks(weekId: weekId)
            return
        }
        snapToActiveWeek()
    }

    private var noActiveWeekEmptyState: some View {
        let rules = appState.groupService.selectedGroup?.rules ?? .default
        let surface: BowlSeasonLeagueExperience.PicksSurface = kind == .selections ? .selections : .pickems
        let help: HelpTopic = kind == .selections
            ? PickemsHelp.nominations
            : BowlSeasonLeagueExperience.picksOverview(rules: rules, pickMode: appState.selectedPickMode)
        return EmptyStateView(
            icon: kind == .selections ? "american.football.fill" : "checkmark.circle.fill",
            title: BowlSeasonLeagueExperience.picksEmptyTitle(rules: rules),
            message: BowlSeasonLeagueExperience.picksEmptyMessage(rules: rules, surface: surface),
            help: help
        )
    }

    private var workspaceOverviewHelp: HelpTopic {
        if kind == .selections { return PickemsHelp.nominations }
        let rules = appState.groupService.selectedGroup?.rules ?? .default
        return BowlSeasonLeagueExperience.picksOverview(
            rules: rules,
            pickMode: appState.selectedPickMode
        )
    }

    private var weekChipSectionCaption: String {
        let rules = appState.groupService.selectedGroup?.rules ?? .default
        return BowlSeasonLeagueExperience.weekChipSectionTitle(rules: rules)
    }

    // MARK: - Group / week chrome

    private var picksGroupPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your Leagues")
                .font(.caption.weight(.semibold))
                .foregroundStyle(PickemsColors.textSecondary)
                .padding(.horizontal)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(appState.groupService.groups) { group in
                        GroupChip(
                            name: group.name,
                            isSelected: appState.groupService.selectedGroup?.id == group.id
                        ) {
                            PickemsHaptics.selection()
                            appState.groupService.selectGroup(group)
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private var pickemsSeasonLinks: some View {
        VStack(spacing: 10) {
            NavigationLink { SeasonLedgerView() } label: {
                Label("Season Ledger", systemImage: "tablecells")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(theme.accent)
            }
            .accessibilityHint("View the league season ledger, summary and detailed picks by week")

            NavigationLink { SeasonPickHistoryView() } label: {
                Label("Season History", systemImage: "calendar")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(theme.accent)
            }
            .accessibilityHint("View league Pickems charts by week")
        }
        .padding(.horizontal)
    }

    private var displayedWeeks: [WeekSummary] {
        let weeks = appState.groupService.availableWeeks
        if kind == .pickems {
            return weeks.filter { !isHiddenOnPickemsTab($0) }
        }
        return weeks
    }

    private func isHiddenOnPickemsTab(_ week: WeekSummary) -> Bool {
        PicksDisplayedWeek.isHiddenOnPickems(
            week: week,
            isFuture: appState.groupService.isFutureWeek(week)
        )
    }

    private var showsBowlSeasonExplainerLink: Bool {
        guard let rules = appState.groupService.selectedGroup?.rules else { return false }
        return BowlSeasonExplainer.showsReopenControl(
            rules: rules,
            referenceWeek: workspaceWeek,
            currentWeek: appState.groupService.currentWeek
        )
    }

    private var workspaceWeek: WeekSummary? {
        PicksDisplayedWeek.resolve(
            current: appState.groupService.currentWeek,
            hideFuture: kind == .pickems,
            available: appState.groupService.availableWeeks,
            activeWeekId: activeESPNWeekId,
            isFuture: isHiddenOnPickemsTab
        )
    }

    private var activeESPNWeekId: String? {
        appState.groupService.activeWeekId() ?? appState.groupService.currentWeek?.id
    }

    private func isThisWorkspace(_ tab: AppTab) -> Bool {
        (kind == .selections && tab == .selections) || (kind == .pickems && tab == .pickems)
    }

    private func picksMatchWeek(_ week: WeekSummary) -> Bool {
        appState.pickService.observedWeekId == week.id
    }

    /// Unpin and re-observe on this turn so the next frame isn't the browsed week.
    private func snapToActiveWeek() {
        guard !appState.groupService.isHoldingDeepLinkWeek else { return }
        viewModel.stopLiveRefresh()
        viewModel.resetPendingWrite()
        viewModel.draftPicks = [:]
        viewModel.confidenceGameId = nil
        appState.groupService.unpinToActiveWeekLocally()
        reobservePicks(weekId: appState.groupService.currentWeek?.id)
        viewModel.resyncWhenVisible(appState: appState)
        Task { await appState.groupService.jumpToActiveWeek() }
    }

    private func selectWeek(_ week: WeekSummary) {
        if kind == .pickems, isHiddenOnPickemsTab(week) {
            return
        }
        PickemsHaptics.selection()
        appState.selectObservedWeek(week)
    }

    private func reobservePicks(weekId: String?) {
        guard let group = appState.groupService.selectedGroup,
              let weekId,
              let userId = appState.currentUserId else { return }
        appState.pickService.observeWeek(groupId: group.id, weekId: weekId, userId: userId)
        viewModel.syncDraftFromServer(
            appState.pickService.userPick?.picks,
            confidenceGameId: appState.pickService.userPick?.confidenceGameId
        )
        viewModel.refreshNominationSubmissionState(appState: appState)
    }

    private func reloadPicks() async {
        await appState.refreshLeagueData()
        await viewModel.loadWeek(appState: appState)
        await viewModel.ensureTeamRanks(appState: appState)
        await viewModel.refreshLiveNow(appState: appState, forceRefresh: true)
    }

    // MARK: - Phase content

    @ViewBuilder
    private func statusContent(for week: WeekSummary) -> some View {
        switch kind {
        case .selections:
            if week.skipsSelection {
                let showsMakePickems = PicksDisplayedWeek.showsMakePickemsFromSelectionsSkip(
                    for: week,
                    isFuture: appState.groupService.isFutureWeek(week)
                )
                EmptyStateView(
                    icon: PicksDisplayedWeek.selectionsSkipSelectionIcon(for: week),
                    title: PicksDisplayedWeek.selectionsSkipSelectionTitle(for: week),
                    message: PicksDisplayedWeek.selectionsSkipSelectionMessage(for: week)
                )
                if showsMakePickems {
                    PrimaryButton(title: "Make Pickems") {
                        if let week = workspaceWeek {
                            appState.pendingPickemsObservedWeekId = week.id
                        }
                        appState.selectedTab = .pickems
                    }
                    .padding(.horizontal)
                }
            }
            if week.skipsSelection {
                EmptyView()
            } else if !picksMatchWeek(week) {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .accessibilityLabel("Loading this week's Selections")
            } else if WeekTransition.showsSelectionsLockedBanner(week) {
                ContextualTipBanner(
                    icon: "lock.fill",
                    message: "Selections are locked. Pickems are on the Pickems tab."
                )
                .padding(.horizontal)
                GroupPicksView(embedded: true, forceNominatingDisplay: true)
            } else {
                selectionPhase(week: week)
                GroupPicksView(embedded: true, forceNominatingDisplay: true)
                    .padding(.top, 8)
            }
        case .pickems:
            if WeekTransition.arePickemsOpen(week) {
                if !WeekTransition.pickemsShouldShowFullLockedPhase(week) {
                    if picksMatchWeek(week) {
                        SecondaryButton("See who's in", icon: "person.crop.circle.badge.clock") {
                            appState.present(.submissionStatus)
                        }
                        .padding(.horizontal)
                        .accessibilityHint("Shows how many Pickems each member has made, without revealing their picks")
                    }
                }
                pickemsGames(for: week)
            } else {
                ContextualTipBanner(
                    icon: "hourglass",
                    message: week.isSelectionDeadlinePassed
                        ? "Selections are locked. Pickems lock at the first kickoff, or at each kickoff if this league uses rolling lock."
                        : "Pickems open when every Selection is in or the Selection deadline passes. They lock at kickoff, not at the Selection deadline."
                )
                .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private func selectionPhase(week: WeekSummary) -> some View {
        let rules = appState.groupService.selectedGroup?.rules ?? .default
        let mode = week.selectionMode
        if let pickAllTitle = viewModel.pickAllEligibleButtonTitle(week: week, appState: appState),
           appState.canOperateWeek {
            SecondaryButton(pickAllTitle, icon: "forward.fill") {
                Task {
                    do {
                        try await viewModel.skipSelectionsPickAllEligible(appState: appState)
                        await appState.refreshLeagueData()
                    } catch {
                        appState.pickService.errorMessage = error.localizedDescription
                    }
                }
            }
            .padding(.horizontal)
        }
        if mode == .commissioner && appState.canOperateWeek {
            commissionerSelectionUI(week: week, rules: rules)
        } else if mode == .member {
            memberNominationUI(week: week, rules: rules)
        } else {
            EmptyStateView(
                icon: "hourglass",
                title: "Waiting for Commissioner",
                message: "Your commissioner is building this week's slate.",
                help: PickemsHelp.commissionerSlate
            )
        }
    }

    private func commissionerSelectionUI(week: WeekSummary, rules: GroupRules) -> some View {
        let memberCount = max(appState.groupService.selectedGroup?.memberCount ?? 1, 1)
        let target = viewModel.effectiveWeekSlateSize(week: week, rules: rules, memberCount: memberCount)
        let visibleGames = ShortSlateCap.visibleSlateGamesForSelections(appState.pickService.displaySlateGames)
        return VStack(alignment: .leading, spacing: 12) {
            PickemsSectionHeader(
                title: "Make Selections",
                subtitle: "\(visibleGames.count) of \(target) games selected",
                help: PickemsHelp.commissionerSlate
            )

            PrimaryButton(title: "Add Games") {
                viewModel.selectionBrowseIntent = .own
                appState.present(.gameBrowse)
            }
            .padding(.horizontal)

            SecondaryButton("Bulk Import Scheduled", icon: "square.stack.3d.up.fill") {
                Task { await viewModel.bulkImportScheduled(week: week, rules: rules, appState: appState) }
            }
            .padding(.horizontal)

            Text("Games are listed by person below. Edit spreads from the slate tools.")
                .font(.caption)
                .foregroundStyle(PickemsColors.textSecondary)
                .padding(.horizontal)
        }
    }

    private func memberNominationUI(week: WeekSummary, rules: GroupRules) -> some View {
        let userId = appState.currentUserId ?? ""
        let memberIds = appState.groupService.selectedGroup?.memberIds ?? []
        let memberCount = max(memberIds.count, 1)
        let progress = MemberSelectionProgress.counts(
            nominations: appState.pickService.nominations,
            slateEventIds: appState.pickService.slateGames.map(\.espnEventId),
            userId: userId,
            memberIds: memberIds,
            weekSelectionsPerMember: week.selectionsPerMember,
            rulesSelectionsPerMember: rules.selectionsPerMember,
            gamesTarget: rules.expectedSlateSize(memberCount: memberCount),
            eligibleGameCount: viewModel.selectionEligibleGameCount(week: week)
        )
        let userNoms = progress.youMade
        let perMember = progress.youTotal
        let atLimit = userNoms >= perMember
        let deadlinePassed = week.isSelectionDeadlinePassed
        let slateFull = viewModel.isLeagueSlateFullForOwnSelections(appState: appState)

        return VStack(alignment: .leading, spacing: 12) {
            PickemsSectionHeader(
                title: "Make Selections",
                subtitle: progress.subtitle,
                help: PickemsHelp.nominations
            )

            if deadlinePassed, !appState.canOperateWeek {
                EmptyView()
            } else if atLimit {
                nominationSubmitSection(userNoms: userNoms, perMember: perMember, week: week)
            } else if slateFull {
                Text("The league slate is full — no Selection slots left this week.")
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal)
            } else if WeekTransition.canRemakeSelections(week) {
                let remaining = perMember - userNoms
                PrimaryButton(title: remaining == 1 ? "Select Game" : "Select Games") {
                    viewModel.selectionBrowseIntent = .own
                    appState.present(.gameBrowse)
                }
                .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private func nominationSubmitSection(userNoms: Int, perMember: Int, week: WeekSummary) -> some View {
        if appState.pickService.didSubmitNominations {
            VStack(alignment: .leading, spacing: 8) {
                StatusBadge(text: "Submitted", color: PickemsColors.success)
                Text(SelectionPhaseCopy.submittedCaption(gameCount: userNoms, week: week))
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if WeekTransition.canRemakeSelections(week) {
                    SecondaryButton("Edit Selections", icon: "pencil") {
                        viewModel.unlockSelectionsForEditing(appState: appState)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("You've selected your \(perMember) game\(perMember == 1 ? "" : "s"). Submit to lock in your Selections.")
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(SelectionPhaseCopy.swapHint)
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                PrimaryButton(title: "Submit Selections") {
                    viewModel.showConfirmNominations = true
                }
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder
    private func weekDeadlineHeader(for week: WeekSummary) -> some View {
        let games = picksMatchWeek(week) ? appState.pickService.slateGames : []
        WeekDeadlineHeader(
            snapshot: WorkspaceDeadlineDisplay.snapshot(
                kind: kind == .selections ? .selections : .pickems,
                week: week,
                isCommissioner: appState.canOperateWeek,
                games: games,
                rules: appState.groupService.selectedGroup?.rules
            ),
            onSetDeadline: { (deadline: WorkspaceDeadlineKind) in
                appState.openCommissionerDeadlineEditor(
                    CommissionerDeadlineTarget(
                        kind: deadline,
                        groupId: appState.groupService.selectedGroup?.id,
                        weekId: week.id
                    )
                )
            }
        )
    }

    @ViewBuilder
    private func pickemsGames(for week: WeekSummary) -> some View {
        if picksMatchWeek(week) {
            if WeekTransition.pickemsShouldShowFullLockedPhase(week) {
                lockedPhase(week: week)
            } else if week.status != .selection {
                pickingPhase(week: week)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .accessibilityLabel("Loading this week's Pickems")
        }
    }

    private func pickingPhase(week: WeekSummary) -> some View {
        let rolling = week.isRollingLock
        let fullyLocked = WeekTransition.arePicksFullyLocked(week)
        let allowLate = !rolling && appState.groupService.selectedGroup?.rules.allowLatePicks == true
        let picksClosed = fullyLocked && !allowLate
        let submittedFrozen = !rolling && appState.pickService.userPick?.isLocked == true
        let slateGames = sortedSlateGames
        let displayGames = pickemsDisplayGames(for: week)
        let openGames = PickemsPlayoffScopeSubmitPolicy.openGamesForSubmit(
            slateGames: slateGames,
            isGameLocked: { WeekTransition.isGameLocked($0, week: week) },
            allowsPicks: { viewModel.allowsPicks($0) }
        )

        let rules = appState.groupService.selectedGroup?.rules ?? .default

        let kickoffSectionsActive = usesKickoffDaySections(for: week)
        let pickSubmitted = appState.pickService.userPick?.isLocked == true

        return VStack(spacing: PickemsSpacing.md) {
            VStack(spacing: PickemsSpacing.xxs) {
                PickemsSectionHeader(
                    title: appState.selectedPickMode.pickemsSectionTitle,
                    subtitle: "Tap a team to pick. Tap again to clear that Pickem — the Selection stays on the slate.",
                    help: PickemsHelp.pickems(for: appState.selectedPickMode)
                ) {
                    pickemsDensityAccessory(for: week)
                }
                .task(id: "\(week.id)-tallies") {
                    guard BowlPickListChrome.showsPickListChrome(week: week, rules: rules),
                          WeekTransition.pickemsAreFullyPublic(week),
                          let group = appState.groupService.selectedGroup,
                          appState.pickService.allPicks.isEmpty else { return }
                    await appState.pickService.loadAllPicks(groupId: group.id, weekId: week.id)
                }

                if kickoffSectionsActive {
                    if pickSubmitted {
                        HStack(alignment: .center) {
                            StatusBadge(text: "Submitted", color: PickemsColors.success)
                            Spacer(minLength: 8)
                            kickoffDayExpandAllButton(for: week)
                        }
                        .padding(.horizontal)
                    } else {
                        HStack {
                            Spacer()
                            kickoffDayExpandAllButton(for: week)
                        }
                        .padding(.horizontal)
                    }
                }
            }

            if pickSubmitted {
                if kickoffSectionsActive {
                    if !picksClosed {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(rolling
                                ? "You can edit games that haven’t started"
                                : "Submitted — you can edit until lock")
                                .font(.caption)
                                .foregroundStyle(PickemsColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !rolling {
                                SecondaryButton("Edit Pickems", icon: "pencil") {
                                    viewModel.unlockPicksForEditing(appState: appState)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        StatusBadge(text: "Submitted", color: PickemsColors.success)
                        if !picksClosed {
                            Text(rolling
                                ? "You can edit games that haven’t started"
                                : "Submitted — you can edit until lock")
                                .font(.caption)
                                .foregroundStyle(PickemsColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !rolling {
                                SecondaryButton("Edit Pickems", icon: "pencil") {
                                    viewModel.unlockPicksForEditing(appState: appState)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                }
            }

            PickemsGameList(
                games: displayGames,
                sectionGroupingGames: slateGames,
                isDense: cardsAreDense,
                bowlWeek: week,
                bowlRules: appState.groupService.selectedGroup?.rules,
                dayExpansion: $kickoffDayExpansion,
                draftPicks: viewModel.draftPicks,
                revealedPicksByGameId: appState.pickService.revealedPicksByGameId,
                allPicks: appState.pickService.allPicks,
                filteredEmptyMessage: pickemsFilteredEmptyMessage(for: week)
            ) { game in
                let gameLocked = WeekTransition.isGameLocked(game, week: week)
                let pickBlocked = !viewModel.allowsPicks(game)
                return GamePickRowAdaptive(
                    isDense: cardsAreDense,
                    game: game,
                    selectedTeamId: viewModel.draftPicks[game.id],
                    isDisabled: submittedFrozen || picksClosed || gameLocked || pickBlocked,
                    liveCard: viewModel.livePickCards[game.espnEventId],
                    homeRank: viewModel.teamRanks.rank(for: game.homeTeamId),
                    awayRank: viewModel.teamRanks.rank(for: game.awayTeamId),
                    showConfidenceToggle: appState.groupService.selectedGroup?.rules.allowConfidencePick == true
                        && !submittedFrozen
                        && !picksClosed
                        && !gameLocked
                        && !pickBlocked,
                    isConfidence: viewModel.confidenceGameId == game.id,
                    onConfidenceToggle: {
                        guard viewModel.allowsPicks(game) else { return }
                        viewModel.confidenceGameId = viewModel.confidenceGameId == game.id ? nil : game.id
                        viewModel.saveDraft(appState: appState)
                    },
                    lockedCaption: viewModel.pickBlockCaption(game) ?? (gameLocked ? "Locked at kickoff" : nil),
                    showsSpread: appState.selectedPickMode.showsSpreads,
                    winResultTitle: appState.selectedPickMode.coverMomentWinTitle
                ) { teamId in
                    guard viewModel.allowsPicks(game) else { return }
                    if teamId.isEmpty {
                        viewModel.draftPicks.removeValue(forKey: game.id)
                        if viewModel.confidenceGameId == game.id {
                            viewModel.confidenceGameId = nil
                        }
                    } else {
                        viewModel.draftPicks[game.id] = teamId
                    }
                    viewModel.saveDraft(appState: appState)
                }
            }

            if appState.pickService.userPickHasPendingWrites {
                Label(PicksViewModel.notSyncedCaption, systemImage: "icloud.and.arrow.up")
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .accessibilityLabel("Your Pickems are not synced yet")
            }

            if rolling, WeekTransition.pickemsShouldShowLeagueBoard(week) {
                GroupPicksView(embedded: true)
            }

            if appState.pickService.userPick?.isLocked != true {
                VStack(alignment: .leading, spacing: 8) {
                    PrimaryButton(title: pickingSubmitTitle(picksClosed: picksClosed, openGames: openGames)) {
                        handlePickingSubmit(openGames: openGames)
                    }
                    .disabled(picksClosed)

                    if hasIncompletePickems(openGames: openGames), !picksClosed {
                        Text(incompletePickemsCaption(openGames: openGames))
                            .font(.caption)
                            .foregroundStyle(PickemsColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func pickingSubmitTitle(picksClosed: Bool, openGames: [SlateGame]) -> String {
        if picksClosed { return "Deadline Passed" }
        let openIds = Set(openGames.map(\.id))
        let openPicked = viewModel.draftPicks.keys.filter { openIds.contains($0) }.count
        let openTotal = openGames.count
        let slate = appState.pickService.slateGames.count
        if openTotal < slate {
            if openPicked == 0 { return "Make remaining Pickems" }
            if openTotal > 0, openPicked < openTotal {
                return "Submit remaining (\(openPicked)/\(openTotal) open)"
            }
            return "Submit remaining Pickems"
        }
        if openPicked == 0 { return "Make Pickems" }
        if slate > 0, openPicked < slate { return "Finish Pickems (\(openPicked)/\(slate))" }
        return "Submit Pickems"
    }

    private func hasIncompletePickems(openGames: [SlateGame]) -> Bool {
        PickemsPlayoffScopeSubmitPolicy.hasIncompletePickems(
            draftPicks: viewModel.draftPicks,
            openGames: openGames
        )
    }

    private func incompletePickemsCaption(openGames: [SlateGame]) -> String {
        let openIds = Set(openGames.map(\.id))
        let openPicked = viewModel.draftPicks.keys.filter { openIds.contains($0) }.count
        if openGames.count < appState.pickService.slateGames.count {
            return "You've picked \(openPicked) of \(openGames.count) open games. Finish remaining Pickems to submit."
        }
        return "You've picked \(openPicked) of \(openGames.count) games. Finish your Pickems to submit."
    }

    private func handlePickingSubmit(openGames: [SlateGame]) {
        if hasIncompletePickems(openGames: openGames) {
            let openIds = Set(openGames.map(\.id))
            let openPicked = viewModel.draftPicks.keys.filter { openIds.contains($0) }.count
            incompletePickemsAlertText = "You've picked \(openPicked) of \(openGames.count) open games."
            showIncompletePickemsAlert = true
        } else {
            viewModel.showConfirmSubmit = true
        }
    }

    private func lockedPhase(week: WeekSummary) -> some View {
        VStack(spacing: PickemsSpacing.md) {
            GroupPicksView(embedded: true)

            yourPickemsDisclosure(week: week)
        }
        .task(id: week.id) {
            if let group = appState.groupService.selectedGroup {
                await appState.pickService.loadAllPicks(groupId: group.id, weekId: week.id)
            }
            await viewModel.ensureTeamRanks(appState: appState)
            viewModel.startLiveRefresh(week: week, appState: appState)
        }
        .onDisappear { viewModel.stopLiveRefresh() }
    }

    private func yourPickemsDisclosure(week: WeekSummary) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    picksExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your Pickems")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PickemsColors.textPrimary)
                        Text(week.status == .scored ? "Final results" : "Locked for this week")
                            .font(.caption)
                            .foregroundStyle(PickemsColors.textSecondary)
                    }

                    Spacer(minLength: 8)

                    StatusBadge(
                        text: week.status == .scored ? "Scored" : "Locked",
                        color: week.status == .scored ? PickemsColors.success : PickemsColors.textSecondary
                    )

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PickemsColors.textSecondary)
                        .rotationEffect(.degrees(picksExpanded ? 0 : -90))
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
            .accessibilityLabel("Your Pickems")
            .accessibilityValue(picksExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(picksExpanded ? "Hides your Pickems" : "Shows your Pickems")
            .accessibilityAddTraits(.isButton)

            if picksExpanded {
                VStack(alignment: .leading, spacing: PickemsSpacing.xs) {
                    VStack(spacing: PickemsSpacing.xxs) {
                        HStack {
                            Spacer(minLength: 8)
                            pickemsDensityAccessory(for: week)
                        }
                        if usesKickoffDaySections(for: week) {
                            HStack {
                                Spacer()
                                kickoffDayExpandAllButton(for: week)
                            }
                        }
                    }
                    .padding(.top, 8)
                    PickemsGameList(
                        games: pickemsDisplayGames(for: week),
                        sectionGroupingGames: sortedSlateGames,
                        isDense: cardsAreDense,
                        comfortableSpacing: PickemsSpacing.xs,
                        comfortableHorizontalPadding: 4,
                        denseHorizontalPadding: 0,
                        bowlWeek: week,
                        bowlRules: appState.groupService.selectedGroup?.rules,
                        dayExpansion: $kickoffDayExpansion,
                        draftPicks: viewModel.draftPicks,
                        revealedPicksByGameId: appState.pickService.revealedPicksByGameId,
                        allPicks: appState.pickService.allPicks,
                        filteredEmptyMessage: pickemsFilteredEmptyMessage(for: week)
                    ) { game in
                        GamePickRowAdaptive(
                            isDense: cardsAreDense,
                            game: game,
                            selectedTeamId: viewModel.draftPicks[game.id],
                            isDisabled: true,
                            liveCard: viewModel.livePickCards[game.espnEventId],
                            homeRank: viewModel.teamRanks.rank(for: game.homeTeamId),
                            awayRank: viewModel.teamRanks.rank(for: game.awayTeamId),
                            showsSpread: appState.selectedPickMode.showsSpreads,
                            winResultTitle: appState.selectedPickMode.coverMomentWinTitle,
                            onSelect: { _ in }
                        )
                    }
                }
            }
        }
        .padding(.horizontal)
    }

    private var pickemsCardsAccessory: some View {
        PickemsCardsAccessoryRow(
            playoffScope: playoffScopeBinding,
            isDense: $cardsAreDense,
            densityAccessibilityLabel: "Pickems density",
            densityHint: "Dense shows more games on screen. Comfortable shows the larger cards."
        )
    }

    @ViewBuilder
    private func pickemsDensityAccessory(for week: WeekSummary) -> some View {
        if usesKickoffDaySections(for: week) {
            KickoffDaySectionsDensityAccessory(
                playoffScope: playoffScopeBinding,
                isDense: $cardsAreDense,
                densityAccessibilityLabel: "Pickems density",
                densityHint: "Dense shows more games on screen. Comfortable shows the larger cards."
            )
        } else {
            pickemsCardsAccessory
        }
    }

    @ViewBuilder
    private func kickoffDayExpandAllButton(for week: WeekSummary) -> some View {
        let sections = kickoffDaySections(for: week)
        if !sections.isEmpty {
            KickoffDaySectionsExpansionButton(
                weekId: week.id,
                sections: sections,
                expansion: $kickoffDayExpansion
            )
        }
    }
}

private enum PickemsKickoffGrouping {
    static func usesKickoffDaySections(
        games: [SlateGame],
        bowlWeek: WeekSummary?,
        bowlRules: GroupRules?
    ) -> Bool {
        let usesBowlChrome: Bool = {
            guard let bowlWeek, let bowlRules else { return false }
            return BowlPickListChrome.showsPickListChrome(week: bowlWeek, rules: bowlRules)
        }()
        if usesBowlChrome { return true }
        return BowlPickListChrome.kickoffDaySections(games: games).count > 1
    }
}

/// Comfortable cards stay separate. Dense rows share one rounded container with hairline dividers.
private struct PickemsGameList<Row: View>: View {
    let games: [SlateGame]
    var sectionGroupingGames: [SlateGame]
    var isDense: Bool
    var comfortableSpacing: CGFloat = 10
    var comfortableHorizontalPadding: CGFloat = PickemsSpacing.md
    var denseHorizontalPadding: CGFloat = 16
    var bowlWeek: WeekSummary?
    var bowlRules: GroupRules?
    @Binding var dayExpansion: KickoffDaySectionExpansion
    var draftPicks: [String: String] = [:]
    var revealedPicksByGameId: [String: RevealedGamePicks] = [:]
    var allPicks: [UserPick] = []
    var filteredEmptyMessage: String? = nil
    let row: (SlateGame) -> Row

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.calendar) private var calendar

    private var usesDense: Bool {
        isDense && !dynamicTypeSize.isAccessibilitySize
    }

    private var usesBowlChrome: Bool {
        guard let bowlWeek, let bowlRules else { return false }
        return BowlPickListChrome.showsPickListChrome(week: bowlWeek, rules: bowlRules)
    }

    private var kickoffSections: [BowlPickListChrome.KickoffDaySection] {
        BowlPickListChrome.kickoffDaySections(games: games)
    }

    private var usesKickoffDaySections: Bool {
        PickemsKickoffGrouping.usesKickoffDaySections(
            games: sectionGroupingGames,
            bowlWeek: bowlWeek,
            bowlRules: bowlRules
        )
    }

    var body: some View {
        Group {
            if games.isEmpty, let filteredEmptyMessage {
                Text(filteredEmptyMessage)
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, comfortableHorizontalPadding)
                    .accessibilityLabel(filteredEmptyMessage)
            } else if usesKickoffDaySections {
                kickoffDayGroupedList
            } else if usesDense {
                flatGameStack(games)
                    .background(PickemsColors.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(PickemsColors.hairline, lineWidth: 1)
                    )
                    .padding(.horizontal, denseHorizontalPadding)
            } else {
                flatGameStack(games)
            }
        }
        .animation(.snappy, value: usesDense)
    }

    private var kickoffDayGroupedList: some View {
        let weekId = bowlWeek?.id ?? ""
        let now = Date()
        return VStack(spacing: usesDense ? 14 : comfortableSpacing + 4) {
            ForEach(kickoffSections) { section in
                let sectionKey = KickoffDaySectionExpansion.sectionKey(weekId: weekId, dayKey: section.dayKey)
                let gameDay = section.games[0].kickoff
                let expanded = dayExpansion.isExpanded(
                    sectionKey: sectionKey,
                    gameDay: gameDay,
                    now: now,
                    calendar: calendar
                )
                let picked = section.games.filter { draftPicks[$0.id] != nil }.count
                VStack(spacing: usesDense ? 6 : comfortableSpacing) {
                    BowlKickoffDayHeader(
                        title: section.title,
                        gameCount: section.games.count,
                        pickedCount: draftPicks.isEmpty ? nil : picked,
                        isExpanded: expanded
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            dayExpansion.toggle(
                                sectionKey: sectionKey,
                                gameDay: gameDay,
                                now: now,
                                calendar: calendar
                            )
                        }
                    }
                    .padding(.horizontal, usesDense ? denseHorizontalPadding : comfortableHorizontalPadding)
                    if expanded {
                        if usesDense {
                            flatGameStack(section.games)
                                .background(PickemsColors.cardBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(PickemsColors.hairline, lineWidth: 1)
                                )
                                .padding(.horizontal, denseHorizontalPadding)
                        } else {
                            flatGameStack(section.games)
                        }
                    }
                }
            }
        }
    }

    private func flatGameStack(_ games: [SlateGame]) -> some View {
        VStack(spacing: usesDense ? 0 : comfortableSpacing) {
            ForEach(Array(games.enumerated()), id: \.element.id) { index, game in
                VStack(spacing: 0) {
                    if usesBowlChrome, let week = bowlWeek,
                       let tally = bowlLiveTally(for: game, week: week) {
                        BowlLivePickTallyStrip(tally: tally)
                            .padding(.horizontal, usesDense ? denseHorizontalPadding : 0)
                    }
                    row(game)
                        .padding(.horizontal, usesDense ? 0 : comfortableHorizontalPadding)
                        .id(focusedGameRowId(game.id))
                    if usesDense, index < games.count - 1 {
                        Divider().overlay(PickemsColors.hairline)
                    }
                }
            }
        }
    }

    private func bowlLiveTally(for game: SlateGame, week: WeekSummary) -> BowlPickListChrome.LiveSideTally? {
        let revealed = revealedPicksByGameId[game.id]
        guard BowlPickListChrome.shouldShowLiveTally(game: game, week: week, revealed: revealed) else {
            return nil
        }
        return BowlPickListChrome.liveSideTally(
            game: game,
            revealed: revealed,
            allPicks: allPicks,
            week: week
        )
    }
}
