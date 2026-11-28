import SwiftUI

/// Weekly commissioner tools. These used to live on Selections / Pickems / Leagues.
struct CommissionerWeekAdminSections: View {
    @Environment(AppState.self) private var appState
    @Environment(\.themePalette) private var theme

    /// League this Settings screen was opened on. Live week, slate, and members
    /// are read only while their listeners are still on this id.
    let group: PickemGroup
    let present: (CommissionerSheetRequest) -> Void
    var onReopenSelectionsConfirmed: (WeekSummary) -> Void = { _ in }
    /// Pickems admin push. The route lives on Settings, not on this row, so a
    /// member-list snapshot cannot pop the screen.
    var managePicks: (GroupMember, WeekSummary, [SlateGame]) -> Void = { _, _, _ in }
    /// Hub chevron — full member list on a sub-page, not inline on the hub.
    var openManagePickemsHub: (WeekSummary) -> Void = { _ in }
    var highlightedSearchRow: CommissionerSettingsSearchIndex.RowID?
    @Binding var userChosenWeekId: String?

    init(
        group: PickemGroup,
        present: @escaping (CommissionerSheetRequest) -> Void,
        onReopenSelectionsConfirmed: @escaping (WeekSummary) -> Void = { _ in },
        managePicks: @escaping (GroupMember, WeekSummary, [SlateGame]) -> Void = { _, _, _ in },
        openManagePickemsHub: @escaping (WeekSummary) -> Void = { _ in },
        highlightedSearchRow: CommissionerSettingsSearchIndex.RowID? = nil,
        userChosenWeekId: Binding<String?>
    ) {
        self.group = group
        self.present = present
        self.onReopenSelectionsConfirmed = onReopenSelectionsConfirmed
        self.managePicks = managePicks
        self.openManagePickemsHub = openManagePickemsHub
        self.highlightedSearchRow = highlightedSearchRow
        _userChosenWeekId = userChosenWeekId
    }

    private var picksVM: PicksViewModel { appState.picksViewModel }
    private var groupId: String { group.id }
    private var week: WeekSummary? { adminWeek }
    private var pinnedMembers: [GroupMember] {
        guard appState.groupService.membersGroupId == groupId else { return [] }
        return appState.groupService.members
    }
    private var pinnedSlate: [SlateGame] {
        CommissionerPinnedLeague.slate(
            pinnedGroupId: groupId,
            observingGroupId: appState.pickService.observingGroupId,
            live: appState.pickService.slateGames,
            captured: []
        )
    }
    private var pinnedNominations: [Nomination] {
        guard appState.pickService.observingGroupId == groupId else { return [] }
        return appState.pickService.nominations
    }
    private var uniqueGames: Int {
        Set(pinnedNominations.map(\.espnEventId) + pinnedSlate.map(\.espnEventId)).count
    }

    private var observedWeek: WeekSummary? {
        guard appState.groupService.currentWeekGroupId == groupId else { return nil }
        return appState.groupService.currentWeek
    }

    /// One source of truth for chip highlight and admin section body.
    private var adminWeek: WeekSummary? {
        let service = appState.groupService
        return CommissionerAdminWeekSelection.displayedWeek(
            userChosenWeekId: userChosenWeekId,
            observedWeek: observedWeek,
            commissionerWeeks: service.commissionerAvailableWeeks,
            weeksBelongToPin: service.commissionerAvailableWeeksBelong(to: groupId)
        )
    }

    private var adminWeekReadyForWrites: Bool {
        CommissionerAdminWeekSelection.adminWeekReadyForWrites(
            adminWeekId: adminWeek?.id,
            groupObservedWeekId: observedWeek?.id,
            pickObservingGroupId: appState.pickService.observingGroupId,
            pickObservedWeekId: appState.pickService.observedWeekId,
            settingsGroupId: groupId
        )
    }

    var body: some View {
        let chipState = resolvedWeekChipBarState()
        Group {
            weekStatusSections(chipState: chipState)
            tiesSection
        }
    }

