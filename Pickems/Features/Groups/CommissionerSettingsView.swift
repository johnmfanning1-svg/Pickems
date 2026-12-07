import SwiftUI

struct CommissionerSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.themePalette) private var theme
    @Environment(\.dismiss) private var dismiss

    /// Pinned for this presentation. Snapshots update `group`; they do not
    /// change this id, so `@State` route survives a Firestore refresh.
    let groupId: String
    @State private var fallbackGroup: PickemGroup
    @State private var rules: GroupRules
    @State private var isPublic: Bool
    @State private var commissionerOnlyInvites: Bool
    @State private var groupName: String
    @State private var isSaving = false
    @State private var showCloseSeasonConfirm = false
    @State private var showSeasonScopeSwitchConfirm = false
    @State private var closeSeasonError: String?

    @State private var isEditingCode = false
    @State private var customCode = ""
    @State private var isUpdatingCode = false
    @State private var identityError: String?
    @State private var route: CommissionerSheet?
    /// Manage Pickems push. Ids only — a member snapshot must not pop it.
    @State private var picksRoute: CommissionerPicksRoute?
    @State private var categoryRoute: CommissionerSettingsHubCopy.Category?
    @State private var managePickemsHubRoute: CommissionerManagePickemsHubRoute?
    @State private var rulesBaseline = CommissionerRulesSave.Snapshot(
        groupName: "",
        isPublic: false,
        commissionerOnlyInvites: false,
        rules: .default
    )
    @State private var capturedPicksMember: GroupMember?
    @State private var capturedPicksWeek: WeekSummary?
    @State private var capturedPicksSlate: [SlateGame] = []
    @State private var scoringSwitch: CommissionerScoringSwitch
    @State private var isSwitchingToRolling = false
    @State private var rollingPromptWeek: WeekSummary?
    @State private var rollingStatus: String?
    @State private var rollingError: String?
    @State private var coordinatorError: String?
    @State private var settingsSearchText = ""
    @State private var searchHighlightRow: CommissionerSettingsSearchIndex.RowID?
    @State private var retainSearchHighlightOnQueryClear = false
    @State private var adminUserChosenWeekId: String?

    @FocusState private var codeFieldFocused: Bool

    init(groupId: String, seed: PickemGroup) {
        self.groupId = groupId
        _fallbackGroup = State(initialValue: seed)
        _rules = State(initialValue: seed.rules)
        _isPublic = State(initialValue: seed.isPublic)
        _commissionerOnlyInvites = State(initialValue: seed.commissionerOnlyInvites == true)
        _groupName = State(initialValue: seed.name)
        _scoringSwitch = State(initialValue: CommissionerScoringSwitch())
        let baseline = CommissionerRulesSave.snapshot(from: seed)
        _rulesBaseline = State(initialValue: baseline)
    }

    /// Live league when it is still this presentation. Otherwise the last
    /// copy we had, so a nil flicker cannot blank the form.
    private var group: PickemGroup {
        if let live = appState.groupService.selectedGroup, live.id == groupId { return live }
        if let listed = appState.groupService.groups.first(where: { $0.id == groupId }) { return listed }
        return fallbackGroup
    }

    private var liveGroup: PickemGroup { group }

    private var seasonYearToClose: Int {
        appState.groupService.cfbWeek?.seasonYear
            ?? appState.groupService.currentWeek?.seasonYear
            ?? Calendar.current.component(.year, from: Date())
    }

    private var seasonAlreadyClosed: Bool {
        appState.groupService.seasonArchives.contains { $0.seasonYear == seasonYearToClose }
    }

    private var visibilityFooter: String {
        isPublic ? LeagueVisibility.publicSettingsFooter : LeagueVisibility.privateSettingsFooter
    }

    // `body` is split into small pieces on purpose: as one expression (every section,
    // alert and sheet inline) it hit "unable to type-check this expression in
    // reasonable time" in Release archives after the rolling-lock section landed.
    var body: some View {
        NavigationStack {
            settingsFormWithSeasonAlerts
                .navigationDestination(item: $picksRoute) { (route: CommissionerPicksRoute) in
                    managePicksDestination(route)
                }
                .navigationDestination(item: $categoryRoute) { (category: CommissionerSettingsHubCopy.Category) in
                    categoryDestination(category)
                }
                .navigationDestination(item: $managePickemsHubRoute) { (hub: CommissionerManagePickemsHubRoute) in
                    managePickemsHubDestination(hub)
                }
                .task { await openPendingDeadlineEditor() }
                .task { await loadCommissionerWeekContext() }
                .onChange(of: groupId) { (previous: String, next: String) in
                    route = CommissionerSheetStability.routeAfterGroupRefresh(
                        route: route,
                        previousGroupId: previous,
                        groupId: next
                    )
                    picksRoute = CommissionerSheetStability.routeAfterGroupRefresh(
                        route: picksRoute,
                        previousGroupId: previous,
                        groupId: next
                    )
                }
                .onChange(of: categoryRoute) { previous, next in
                    if previous != nil, next == nil {
                        searchHighlightRow = nil
                    }
                }
                .onChange(of: settingsSearchText) { _, newValue in
                    guard newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    if retainSearchHighlightOnQueryClear {
                        retainSearchHighlightOnQueryClear = false
                    } else {
                        searchHighlightRow = nil
                    }
                }
        }
        // On the stack, not the alert chain. Several `.alert`s on the same
        // view as `.sheet` dismiss the sheet when a listener refreshes them.
        .sheet(item: $route) { (r: CommissionerSheet) in
            routeContent(r)
        }
        .interactiveDismissDisabled(hasUnsavedRulesEdits)
    }

    // MARK: - Form

    private var isSearchingSettings: Bool {
        !settingsSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var settingsForm: some View {
        ScrollViewReader { scrollProxy in
            Form {
                settingsPickErrorSection
                pinnedWeekAdminSections
                settingsHubOrSearchBody
            }
            .scrollContentBackground(.hidden)
            .pickemsScreenBackground()
            .navigationTitle(appState.isCommissioner ? "Commissioner Settings" : "Week Operations")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $settingsSearchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search settings and week actions"
            )
            .toolbar { settingsToolbar }
            .onChange(of: liveGroup.rules) { _, newRules in
                syncFromLiveIfClean(liveRules: newRules)
            }
            .onChange(of: liveGroup.name) { _, _ in syncFromLiveIfClean(liveRules: liveGroup.rules) }
            .onChange(of: liveGroup.isPublic) { _, _ in syncFromLiveIfClean(liveRules: liveGroup.rules) }
            .onChange(of: liveGroup.commissionerOnlyInvites) { _, _ in
                syncFromLiveIfClean(liveRules: liveGroup.rules)
            }
            .onChange(of: observedSettingsWeekId) { _, observedId in
                if CommissionerAdminWeekSelection.shouldClearUserChosenWeek(
                    observedWeekId: observedId,
                    userChosenWeekId: adminUserChosenWeekId
                ) {
                    adminUserChosenWeekId = nil
                }
            }
            .onChange(of: groupId) { _, _ in
                adminUserChosenWeekId = nil
            }
            .task(id: searchHighlightRow) {
                guard let row = searchHighlightRow else { return }
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                scrollProxy.scrollTo(row, anchor: .center)
            }
        }
    }

    private var observedSettingsWeekId: String? {
        guard appState.groupService.currentWeekGroupId == groupId else { return nil }
        return appState.groupService.currentWeek?.id
    }

    @ViewBuilder
    private var settingsPickErrorSection: some View {
        if let pickError = appState.pickService.errorMessage {
            Section {
                ContextualTipBanner(icon: "exclamationmark.triangle.fill", message: pickError)
                    .listRowBackground(PickemsColors.cardBackground)
            }
        }
    }

    @ViewBuilder
    private var pinnedWeekAdminSections: some View {
        if !isSearchingSettings {
            CommissionerWeekAdminSections(
                group: group,
                present: presentCommissionerSheet,
                onReopenSelectionsConfirmed: presentReopenSelectionDeadline,
                managePicks: { member, week, slate in
                    capturedPicksMember = member
                    capturedPicksWeek = week
                    capturedPicksSlate = slate
                    picksRoute = CommissionerPicksRoute(memberId: member.id, weekId: week.id)
                },
                openManagePickemsHub: { week in
                    managePickemsHubRoute = CommissionerManagePickemsHubRoute(weekId: week.id)
                },
                highlightedSearchRow: searchHighlightRow,
                userChosenWeekId: $adminUserChosenWeekId
            )
        }
    }

    @ViewBuilder
    private var settingsHubOrSearchBody: some View {
        if isSearchingSettings {
            settingsSearchResultsSection
        } else if appState.canOperateWeek, !appState.isCommissioner {
            coordinatorPickLockSection
        } else if appState.isCommissioner {
            hubCategorySection
            hubDangerZoneSection
        }
    }

    private var settingsSearchResultsSection: some View {
        let groups = CommissionerSettingsSearchIndex.groupedResults(
            query: settingsSearchText,
            isCommissioner: appState.isCommissioner,
            availableThisWeekRows: searchAvailableThisWeekRows
        )
        return Group {
            if groups.isEmpty {
                Section {
                    Text("No settings match \"\(settingsSearchText.trimmingCharacters(in: .whitespacesAndNewlines))\".")
                        .foregroundStyle(PickemsColors.textSecondary)
                        .listRowBackground(PickemsColors.cardBackground)
                }
            } else {
                ForEach(groups, id: \.area) { group in
                    Section(group.area) {
                        ForEach(group.results) { result in
                            Button {
                                openSearchResult(result)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(result.title)
                                        .foregroundStyle(PickemsColors.textPrimary)
                                    Text(result.breadcrumb)
                                        .font(.caption)
                                        .foregroundStyle(PickemsColors.textSecondary)
                                }
                            }
                            .listRowBackground(PickemsColors.cardBackground)
                        }
                    }
                }
            }
        }
    }

    private var settingsAdminWeek: WeekSummary? {
        let service = appState.groupService
        let observed = service.currentWeekGroupId == groupId ? service.currentWeek : nil
        return CommissionerAdminWeekSelection.displayedWeek(
            userChosenWeekId: adminUserChosenWeekId,
            observedWeek: observed,
            commissionerWeeks: service.commissionerAvailableWeeks,
            weeksBelongToPin: service.commissionerAvailableWeeksBelong(to: groupId)
        )
    }

    private var searchAvailableThisWeekRows: Set<CommissionerSettingsSearchIndex.RowID> {
        searchWeekAvailabilityRows()
    }

    private func searchWeekAvailabilityRows() -> Set<CommissionerSettingsSearchIndex.RowID> {
        let week = settingsAdminWeek
        let service = appState.groupService
        let observed = service.currentWeekGroupId == groupId ? service.currentWeek : nil
        let ready = CommissionerAdminWeekSelection.adminWeekReadyForWrites(
            adminWeekId: week?.id,
            groupObservedWeekId: observed?.id,
            pickObservingGroupId: appState.pickService.observingGroupId,
            pickObservedWeekId: appState.pickService.observedWeekId,
            settingsGroupId: groupId
        )
        var skipVisible = false
        if let week {
            let title = appState.picksViewModel.pickAllEligibleButtonTitle(week: week, appState: appState)
            skipVisible = CommissionerWeekActionEligibility.showsSkipSelections(
                buttonTitle: title,
                canOperateWeek: appState.canOperateWeek
            )
        }
        var canManageSelections = false
        var canShowSlate = false
        var resolveTies = false
        if let week {
            canManageSelections =
                WeekTransition.commissionerCanManageSelections(week) && week.selectionMode == .member
            let displaySlate = appState.pickService.observingGroupId == groupId
                ? appState.pickService.displaySlateGames
                : []
            canShowSlate = !displaySlate.isEmpty
                && (WeekTransition.isSlateEditable(week) || week.status == .selection)
            let slate = appState.pickService.observingGroupId == groupId
                ? appState.pickService.slateGames
                : []
            resolveTies = ready
                && ScoringEngine.canShowCommissionerTieBreak(
                    week: week,
                    games: slate,
                    tieBreaker: group.rules.tieBreaker
                )
                && !ScoringEngine.unresolvedWeeklyTieGroups(from: appState.rankedStandings(weekly: true)).isEmpty
        }
        let context = CommissionerSettingsSearchWeekAvailability.makeContext(
            week: week,
            group: group,
            adminWeekReadyForWrites: ready,
            canOperateWeek: appState.canOperateWeek,
            skipSelectionsVisible: skipVisible,
            canManageSelections: canManageSelections,
            canShowSlate: canShowSlate,
            resolveTiesVisible: resolveTies
        )
        return CommissionerSettingsSearchWeekAvailability.availableThisWeekRows(context)
    }

    private func openSearchResult(_ result: CommissionerSettingsSearchIndex.Result) {
        guard searchAvailableThisWeekRows.contains(result.rowID)
            || !CommissionerSettingsSearchWeekAvailability.thisWeekRowIDs.contains(result.rowID)
        else { return }
        searchHighlightRow = CommissionerSettingsSearchIndex.highlightRow(for: result)
        retainSearchHighlightOnQueryClear = true
        settingsSearchText = ""
        managePickemsHubRoute = nil
        picksRoute = nil
        if result.rowID == .weeklyLockMode, !appState.isCommissioner {
            categoryRoute = nil
        } else {
            switch result.destination {
            case .category(let category):
                categoryRoute = category
            case .thisWeek, .dangerZone:
                categoryRoute = nil
            }
        }
    }

    private var hubCategorySection: some View {
        let members = appState.groupService.membersGroupId == groupId
            ? appState.groupService.members
            : []
        return Section {
            hubCategoryRow(
                .league,
                summary: CommissionerSettingsHubCopy.leagueSummary(group: liveGroup)
            )
            hubCategoryRow(
                .scoringAndPicks,
                summary: CommissionerSettingsHubCopy.scoringSummary(rules: rules)
            )
            hubCategoryRow(
                .weeklyDefaults,
                summary: CommissionerSettingsHubCopy.weeklyDefaultsSummary(rules: rules)
            )
            hubCategoryRow(
                .membersAndRoles,
                summary: CommissionerSettingsHubCopy.membersAndRolesSummary(group: liveGroup, members: members)
            )
            hubCategoryRow(
                .bowlSeason,
                summary: CommissionerSettingsHubCopy.bowlSeasonSummary(rules: rules)
            )
        }
    }

    private func hubCategoryRow(_ category: CommissionerSettingsHubCopy.Category, summary: String) -> some View {
        Button {
            categoryRoute = category
        } label: {
            HStack(spacing: 12) {
                Text(category.title)
                    .foregroundStyle(PickemsColors.textPrimary)
                Spacer(minLength: 8)
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textSecondary.opacity(0.7))
            }
        }
        .listRowBackground(PickemsColors.cardBackground)
    }

    private var hubDangerZoneSection: some View {
        Section {
            closeSeasonRow
            if let closeSeasonError {
                Text(closeSeasonError)
                    .font(.caption)
                    .foregroundStyle(theme.accent)
                    .listRowBackground(PickemsColors.cardBackground)
            }
        } header: {
            HStack {
                Text("Danger Zone")
                Spacer()
                HelpInfoButton(topic: PickemsHelp.commissionerCloseSeason, size: .caption)
            }
        } footer: {
            Text("Archives final standings and resets season W–L.")
        }
    }

    private var currentDraftSnapshot: CommissionerRulesSave.Snapshot {
        CommissionerRulesSave.Snapshot(
            groupName: groupName,
            isPublic: isPublic,
            commissionerOnlyInvites: commissionerOnlyInvites,
            rules: rules
        )
    }

    private var hasUnsavedRulesEdits: Bool {
        CommissionerRulesSave.dirty(baseline: rulesBaseline, draft: currentDraftSnapshot).hasAny
    }

    @ViewBuilder
    private func categoryDestination(_ category: CommissionerSettingsHubCopy.Category) -> some View {
        Form {
            switch category {
            case .league:
                seasonFormatSection
                leagueIdentitySection
                visibilitySection
            case .scoringAndPicks:
                CommissionerScoringSection(
                    groupId: group.id,
                    rules: $rules,
                    model: scoringSwitch,
                    highlightedSearchRow: searchHighlightRow
                )
                tiesSection
            case .weeklyDefaults:
                slateConfigurationSection
                pickemsLockSection
            case .membersAndRoles:
                membersRowSection
                CoordinatorSettingsSection(
                    group: liveGroup,
                    errorMessage: coordinatorError,
                    highlightedSearchRow: searchHighlightRow,
                    onPick: { role in route = .coordinators(role) }
                )
            case .bowlSeason:
                CommissionerBowlSeasonSection(
                    group: liveGroup,
                    rules: $rules,
                    canEditMode: appState.isCommissioner,
                    leagueWeeks: appState.groupService.commissionerAvailableWeeks,
                    bowlSlateGames: bowlPoolSlateGames,
                    anyMemberPickOnBowlWeek: anyMemberPickOnBowlWeek,
                    bowlWeekDataObserved: bowlPoolWeekDataObserved,
                    highlightedSearchRow: searchHighlightRow,
                    present: presentCommissionerSheet
                )
            }
        }
        .scrollContentBackground(.hidden)
        .pickemsScreenBackground()
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { settingsToolbar }
    }

    @ViewBuilder
    private func managePickemsHubDestination(_ hub: CommissionerManagePickemsHubRoute) -> some View {
        if let week = picksWeek(hub.weekId) {
            CommissionerManagePickemsHubView(
                groupId: groupId,
                week: week,
                present: { presentCommissionerSheet($0) },
                managePicks: { member, week, slate in
                    capturedPicksMember = member
                    capturedPicksWeek = week
                    capturedPicksSlate = slate
                    picksRoute = CommissionerPicksRoute(memberId: member.id, weekId: week.id)
                }
            )
            .pickemsEnvironment(appState)
        } else {
            ContentUnavailableView(
                "Pickems Unavailable",
                systemImage: "calendar.badge.exclamationmark",
                description: Text("That week is no longer available.")
            )
        }
    }

    private func syncFromLiveIfClean(liveRules: GroupRules) {
        guard !hasUnsavedRulesEdits else {
            CommissionerRulesSave.syncImmediateFieldsFromLive(draft: &rules, live: liveRules)
            return
        }
        rulesBaseline = CommissionerRulesSave.snapshot(from: liveGroup)
        groupName = liveGroup.name
        isPublic = liveGroup.isPublic
        commissionerOnlyInvites = liveGroup.commissionerOnlyInvites == true
        rules = liveGroup.rules
    }

    private func revertUnsavedEdits() {
        groupName = rulesBaseline.groupName
        isPublic = rulesBaseline.isPublic
        commissionerOnlyInvites = rulesBaseline.commissionerOnlyInvites
        rules = rulesBaseline.rules
    }

    @ToolbarContentBuilder
    private var settingsToolbar: some ToolbarContent {
        switch CommissionerSettingsHubCopy.toolbarMode(
            isCommissioner: appState.isCommissioner,
            hasUnsavedEdits: hasUnsavedRulesEdits
        ) {
        case .coordinatorDone, .commissionerDone:
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
                    .fontWeight(.semibold)
            }
        case .commissionerDirty:
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { revertUnsavedEdits() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
            }
        }
    }

    private var slateConfigurationFooter: String {
        if rules.selectionMode == .member {
            var base = "Each member selects this many games. Weekly game target = members × Selections."
            if rules.defaultSelectionLock?.enabled == true {
                base += " Default Selection deadline applies to new weeks and to upcoming weeks with no deadline yet; you can still override any week."
            } else {
                base += " Turn on a default Selection deadline or set one per week in This Week."
            }
            return "\(base) \(SelectionVetoPolicy.settingsFooter(memberCount: liveGroup.memberCount))"
        }
        return "You choose every game for the group each week."
    }

    private var defaultSelectionLockBinding: Binding<DefaultSelectionLock> {
        Binding(
            get: {
                rules.defaultSelectionLock ?? .disabled
            },
            set: { rules.defaultSelectionLock = $0 }
        )
    }

    private var defaultLockTimeBinding: Binding<Date> {
        Binding(
            get: {
                let lock = defaultSelectionLockBinding.wrappedValue
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = lock.configuredTimeZone()
                return calendar.date(
                    bySettingHour: lock.hour,
                    minute: lock.minute,
                    second: 0,
                    of: Date()
                ) ?? Date()
            },
            set: { newValue in
                var lock = defaultSelectionLockBinding.wrappedValue
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = lock.configuredTimeZone()
                lock.hour = calendar.component(.hour, from: newValue)
                lock.minute = calendar.component(.minute, from: newValue)
                defaultSelectionLockBinding.wrappedValue = lock
            }
        )
    }

    private var slateConfigurationSection: some View {
        Section {
            Picker("Who selects games", selection: $rules.selectionMode) {
                ForEach(SelectionMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .commissionerSearchHighlight(.weeklyWhoSelects, active: searchHighlightRow)

            if rules.selectionMode == .member {
                Stepper(
                    "Selections per member: \(rules.selectionsPerMember)",
                    value: $rules.selectionsPerMember,
                    in: 1...10
                )
                .commissionerSearchHighlight(.weeklySelectionsPerMember, active: searchHighlightRow)

                Toggle("Veto", isOn: $rules.vetoEnabled)
                    .disabled(!SelectionVetoPolicy.canConfigure(memberCount: liveGroup.memberCount))
                    .commissionerSearchHighlight(.weeklyVeto, active: searchHighlightRow)

                if rules.vetoEnabled, SelectionVetoPolicy.canConfigure(memberCount: liveGroup.memberCount) {
                    Stepper(
                        "Votes needed: \(vetoVotesBinding.wrappedValue)",
                        value: vetoVotesBinding,
                        in: 1...max(SelectionVetoPolicy.maxVotesNeeded(memberCount: liveGroup.memberCount), 1)
                    )
                    .listRowBackground(PickemsColors.cardBackground)
                }

                defaultSelectionLockRows
            } else {
                Stepper("Games per week: \(rules.slateSize)", value: $rules.slateSize, in: 1...20)
                    .commissionerSearchHighlight(.weeklySlateSize, active: searchHighlightRow)
            }
        } header: {
            sectionHeader("Weekly defaults", help: PickemsHelp.commissionerWeeklyDefaults)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(slateConfigurationFooter)
                if let lock = rules.defaultSelectionLock, lock.showsLateWeekWarning() {
                    Text("This default is late in the CFB week — members may have little time before kickoff.")
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    @ViewBuilder
    private var defaultSelectionLockRows: some View {
        Toggle(
            "Default Selection deadline",
            isOn: Binding(
                get: { defaultSelectionLockBinding.wrappedValue.enabled },
                set: { enabled in
                    var lock = defaultSelectionLockBinding.wrappedValue
                    lock.enabled = enabled
                    defaultSelectionLockBinding.wrappedValue = lock
                }
            )
        )
        .commissionerSearchHighlight(.weeklyDefaultSelectionDeadline, active: searchHighlightRow)

        if defaultSelectionLockBinding.wrappedValue.enabled {
            Picker("Weekday", selection: Binding(
                get: { defaultSelectionLockBinding.wrappedValue.weekday },
                set: { day in
                    var lock = defaultSelectionLockBinding.wrappedValue
                    lock.weekday = day
                    defaultSelectionLockBinding.wrappedValue = lock
                }
            )) {
                ForEach(1...7, id: \.self) { iso in
                    Text(DefaultSelectionLockMath.isoWeekdayLabel(iso)).tag(iso)
                }
            }
            .listRowBackground(PickemsColors.cardBackground)

            DatePicker(
                "Time",
                selection: defaultLockTimeBinding,
                displayedComponents: [.hourAndMinute]
            )
            .environment(\.timeZone, defaultSelectionLockBinding.wrappedValue.configuredTimeZone())
            .listRowBackground(PickemsColors.cardBackground)

            Picker("Time zone", selection: Binding(
                get: { defaultSelectionLockBinding.wrappedValue.timeZone },
                set: { zone in
                    var lock = defaultSelectionLockBinding.wrappedValue
                    lock.timeZone = zone
                    defaultSelectionLockBinding.wrappedValue = lock
                }
            )) {
                Text("Device (\(TimeZone.current.identifier))").tag(TimeZone.current.identifier)
                Text("Eastern (America/New_York)").tag("America/New_York")
                if defaultSelectionLockBinding.wrappedValue.timeZone != TimeZone.current.identifier
                    && defaultSelectionLockBinding.wrappedValue.timeZone != "America/New_York" {
                    Text(defaultSelectionLockBinding.wrappedValue.timeZone)
                        .tag(defaultSelectionLockBinding.wrappedValue.timeZone)
                }
            }
            .listRowBackground(PickemsColors.cardBackground)
        }
    }

    // MARK: - Pickems Lock

    /// Coordinators get the lock toggle only. Late picks and the rest of the
    /// league rules stay on the commissioner form.
    private var coordinatorPickLockSection: some View {
        Section {
            if liveGroup.rules.pickDeadline.isRolling {
                LabeledContent("Lock mode", value: DeadlinePolicy.rolling.lockModeDisplayName)
                    .commissionerSearchHighlight(.weeklyLockMode, active: searchHighlightRow)
                switchToFirstKickoffButton
            } else {
                LabeledContent("Lock mode", value: DeadlinePolicy.firstKickoff.lockModeDisplayName)
                    .commissionerSearchHighlight(.weeklyLockMode, active: searchHighlightRow)
                switchToRollingButton
            }
            rollingFeedbackRows
        } header: {
            sectionHeader("Pickems Lock", help: PickemsHelp.pickDeadline)
        } footer: {
            Text(pickemsLockFooter)
        }
    }

    private var switchToFirstKickoffButton: some View {
        AnchoredActionConfirm(
            title: "Switch to first kickoff?",
            message: "The whole slate will lock at the earliest kickoff starting next week. This week stays as it is.",
            confirmTitle: "Switch",
            destructive: false,
            onConfirm: { switchToFirstKickoff() }
        ) {
            Text("Switch to First Kickoff")
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.borderless)
        .foregroundStyle(theme.accent)
        .disabled(isSwitchingToRolling)
        .listRowBackground(PickemsColors.cardBackground)
    }

    private var pickemsLockSection: some View {
        Section {
            lockModeRows
            rollingFeedbackRows
            latePickRows
        } header: {
            sectionHeader("Pickems Lock", help: PickemsHelp.pickDeadline)
        } footer: {
            Text(pickemsLockFooter)
        }
    }

    /// Rolling leagues keep the Lock mode picker; first-kickoff leagues get the
    /// Switch to Rolling Lock action (the server-side `setRollingLock` callable).
    @ViewBuilder
    private var lockModeRows: some View {
        if liveGroup.rules.pickDeadline.isRolling {
            Picker("Lock mode", selection: lockModeBinding) {
                ForEach(DeadlinePolicy.lockModeCases) { (mode: DeadlinePolicy) in
                    Text(mode.lockModeDisplayName).tag(mode)
                }
            }
            .commissionerSearchHighlight(.weeklyLockMode, active: searchHighlightRow)
        } else {
            LabeledContent("Lock mode", value: DeadlinePolicy.firstKickoff.lockModeDisplayName)
                .commissionerSearchHighlight(.weeklyLockMode, active: searchHighlightRow)

            switchToRollingButton
        }
    }

    private var switchToRollingButton: some View {
        Button {
            beginRollingSwitch()
        } label: {
            switchToRollingLabel
        }
        .buttonStyle(.borderless)
        .foregroundStyle(theme.accent)
        .disabled(isSwitchingToRolling)
        .listRowBackground(PickemsColors.cardBackground)
    }

    @ViewBuilder
    private var switchToRollingLabel: some View {
        if isSwitchingToRolling {
            HStack { ProgressView(); Text("Switching to rolling lock…") }
        } else {
            Label(RollingLockSwitch.buttonTitle, systemImage: "clock.arrow.circlepath")
        }
    }

    @ViewBuilder
    private var rollingFeedbackRows: some View {
        if let rollingStatus {
            Text(rollingStatus)
                .font(.caption)
                .foregroundStyle(PickemsColors.textSecondary)
                .listRowBackground(PickemsColors.cardBackground)
        }
        if let rollingError {
            Text(rollingError)
                .font(.caption)
                .foregroundStyle(PickemsColors.warning)
                .listRowBackground(PickemsColors.cardBackground)
        }
    }

    @ViewBuilder
    private var latePickRows: some View {
        if rules.pickDeadline != .rolling {
            Toggle("Allow late Pickems", isOn: $rules.allowLatePicks)
                .commissionerSearchHighlight(.weeklyLatePicks, active: searchHighlightRow)
            if rules.allowLatePicks {
                Stepper(
                    "Late penalty: \(rules.latePickPenaltyWins) win(s)",
                    value: $rules.latePickPenaltyWins,
                    in: 1...3
                )
                .listRowBackground(PickemsColors.cardBackground)
            }
        }
    }

    // MARK: - Ties / Visibility / Dynasty

    private var tiesSection: some View {
        Section {
            Picker("Tie breaker", selection: $rules.tieBreaker) {
                ForEach(TieBreakerPolicy.allCases) { policy in
                    Text(policy.displayName).tag(policy)
                }
            }
            .commissionerSearchHighlight(.scoringTieBreaker, active: searchHighlightRow)

            Toggle("Confidence pick (2x one game)", isOn: $rules.allowConfidencePick)
                .commissionerSearchHighlight(.scoringConfidence, active: searchHighlightRow)
        } header: {
            sectionHeader("Ties", help: PickemsHelp.tieBreaker)
        } footer: {
            Text("Commissioner Override lets you rank equal records after this week is scored. Head-to-Head uses this week’s slate automatically.")
        }
    }

    private var visibilitySection: some View {
        Section {
            Toggle(LeagueVisibility.settingsToggleTitle, isOn: $isPublic)
                .commissionerSearchHighlight(.leagueVisibility, active: searchHighlightRow)
            if !isPublic {
                Toggle("Only commissioner can invite", isOn: $commissionerOnlyInvites)
                    .listRowBackground(PickemsColors.cardBackground)
            }
        } header: {
            Text("Visibility")
        } footer: {
            Text(visibilityFooter)
        }
    }

    @ViewBuilder
    private var closeSeasonRow: some View {
        if seasonAlreadyClosed {
            LabeledContent("Season \(seasonYearToClose.pickemsYearString)", value: "Archived")
                .listRowBackground(PickemsColors.cardBackground)
        } else {
            Button(role: .destructive) {
                showCloseSeasonConfirm = true
            } label: {
                closeSeasonButtonLabel
            }
            .disabled(appState.groupService.isClosingSeason)
            .commissionerSearchHighlight(.dangerCloseSeason, active: searchHighlightRow)
        }
    }

    @ViewBuilder
    private var closeSeasonButtonLabel: some View {
        let yearString: String = seasonYearToClose.pickemsYearString
        if appState.groupService.isClosingSeason {
            HStack {
                ProgressView()
                Text("Closing Season \(yearString)…")
            }
        } else {
            Label("Close Season \(yearString)", systemImage: "trophy.fill")
        }
    }

    // MARK: - Alerts

    private var rollingPromptPresented: Binding<Bool> {
        Binding<Bool>(
            get: { rollingPromptWeek != nil },
            set: { (isPresented: Bool) in if !isPresented { rollingPromptWeek = nil } }
        )
    }

    private var closeSeasonAlertTitle: String {
        "Close Season \(seasonYearToClose.pickemsYearString)?"
    }

    /// League-type prompt, rolling-lock prompt, Close Season confirm.
    /// All sit on the settings root, outside the Form.
    private var settingsFormWithSeasonAlerts: some View {
        settingsFormWithPromptAlerts
            .alert(
                RollingLockSwitch.promptTitle,
                isPresented: rollingPromptPresented,
                presenting: rollingPromptWeek
            ) { (week: WeekSummary) in
                Button(RollingLockSwitch.applyNowTitle) {
                    performRollingSwitch(applyTo: week)
                }
                Button(RollingLockSwitch.nextWeekTitle) {
                    performRollingSwitch(applyTo: nil)
                }
                Button("Cancel", role: .cancel) {}
            } message: { (_: WeekSummary) in
                Text(RollingLockSwitch.promptMessage)
            }
            .alert(closeSeasonAlertTitle, isPresented: $showCloseSeasonConfirm) {
                Button("Close Season", role: .destructive) { closeSeason() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This archives \(seasonYearToClose.pickemsYearString) standings and resets everyone’s season record. This cannot be undone.")
            }
            .alert(
                CommissionerSeasonFormatSupport.seasonScopeSwitchConfirmTitle,
                isPresented: $showSeasonScopeSwitchConfirm
            ) {
                Button("Switch to bowl season only", role: .destructive) { performSave() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(CommissionerSeasonFormatSupport.seasonScopeSwitchConfirmMessage)
            }
    }

    private var settingsFormWithPromptAlerts: some View {
        settingsForm
            .modifier(scoringPromptAlert)
    }

    private var scoringPromptAlert: CommissionerScoringPromptAlert {
        CommissionerScoringPromptAlert(
            model: scoringSwitch,
            groupId: group.id,
            rules: $rules,
            appState: appState
        )
    }

    // MARK: - Sheets

    @ViewBuilder
    private func managePicksDestination(_ route: CommissionerPicksRoute) -> some View {
        if let member = picksMember(route.memberId), let week = picksWeek(route.weekId) {
            CommissionerManagePicksSheet(
                member: member,
                week: week,
                groupId: groupId,
                slateGames: CommissionerPinnedLeague.slate(
                    pinnedGroupId: groupId,
                    observingGroupId: appState.pickService.observingGroupId,
                    live: appState.pickService.slateGames,
                    captured: capturedPicksSlate
                )
            )
            .pickemsEnvironment(appState)
        } else {
            ContentUnavailableView(
                "Pickems Unavailable",
                systemImage: "person.crop.circle.badge.exclamationmark",
                description: Text("That member or week is no longer in this league.")
            )
        }
    }

    private func picksMember(_ memberId: String) -> GroupMember? {
        if appState.groupService.membersGroupId == groupId,
           let live = appState.groupService.members.first(where: { $0.id == memberId }) {
            return live
        }
        if capturedPicksMember?.id == memberId { return capturedPicksMember }
        return nil
    }

    private func picksWeek(_ weekId: String) -> WeekSummary? {
        let service = appState.groupService
        return CommissionerPinnedLeague.week(
            pinnedGroupId: groupId,
            weekId: weekId,
            captured: capturedPicksWeek,
            current: service.currentWeek,
            currentGroupId: service.currentWeekGroupId,
            available: service.commissionerAvailableWeeks,
            availableBelongsToPin: service.commissionerAvailableWeeksBelong(to: groupId)
        )
    }

    @ViewBuilder
    private func routeContent(_ r: CommissionerSheet) -> some View {
        // The sheet item is the only week. A sibling `@State` edit is nil on the
        // first frame of `sheet(item:)` and used to show "No Active Week".
        switch r {
        case .selectionDeadline(let edit):
            selectionDeadlineSheet(
                CommissionerDeadlinePresentation.presentedSelectionEdit(on: r, siblingEdit: nil) ?? edit
            )
        case .pickDeadline(let edit):
            pickDeadlineSheet(
                CommissionerDeadlinePresentation.presentedPickEdit(on: r, siblingEdit: nil) ?? edit
            )
        case .adminGameBrowse(let week):
            adminGameBrowseSheet(week)
        case .members:
            membersSheet
        case .selections(let week):
            selectionsAdminSheet(week)
        case .slate(let week):
            slateAdminSheet(week)
        case .rankTies(let draft, let capture):
            rankTiesSheet(draft, capture: capture)
        case .coordinators(let role):
            coordinatorPicker(role)
        case .bowlSeasonExplainerPreview:
            BowlSeasonExplainerSheet(
                markSeenOnDismiss: CommissionerBowlPoolSupport.bowlExplainerPreviewMarksSeenOnDismiss
            )
            .pickemsEnvironment(appState)
        }
    }

    private func coordinatorPicker(_ role: LeagueCoordinatorRole) -> some View {
        let roster = appState.groupService.membersGroupId == group.id
            ? appState.groupService.members
            : []
        return CoordinatorMemberPicker(
            role: role,
            group: liveGroup,
            members: roster
        ) { userId in
            appoint(role, userId: userId)
        }
        .pickemsEnvironment(appState)
    }

    private func appoint(_ role: LeagueCoordinatorRole, userId: String) {
        coordinatorError = nil
        Task {
            do {
                try await appState.groupService.setCoordinator(
                    groupId: group.id,
                    role: role,
                    userId: userId
                )
                route = nil
                PickemsHaptics.success()
            } catch {
                coordinatorError = UserFacingError.message(for: error, context: .write) ?? error.localizedDescription
                route = nil
                PickemsHaptics.warning()
            }
        }
    }

    private func selectionsAdminSheet(_ week: WeekSummary) -> some View {
        CommissionerSelectionsAdminSheet(week: week, groupId: groupId, rules: group.rules, memberIds: group.memberIds)
            .pickemsEnvironment(appState)
    }

    private func slateAdminSheet(_ week: WeekSummary) -> some View {
        CommissionerSlateSheet(week: week, groupId: groupId, rules: group.rules)
            .pickemsEnvironment(appState)
    }

    private func rankTiesSheet(_ draft: TieRankDraft, capture: DeadlineEditCapture) -> some View {
        CommissionerRankTiesSheet(
            weekLabel: capture.weekLabel,
            entries: draft.entries
        ) { (orderedIds: [String]) in
            try await appState.groupService.resolveTieGroup(
                groupId: capture.groupId,
                weekId: capture.weekId,
                orderedUserIds: orderedIds
            )
        }
        .pickemsEnvironment(appState)
    }

    private func loadCommissionerWeekContext() async {
        await appState.groupService.loadCommissionerAvailableWeeks(groupId: groupId)
        await appState.picksViewModel.ensureTeamRanks(appState: appState)
    }

    /// Countdown prompt tap or Selection-deadline push: open the matching editor
    /// for this league (and the tapped week) once settings are on screen.
    /// The write target is frozen here, before the present delay, so a league
    /// switch during that delay cannot retarget the save.
    private func openPendingDeadlineEditor() async {
        guard let target = appState.pendingDeadlineEditor else { return }
        appState.pendingDeadlineEditor = nil
        guard target.matches(groupId: groupId) else { return }
        let service = appState.groupService
        if let weekId = target.weekId,
           service.selectedGroup?.id == groupId,
           service.currentWeek?.id != weekId,
           service.commissionerAvailableWeeksBelong(to: groupId),
           let week = service.commissionerAvailableWeeks.first(where: { $0.id == weekId }) {
            appState.selectObservedWeek(week)
        }
        let weekId = target.weekId ?? service.currentWeek?.id
        guard let weekId else { return }
        // Let the settings sheet finish presenting before stacking the editor.
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard !Task.isCancelled else { return }
        let week = displayedWeek(groupId: groupId, weekId: weekId)
        switch target.kind {
        case .selections:
            route = CommissionerDeadlinePresentation.pendingSelection(
                settingsGroupId: groupId,
                weekId: weekId,
                displayedWeek: week,
                rules: rules
            )
        case .pickems:
            guard let week else { return }
            route = .pickDeadline(
                CommissionerDeadlinePresentation.pickEdit(settingsGroupId: groupId, week: week)
            )
        }
    }

    private func presentCommissionerSheet(_ request: CommissionerSheetRequest) {
        guard let sheet = CommissionerDeadlinePresentation.route(
            for: request,
            settingsGroupId: groupId,
            selectedGroupId: appState.groupService.selectedGroup?.id,
            rules: rules
        ) else { return }
        route = sheet
    }

    private func presentReopenSelectionDeadline(_ week: WeekSummary) {
        guard let capture = ReopenSelectionsPrompt.captureForReopenDeadline(
            settingsGroupId: groupId,
            week: week
        ) else {
            appState.pickService.errorMessage = ReopenSelectionsPrompt.weekUnavailableMessage
            PickemsHaptics.warning()
            return
        }
        route = .selectionDeadline(
            SelectionDeadlineEdit(
                capture: capture,
                initialDeadline: ReopenSelectionsPrompt.defaultReopenDeadline(),
                reopenOnSave: true
            )
        )
    }

    /// Week fields for display only. Nil when the on-screen league is no longer `groupId`,
    /// so a switch cannot supply another league's deadline as the editor seed.
    private func displayedWeek(groupId: String, weekId: String) -> WeekSummary? {
        let service = appState.groupService
        return CommissionerPinnedLeague.week(
            pinnedGroupId: groupId,
            weekId: weekId,
            captured: nil,
            current: service.currentWeek,
            currentGroupId: service.currentWeekGroupId,
            available: service.commissionerAvailableWeeks,
            availableBelongsToPin: service.commissionerAvailableWeeksBelong(to: groupId)
        )
    }

    private func selectionDeadlineSheet(_ edit: SelectionDeadlineEdit) -> some View {
        SelectionDeadlineSheet(
            groupId: edit.capture.groupId,
            weekId: edit.capture.weekId,
            weekLabel: edit.capture.weekLabel,
            initialDeadline: edit.initialDeadline,
            suggestedDeadline: edit.suggestedDeadline
        ) { groupId, weekId, deadline in
            let write = DeadlineEditCapture(
                groupId: groupId,
                weekId: weekId,
                weekLabel: edit.capture.weekLabel,
                isRollingLock: edit.capture.isRollingLock
            ).writeTarget(
                selectedGroupId: appState.groupService.selectedGroup?.id,
                selectedWeekId: appState.groupService.currentWeek?.id
            )
            if edit.reopenOnSave {
                appState.picksViewModel.reopenSelectionsWithDeadline(
                    deadline: deadline,
                    groupId: write.groupId,
                    weekId: write.weekId,
                    appState: appState
                )
            } else {
                appState.picksViewModel.setSelectionDeadline(
                    deadline,
                    groupId: write.groupId,
                    weekId: write.weekId,
                    appState: appState
                )
            }
        }
        .pickemsEnvironment(appState)
    }

    private func pickDeadlineSheet(_ edit: PickDeadlineEdit) -> some View {
        PickDeadlineEditorSheet(
            groupId: edit.capture.groupId,
            weekId: edit.capture.weekId,
            weekLabel: edit.capture.weekLabel,
            weekStatus: edit.weekStatus,
            initialDeadline: edit.initialDeadline,
            isPastDeadline: edit.isPastDeadline,
            isRollingLock: edit.capture.isRollingLock,
            onLockRemainingNow: { groupId, weekId in
                let write = DeadlineEditCapture(
                    groupId: groupId,
                    weekId: weekId,
                    weekLabel: edit.capture.weekLabel,
                    isRollingLock: true
                ).writeTarget(
                    selectedGroupId: appState.groupService.selectedGroup?.id,
                    selectedWeekId: appState.groupService.currentWeek?.id
                )
                appState.picksViewModel.lockRemainingGamesNow(
                    groupId: write.groupId,
                    weekId: write.weekId,
                    appState: appState
                )
            }
        ) { groupId, weekId, isRollingLock, deadline, reopen, unlock in
            let write = DeadlineEditCapture(
                groupId: groupId,
                weekId: weekId,
                weekLabel: edit.capture.weekLabel,
                isRollingLock: isRollingLock
            ).writeTarget(
                selectedGroupId: appState.groupService.selectedGroup?.id,
                selectedWeekId: appState.groupService.currentWeek?.id
            )
            appState.picksViewModel.setPickDeadline(
                deadline,
                groupId: write.groupId,
                weekId: write.weekId,
                isRollingLock: isRollingLock,
                reopenWeek: reopen,
                unlockMemberPicks: unlock,
                appState: appState
            )
        }
        .pickemsEnvironment(appState)
    }

    private func adminGameBrowseSheet(_ week: WeekSummary) -> some View {
        let pinned = group
        return GameBrowseView(
            seedGames: appState.picksViewModel.espnGames
        ) { games in
            try await appState.picksViewModel.saveBrowseSelections(
                games,
                group: pinned,
                week: week,
                appState: appState
            )
        }
        .pickemsEnvironment(appState)
    }

    private var membersSheet: some View {
        CommissionerMembersSheet(
            groupId: group.id,
            commissionerId: liveGroup.commissionerId
        ) {
            // Transfer or delete: these settings no longer apply.
            route = nil
            dismiss()
        }
        .pickemsEnvironment(appState)
    }

    private var offersCommissionerSeasonFormatEdit: Bool {
        CreateLeagueWizardSupport.offersBowlSeasonOnly()
    }

    private var seasonFormatSection: some View {
        CommissionerSeasonFormatSection(
            rules: $rules,
            baselineScope: rulesBaseline.rules.seasonScope,
            canEditSeasonScope: appState.isCommissioner && offersCommissionerSeasonFormatEdit,
            bowlContestStarted: CommissionerSeasonFormatSupport.bowlContestHasStarted(
                in: appState.groupService.availableWeeks
            ),
            highlightedSearchRow: searchHighlightRow
        )
    }

    private var leagueIdentitySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("League name")
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
                TextField("League name", text: $groupName)
                    .textInputAutocapitalization(.words)
                    .foregroundStyle(PickemsColors.textPrimary)
            }
            .commissionerSearchHighlight(.leagueName, active: searchHighlightRow)

            if isEditingCode {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Invite code")
                        .font(.caption)
                        .foregroundStyle(PickemsColors.textSecondary)
                    TextField("ABCD12", text: $customCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($codeFieldFocused)
                        .onChange(of: customCode) { _, newValue in
                            customCode = String(newValue.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
                        }
                        .foregroundStyle(PickemsColors.textPrimary)
                    HStack {
                        Button("Save Code") { saveCustomCode() }
                            .buttonStyle(.borderless)
                            .fontWeight(.semibold)
                            .foregroundStyle(theme.accent)
                            .disabled(isUpdatingCode || customCode.count < 4)
                        Spacer()
                        Button("Cancel") {
                            isEditingCode = false
                            codeFieldFocused = false
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(PickemsColors.textSecondary)
                    }
                    Text("4–8 letters or numbers. Members join with this code.")
                        .font(.caption2)
                        .foregroundStyle(PickemsColors.textSecondary)
                }
                .listRowBackground(PickemsColors.cardBackground)
            } else {
                LabeledContent("Invite code", value: liveGroup.inviteCode)
                    .commissionerSearchHighlight(.leagueInviteCode, active: searchHighlightRow)

                Button {
                    customCode = liveGroup.inviteCode
                    isEditingCode = true
                    codeFieldFocused = true
                } label: {
                    Label("Set Custom Code", systemImage: "square.and.pencil")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(theme.accent)
                .listRowBackground(PickemsColors.cardBackground)

                Button {
                    regenerateCode()
                } label: {
                    if isUpdatingCode {
                        HStack { ProgressView(); Text("Rolling new code…") }
                    } else {
                        Label("Regenerate Code", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(theme.accent)
                .disabled(isUpdatingCode)
                .listRowBackground(PickemsColors.cardBackground)
            }

            if let identityError {
                Text(identityError)
                    .font(.caption)
                    .foregroundStyle(PickemsColors.warning)
                    .listRowBackground(PickemsColors.cardBackground)
            }
        } header: {
            Text("League Identity")
        } footer: {
            Text("Rename the league or change the invite code any time. The old code stops working once you change it.")
        }
    }

    /// Members list, transfer and delete live in `CommissionerMembersSheet`.
    private var membersRowSection: some View {
        Section {
            CommissionerAdminRow(
                title: "Members",
                systemImage: "person.3",
                summary: CommissionerAdminSummary.members(count: appState.groupService.members.count),
                hint: "Remove members, transfer commissioner, or delete the league."
            ) {
                route = .members
            }
            .commissionerSearchHighlight(.membersRoster, active: searchHighlightRow)
        } header: {
            Text("Members & Ownership")
        } footer: {
            Text("Remove members, transfer commissioner (one at a time), or delete the entire league.")
        }
    }

    @ViewBuilder
    private func sectionHeader(_ title: String, help: HelpTopic? = nil) -> some View {
        HStack {
            Text(title)
            if let help {
                Spacer()
                HelpInfoButton(topic: help, size: .caption)
            }
        }
    }

    private var pickemsLockFooter: String {
        if !liveGroup.rules.pickDeadline.isRolling {
            return "The whole slate locks at the earliest kickoff. Switch to rolling lock to lock each game at its own kickoff instead. If a week is in progress, you choose whether it applies now or next week."
        }
        if rules.pickDeadline == .rolling {
            return "Each game locks at its own kickoff. Later games stay open, and those picks stay hidden until that kickoff. Switching back to the entire slate applies when the next week opens."
        }
        return "The whole slate locks at the earliest kickoff. Applies when the next week opens."
    }

    private var bowlPoolSeasonYear: Int {
        CommissionerBowlPoolSupport.inferredSeasonYear(
            in: appState.groupService.commissionerAvailableWeeks,
            fallback: seasonYearToClose
        )
    }

    private var bowlPoolWeekDataObserved: Bool {
        guard let bowlWeek = CommissionerBowlPoolSupport.resolveBowlAllWeek(
            in: appState.groupService.commissionerAvailableWeeks,
            seasonYear: bowlPoolSeasonYear
        ) else { return true }
        return appState.groupService.currentWeek?.id == bowlWeek.id
            && appState.pickService.observedWeekId == bowlWeek.id
    }

    private var bowlPoolSlateGames: [SlateGame] {
        guard bowlPoolWeekDataObserved else { return [] }
        return appState.pickService.slateGames
    }

    private var anyMemberPickOnBowlWeek: Bool {
        guard bowlPoolWeekDataObserved else { return false }
        return appState.pickService.allPicks.contains { !$0.picks.isEmpty }
    }

    /// Weeks to check for one in progress — the commissioner may be browsing another week.
    private var rollingCandidateWeeks: [WeekSummary] {
        let service = appState.groupService
        var weeks: [WeekSummary] = []
        if service.currentWeekGroupId == groupId, let current = service.currentWeek {
            weeks.append(current)
        }
        if service.commissionerAvailableWeeksBelong(to: groupId) {
            weeks.append(contentsOf: service.commissionerAvailableWeeks)
        }
        return weeks
    }

    private func beginRollingSwitch() {
        rollingError = nil
        rollingStatus = nil
        let (phase, week) = RollingLockSwitch.leaguePhase(weeks: rollingCandidateWeeks)
        switch phase {
        case .inProgress:
            rollingPromptWeek = week
        case .allGamesStarted:
            performRollingSwitch(applyTo: nil, note: RollingLockSwitch.allGamesStartedNote)
        case .notInProgress:
            performRollingSwitch(applyTo: nil)
        }
    }

    private func switchToFirstKickoff() {
        rollingError = nil
        rollingStatus = nil
        isSwitchingToRolling = true
        Task {
            defer { isSwitchingToRolling = false }
            do {
                try await appState.groupService.switchToFirstKickoffLock(groupId: group.id)
                rules.pickDeadline = .firstKickoff
                rulesBaseline.rules.pickDeadline = .firstKickoff
                rollingStatus = "First kickoff is on. It starts when next week opens."
                PickemsHaptics.success()
            } catch {
                rollingError = UserFacingError.message(for: error, context: .write)
                    ?? "Couldn't switch the pick lock. Try again."
                PickemsHaptics.warning()
            }
        }
    }

    /// `applyTo` nil only changes `rules.pickDeadline` (takes effect next week).
    private func performRollingSwitch(applyTo week: WeekSummary?, note: String? = nil) {
        rollingPromptWeek = nil
        isSwitchingToRolling = true
        Task {
            defer { isSwitchingToRolling = false }
            do {
                let weekChanged = try await appState.groupService.switchToRollingLock(
                    groupId: group.id,
                    weekId: week?.id,
                    applyToCurrentWeek: week != nil
                )
                // Keep the unsaved form in step so Save can't write first kickoff back.
                rules.pickDeadline = .rolling
                rules.allowLatePicks = false
                rulesBaseline.rules.pickDeadline = .rolling
                rulesBaseline.rules.allowLatePicks = false
                let successMessage: String = RollingLockSwitch.successMessage(
                    appliedToWeek: weekChanged,
                    weekNumber: week?.weekNumber,
                    askedToApply: week != nil
                )
                rollingStatus = note ?? successMessage
                PickemsHaptics.success()
            } catch {
                rollingError = UserFacingError.message(for: error, context: .write)
                    ?? "Couldn't switch to rolling lock. Try again."
                PickemsHaptics.warning()
            }
        }
    }

    private var vetoVotesBinding: Binding<Int> {
        Binding(
            get: {
                SelectionVetoPolicy.clampedVotesNeeded(
                    rules.vetoVotesNeeded,
                    memberCount: liveGroup.memberCount
                )
            },
            set: { rules.vetoVotesNeeded = $0 }
        )
    }

    private var lockModeBinding: Binding<DeadlinePolicy> {
        Binding(
            get: { rules.pickDeadline == .rolling ? .rolling : .firstKickoff },
            set: { mode in
                rules.pickDeadline = mode
                if mode == .rolling {
                    rules.allowLatePicks = false
                }
            }
        )
    }

    private func save() {
        let weeks = appState.groupService.availableWeeks
        let dirty = CommissionerRulesSave.dirty(baseline: rulesBaseline, draft: currentDraftSnapshot)
        if dirty.bowlSeason,
           let poolError = CommissionerBowlPoolSupport.customPoolSaveError(
               settings: rules.effectiveBowlSeason
           ) {
            identityError = poolError
            PickemsHaptics.warning()
            return
        }
        let scopeGate = CommissionerSeasonFormatSupport.seasonScopeSwitchGate(
            live: rulesBaseline.rules.seasonScope,
            draft: rules.seasonScope,
            weeks: weeks
        )
        switch scopeGate {
        case .blockedBecauseBowlContestStarted:
            identityError = CommissionerSeasonFormatSupport.bowlContestStartedFooter
            PickemsHaptics.warning()
            return
        case .requiresConfirmation:
            showSeasonScopeSwitchConfirm = true
            return
        case .allowed:
            break
        }
        performSave()
    }

    private func performSave() {
        let weeks = appState.groupService.availableWeeks
        guard let plan = CommissionerRulesSave.writePlan(
            live: liveGroup,
            baseline: rulesBaseline,
            draft: currentDraftSnapshot,
            weeks: weeks
        ) else {
            return
        }
        isSaving = true
        Task {
            do {
                if let rename = plan.renameTo {
                    try await appState.groupService.renameGroup(groupId: group.id, name: rename)
                }
                if var payload = plan.rulesPayload {
                    if payload.pickDeadline == .custom {
                        payload.pickDeadline = .firstKickoff
                    }
                    if payload.pickDeadline == .rolling {
                        payload.allowLatePicks = false
                    }
                    payload.vetoVotesNeeded = SelectionVetoPolicy.clampedVotesNeeded(
                        payload.vetoVotesNeeded,
                        memberCount: liveGroup.memberCount
                    )
                    payload = CommissionerSeasonFormatSupport.normalizedRulesForSave(payload)
                    try await appState.groupService.updateRules(groupId: group.id, rules: payload)
                    rules = payload
                }
                if let publicFlag = plan.setPublic {
                    try await appState.groupService.setPublic(groupId: group.id, isPublic: publicFlag)
                }
                if let invitesOnly = plan.setCommissionerOnlyInvites {
                    try await appState.groupService.setCommissionerOnlyInvites(
                        groupId: group.id,
                        enabled: invitesOnly
                    )
                }
                rulesBaseline = currentDraftSnapshot
                PickemsHaptics.success()
            } catch {
                UserFacingError.apply(error, to: &appState.groupService.errorMessage, context: .write)
                identityError = UserFacingError.message(for: error, context: .write)
                    ?? "Couldn't save those settings."
            }
            isSaving = false
        }
    }

    private func saveCustomCode() {
        identityError = nil
        isUpdatingCode = true
        Task {
            do {
                try await appState.groupService.updateInviteCode(groupId: group.id, newCode: customCode)
                PickemsHaptics.success()
                isEditingCode = false
                codeFieldFocused = false
            } catch {
                identityError = error.localizedDescription
                PickemsHaptics.warning()
            }
            isUpdatingCode = false
        }
    }

    private func regenerateCode() {
        identityError = nil
        isUpdatingCode = true
        Task {
            do {
                try await appState.groupService.regenerateInviteCode(groupId: group.id)
                PickemsHaptics.success()
            } catch {
                identityError = error.localizedDescription
                PickemsHaptics.warning()
            }
            isUpdatingCode = false
        }
    }

    private func closeSeason() {
        closeSeasonError = nil
        Task {
            do {
                try await appState.groupService.closeSeason(groupId: group.id, seasonYear: seasonYearToClose)
                PickemsHaptics.success()
            } catch {
                closeSeasonError = error.localizedDescription
            }
        }
    }

}

/// Manage Pickems push. The id is week + member, not the member value, so a
/// roster refresh cannot pop the editor.
struct CommissionerPicksRoute: Identifiable, Hashable {
    var memberId: String
    var weekId: String
    var id: String { "\(weekId)|\(memberId)" }
}