    private func resolvedWeekChipBarState() -> CommissionerPinnedLeague.WeekChipBarState {
        let service = appState.groupService
        let weeks = service.commissionerAvailableWeeks
        return CommissionerPinnedLeague.WeekChipBarState.resolve(
            belongsToPin: service.commissionerAvailableWeeksBelong(to: groupId),
            availableWeeks: weeks
        )
    }

    private var activeESPNWeekId: String? {
        CommissionerPinnedLeague.activeChipWeekId(
            espnWeekId: appState.groupService.activeWeekId(
                rules: appState.groupService.groups.first { $0.id == groupId }?.rules
            ),
            pinnedWeekId: week?.id
        )
    }

    private static let thisWeekFooter =
        "Switching weeks also switches Selections and Pickems."

    /// Match Pickems tab chip insets (20pt) while letting the horizontal scroller breathe edge-to-edge in the List.
    private static let weekChipHorizontalPadding: CGFloat = 20

    private static let weekChipListRowInsets = EdgeInsets(top: 10, leading: 0, bottom: 4, trailing: 0)

    private static let lockEarlyBlockedFooter =
        "Add at least one game to the slate before you can lock selections early and start Pickems."

    @ViewBuilder
    private func weekStatusSections(chipState: CommissionerPinnedLeague.WeekChipBarState) -> some View {
        if let week {
            weekStatusPrimarySection(week, chipState: chipState)
            weekStatusDestructiveCapsuleSection(week)
            weekStatusManageSection(week)
        } else {
            switch chipState {
            case .loading:
                Section {
                    weekChipBarLoadingRow
                } header: {
                    Text("This Week")
                } footer: {
                    Text(Self.thisWeekFooter)
                }
            case .empty:
                Section {
                    Text("No active week.")
                        .foregroundStyle(PickemsColors.textSecondary)
                        .listRowBackground(PickemsColors.cardBackground)
                } header: {
                    Text("This Week")
                } footer: {
                    Text(Self.thisWeekFooter)
                }
            case .ready:
                Section {
                    weekChipBar(chipState: chipState)
                } header: {
                    Text("This Week")
                } footer: {
                    Text(Self.thisWeekFooter)
                }
            }
        }
    }

    private var weekChipBarLoadingRow: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .modifier(weekChipListRowChrome)
            .accessibilityLabel("Loading weeks")
    }

    @ViewBuilder
    private func weekChipBar(chipState: CommissionerPinnedLeague.WeekChipBarState) -> some View {
        switch chipState {
        case .loading:
            weekChipBarLoadingRow
        case .empty:
            EmptyView()
        case .ready(let weeks):
            WeekChipBar(
                weeks: weeks,
                selectedWeekId: adminWeek?.id,
                activeWeekId: activeESPNWeekId,
                dateRangeLabel: { appState.groupService.dateRangeLabel(for: $0.id) },
                accessibilityHint: "Admin this week. Also switches Selections and Pickems.",
                showsCaption: false,
                horizontalPadding: Self.weekChipHorizontalPadding,
                scrollWhenWeekListChanges: WeekChipBarScrollSync.shouldScrollOnWeekListChange(
                    userHasChosenWeek: userChosenWeekId != nil
                )
            ) { selected in
                selectAdminWeek(selected)
            }
            .modifier(weekChipListRowChrome)
        }
    }

    private var weekChipListRowChrome: WeekChipListRowChrome {
        WeekChipListRowChrome(insets: Self.weekChipListRowInsets)
    }

    @ViewBuilder
    private func weekStatusPrimarySection(
        _ week: WeekSummary,
        chipState: CommissionerPinnedLeague.WeekChipBarState
    ) -> some View {
        Section {
            weekChipBar(chipState: chipState)

            LabeledContent("Status", value: week.status.rawValue.capitalized)
                .listRowBackground(PickemsColors.cardBackground)

            if adminWeekReadyForWrites, !week.skipsSelection {
                selectionDeadlineRow(week)
            }
        } header: {
            HStack {
                Text("This Week")
                Spacer()
                HelpInfoButton(topic: PickemsHelp.commissionerSettings, size: .caption)
            }
        }
    }

    @ViewBuilder
    private func weekStatusDestructiveCapsuleSection(_ week: WeekSummary) -> some View {
        if week.status == .selection, !week.skipsSelection, adminWeekReadyForWrites {
            if week.isSelectionDeadlinePassed {
                if uniqueGames > 0 {
                    Section {
                        openWithGamesRow(week: week, uniqueGames: uniqueGames)
                    }
                }
            } else if uniqueGames > 0 {
                Section {
                    lockSelectionsStartPickemsRow(week: week)
                }
            } else {
                Section {
                    Text(Self.lockEarlyBlockedFooter)
                        .font(.subheadline)
                        .foregroundStyle(PickemsColors.textSecondary)
                        .listRowBackground(PickemsColors.cardBackground)
                }
            }
        }
    }

    @ViewBuilder
    private func weekStatusManageSection(_ week: WeekSummary) -> some View {
        Section {
            if adminWeekReadyForWrites {
                if week.status == .selection, !week.skipsSelection, week.isSelectionDeadlinePassed {
                    let target = group.rules.expectedSlateSize(
                        memberCount: max(group.memberCount, 1)
                    )
                    if uniqueGames < target {
                        Button("Fill Remaining Games") {
                            appState.picksViewModel.selectionBrowseIntent = .own
                            present(.adminGameBrowse(week))
                        }
                        .listRowBackground(PickemsColors.cardBackground)
                    }
                } else if !week.skipsSelection, WeekTransition.canReopenSelections(week) {
                    reopenSelectionsRow(week)
                }

                skipSelectionsRow(week)
                if WeekTransition.arePickemsOpen(week) {
                    pickemsDeadlineRow(week)
                }
                weekManageRows(week)
                managePickemsChevronRow(week)
            }
        } footer: {
            Text(Self.thisWeekFooter)
        }
    }

    @ViewBuilder
    private func skipSelectionsRow(_ week: WeekSummary) -> some View {
        if let pickAllTitle = picksVM.pickAllEligibleButtonTitle(week: week, appState: appState),
           CommissionerWeekActionEligibility.showsSkipSelections(
               buttonTitle: pickAllTitle,
               canOperateWeek: appState.canOperateWeek
           ) {
            let skipDisabled = picksVM.isSkippingSelections
            Button {
                Task {
                    do {
                        try await picksVM.skipSelectionsPickAllEligible(
                            groupId: groupId,
                            week: week,
                            appState: appState
                        )
                        await appState.refreshLeagueData()
                    } catch {
                        appState.pickService.errorMessage = error.localizedDescription
                    }
                }
            } label: {
                if skipDisabled {
                    HStack {
                        ProgressView()
                        Text(pickAllTitle)
                    }
                } else {
                    commissionerPhaseActionCapsuleLabel(pickAllTitle)
                }
            }
            .disabled(skipDisabled)
            .commissionerSearchHighlight(.thisWeekSkipSelections, active: highlightedSearchRow)
            .buttonStyle(.plain)
            .modifier(phaseActionRowStyle)
            .accessibilityLabel(pickAllTitle)
        }
    }

    @ViewBuilder
    private func managePickemsChevronRow(_ week: WeekSummary) -> some View {
        if adminWeekReadyForWrites, WeekTransition.arePickemsOpen(week) {
            let submissions = appState.pickService.observingGroupId == groupId
                ? appState.pickService.submissions
                : []
            CommissionerAdminRow(
                title: "Manage Pickems",
                systemImage: "person.crop.circle",
                summary: CommissionerAdminSummary.pickems(
                    members: pinnedMembers,
                    submissions: submissions,
                    slateSize: pinnedSlate.count
                ),
                hint: "Opens each member's Pickems to change them."
            ) {
                openManagePickemsHub(week)
            }
            .commissionerSearchHighlight(.thisWeekManagePickems, active: highlightedSearchRow)
        }
    }

    private func selectAdminWeek(_ selected: WeekSummary) {
        guard selected.id != week?.id else { return }
        userChosenWeekId = selected.id
        PickemsHaptics.selection()
        appState.selectObservedWeek(selected)
    }

    private static let destructiveActionVerticalInset: CGFloat = 8

    private static let destructiveActionRowInsets = EdgeInsets(
        top: destructiveActionVerticalInset,
        leading: 20,
        bottom: destructiveActionVerticalInset,
        trailing: 20
    )

    private func commissionerPhaseActionCapsuleLabel(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .foregroundStyle(theme.onAccent)
            .background(theme.accent)
            .clipShape(Capsule())
    }

    private var phaseActionRowStyle: DestructiveWeekActionRowStyle {
        DestructiveWeekActionRowStyle(insets: Self.destructiveActionRowInsets)
    }

    private func lockSelectionsStartPickemsRow(week: WeekSummary) -> some View {
        AnchoredActionConfirm(
            title: OpenWeekEarlyPrompt.earlyConfirmTitle,
            message: OpenWeekEarlyPrompt.earlyConfirmMessage,
            confirmTitle: OpenWeekEarlyPrompt.earlyButtonTitle,
            destructive: true,
            onConfirm: {
                picksVM.openWeekWithCurrentSlate(
                    groupId: groupId,
                    week: week,
                    rules: group.rules,
                    appState: appState
                )
            }
        ) {
            commissionerPhaseActionCapsuleLabel(OpenWeekEarlyPrompt.earlyButtonTitle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(OpenWeekEarlyPrompt.earlyAccessibilityLabel)
        .modifier(phaseActionRowStyle)
    }

    private func openWithGamesRow(week: WeekSummary, uniqueGames: Int) -> some View {
        let title = OpenWeekEarlyPrompt.openWithGamesButtonTitle(uniqueGames: uniqueGames)
        return AnchoredActionConfirm(
            title: OpenWeekEarlyPrompt.openWithGamesConfirmTitle(uniqueGames: uniqueGames),
            message: OpenWeekEarlyPrompt.openWithGamesConfirmMessage,
            confirmTitle: title,
            destructive: true,
            onConfirm: {
                picksVM.openWeekWithCurrentSlate(
                    groupId: groupId,
                    week: week,
                    rules: group.rules,
                    appState: appState
                )
            }
        ) {
            commissionerPhaseActionCapsuleLabel(title)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(OpenWeekEarlyPrompt.openWithGamesAccessibilityLabel(uniqueGames: uniqueGames))
        .modifier(phaseActionRowStyle)
    }

    @ViewBuilder
    private func reopenSelectionsRow(_ week: WeekSummary) -> some View {
        let reopenDisabled = picksVM.isReopeningSelections
        AnchoredActionConfirm(
            title: ReopenSelectionsPrompt.title,
            message: ReopenSelectionsPrompt.message,
            confirmTitle: ReopenSelectionsPrompt.confirmTitle,
            destructive: false,
            onConfirm: { confirmReopenSelections(week) }
        ) {
            if reopenDisabled {
                HStack {
                    ProgressView()
                    Text("Reopen Selections…")
                }
            } else {
                Text("Reopen Selections")
            }
        }
        .disabled(reopenDisabled)
        .foregroundStyle(theme.accent)
        .commissionerSearchHighlight(.thisWeekReopenSelections, active: highlightedSearchRow)
    }

    private func confirmReopenSelections(_ tappedWeek: WeekSummary) {
        guard let liveWeek = pinnedWeek(matching: tappedWeek.id),
              ReopenSelectionsPrompt.confirmWriteTarget(
                  settingsGroupId: groupId,
                  pinnedWeekId: tappedWeek.id,
                  liveWeek: liveWeek
              ) != nil else {
            appState.pickService.errorMessage = ReopenSelectionsPrompt.weekUnavailableMessage
            PickemsHaptics.warning()
            return
        }
        onReopenSelectionsConfirmed(liveWeek)
    }

    private func pinnedWeek(matching weekId: String) -> WeekSummary? {
        guard appState.groupService.currentWeekGroupId == groupId else { return nil }
        if let current = appState.groupService.currentWeek, current.id == weekId {
            return current
        }
        guard appState.groupService.commissionerAvailableWeeksBelong(to: groupId) else { return nil }
        return appState.groupService.commissionerAvailableWeeks.first { $0.id == weekId }
    }

    // MARK: - Selections / Slate rows

    private var canManageSelections: Bool {
        guard let week else { return false }
        return WeekTransition.commissionerCanManageSelections(week) && week.selectionMode == .member
    }

    private func canShowSlate(_ week: WeekSummary) -> Bool {
        !pinnedDisplaySlate.isEmpty
            && (WeekTransition.isSlateEditable(week) || week.status == .selection)
    }

    private var pinnedDisplaySlate: [SlateGame] {
        guard appState.pickService.observingGroupId == groupId else { return [] }
        return appState.pickService.displaySlateGames
    }

    @ViewBuilder
    private func weekManageRows(_ week: WeekSummary) -> some View {
        if canManageSelections {
            CommissionerAdminRow(
                title: "Selections",
                systemImage: "checklist",
                summary: CommissionerAdminSummary.selections(
                    memberIds: pinnedMembers.map(\.id),
                    nominations: pinnedNominations,
                    perMember: selectionsPerMember
                ),
                hint: "Opens each member's Selections to change them."
            ) {
                present(.selections(week))
            }
            .commissionerSearchHighlight(.thisWeekSelections, active: highlightedSearchRow)
        }
        if canShowSlate(week) {
            CommissionerAdminRow(
                title: "Slate",
                systemImage: "list.bullet.rectangle",
                summary: CommissionerAdminSummary.slate(gameCount: pinnedDisplaySlate.count),
                hint: "Opens the slate to edit spreads or remove a Selection."
            ) {
                present(.slate(week))
            }
            .commissionerSearchHighlight(.thisWeekSlate, active: highlightedSearchRow)
        }
    }

    private func tieGroupTitle(_ group: [StandingEntry]) -> String {
        let count = group.count
        let records = Set(group.map { "\($0.weeklyWins)–\($0.weeklyLosses)" })
        if records.count == 1, let record = records.first {
            return "\(count) tied at \(record)"
        }
        let wins = group.first?.weeklyWins ?? 0
        return "\(count) tied at \(wins) win\(wins == 1 ? "" : "s")"
    }

    /// Rolling weeks only. Non-rolling weeks use `pickemsDeadlineRow`.
    private func rollingPickDeadlineButtonTitle(_ week: WeekSummary) -> String {
        if WeekTransition.arePicksFullyLocked(week) {
            return "Lock remaining / Reopen"
        }
        return "Lock remaining games"
    }

    @ViewBuilder
    private func selectionDeadlineRow(_ week: WeekSummary) -> some View {
        let rules = group.rules
        switch CommissionerSelectionDeadlineRow.resolve(week: week, rules: rules) {
        case .editor(let summary):
            let counting = SelectionDeadlineDisplayResolver.resolve(week: week, rules: rules)?.isCountingDown == true
            selectionDeadlineEditor(
                summary: summary,
                systemImage: counting ? "clock" : "lock",
                week: week
            )
        case .setPrompt:
            setSelectionDeadlineButton(week)
        case .hidden:
            EmptyView()
        }
    }

    private func selectionDeadlineEditor(summary: String, systemImage: String, week: WeekSummary) -> some View {
        CommissionerAdminRow(
            title: "Selection Deadline",
            systemImage: systemImage,
            summary: summary,
            hint: "Opens the Selection deadline editor."
        ) {
            present(.selectionDeadline(week))
        }
        .commissionerSearchHighlight(.thisWeekSelectionDeadline, active: highlightedSearchRow)
    }

    private func setSelectionDeadlineButton(_ week: WeekSummary) -> some View {
        Button("Set Selection Deadline") {
            present(.selectionDeadline(week))
        }
        .commissionerSearchHighlight(.thisWeekSelectionDeadline, active: highlightedSearchRow)
    }

    @ViewBuilder
    private func pickemsDeadlineRow(_ week: WeekSummary) -> some View {
        if week.status == .locked {
            reopenPickemsButton(week)
        } else if week.isRollingLock {
            rollingPickemsDeadlineButton(week)
        } else if let summary = pickemsDeadlineSummary(week) {
            pickemsDeadlineAdminRow(summary, week: week)
        } else {
            setPickemsDeadlineButton(week)
        }
    }

    private func pickemsDeadlineSummary(_ week: WeekSummary) -> String? {
        let locked = WeekTransition.arePicksFullyLocked(week)
        return CommissionerAdminSummary.deadlineValue(week.pickDeadline, locked: locked)
    }

    private func pickemsDeadlineAdminRow(_ summary: String, week: WeekSummary) -> some View {
        CommissionerAdminRow(
            title: "Pickems Deadline",
            systemImage: "lock",
            summary: summary,
            hint: "Opens the Pickems deadline editor to change, extend, or unlock it."
        ) {
            present(.pickDeadline(week))
        }
        .commissionerSearchHighlight(.thisWeekPickemsDeadline, active: highlightedSearchRow)
    }

    private func reopenPickemsButton(_ week: WeekSummary) -> some View {
        Button("Reopen Pickems") {
            present(.pickDeadline(week))
        }
        .commissionerSearchHighlight(.thisWeekReopenPickems, active: highlightedSearchRow)
    }

    private func rollingPickemsDeadlineButton(_ week: WeekSummary) -> some View {
        Button(rollingPickDeadlineButtonTitle(week)) {
            present(.pickDeadline(week))
        }
        .foregroundStyle(theme.accent)
        .commissionerSearchHighlight(.thisWeekLockRemaining, active: highlightedSearchRow)
    }

    private func setPickemsDeadlineButton(_ week: WeekSummary) -> some View {
        Button("Set Pickems Deadline") {
            present(.pickDeadline(week))
        }
        .commissionerSearchHighlight(.thisWeekPickemsDeadline, active: highlightedSearchRow)
    }

    @ViewBuilder
    private var tiesSection: some View {
        if let week, adminWeekReadyForWrites, ScoringEngine.canShowCommissionerTieBreak(
            week: week,
            games: pinnedSlate,
            tieBreaker: group.rules.tieBreaker
        ) {
            let groups = ScoringEngine.unresolvedWeeklyTieGroups(
                from: appState.rankedStandings(weekly: true)
            )
            if !groups.isEmpty {
                Section {
                    ForEach(groups, id: \.tieGroupId) { group in
                        Button {
                            present(.rankTies(TieRankDraft(entries: group), week))
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tieGroupTitle(group))
                                        .foregroundStyle(PickemsColors.textPrimary)
                                    Text(LeagueWeekRecapGenerator.joinNames(group.map(\.displayName)))
                                        .font(.caption)
                                        .foregroundStyle(PickemsColors.textSecondary)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 8)
                                Text("Rank")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            "\(tieGroupTitle(group)), \(LeagueWeekRecapGenerator.joinNames(group.map(\.displayName))). Rank."
                        )
                        .accessibilityHint("Opens a list. Drag to set This Week order, then save.")
                        .commissionerSearchHighlight(.thisWeekResolveTies, active: highlightedSearchRow)
                    }
                } header: {
                    HStack {
                        Text("Resolve Ties")
                        Spacer()
                        HelpInfoButton(topic: PickemsHelp.tieBreaker, size: .caption)
                    }
                } footer: {
                    Text("Ranks this week only. Head-to-head leagues break ties automatically.")
                }
            }
        }
    }

    private var selectionsPerMember: Int {
        let weekValue = week?.selectionsPerMember ?? 0
        if weekValue > 0 { return weekValue }
        return max(group.rules.selectionsPerMember, 1)
    }
}

private struct WeekChipListRowChrome: ViewModifier {
    let insets: EdgeInsets

    func body(content: Content) -> some View {
        content
            .buttonStyle(.borderless)
            .listRowInsets(insets)
            .listRowBackground(PickemsColors.cardBackground)
            .listRowSeparator(.hidden)
    }
}

private struct DestructiveWeekActionRowStyle: ViewModifier {
    let insets: EdgeInsets

    func body(content: Content) -> some View {
        content
            .listRowInsets(insets)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

private extension [StandingEntry] {
    var tieGroupId: String {
        map(\.id).sorted().joined(separator: "|")
    }
}