import Foundation

extension AppState {
    var currentUserId: String? {
        authService.currentUserId
    }

    var isCommissioner: Bool {
        guard let group = groupService.selectedGroup,
              let userId = currentUserId else { return false }
        return group.commissionerId == userId
    }

    /// Commissioner or a current OC/DC. Week controls use this; league ownership stays `isCommissioner`.
    var canOperateWeek: Bool {
        guard let group = groupService.selectedGroup,
              let userId = currentUserId else { return false }
        return LeagueRolePolicy.role(of: userId, in: group).canOperateWeek
    }

    var selectedPickMode: PickMode {
        pickMode(for: groupService.currentWeek)
    }

    /// The week's stored scoring mode, else the league type (`WeekSummary.resolvedPickMode`).
    func pickMode(for week: WeekSummary?) -> PickMode {
        let league = groupService.selectedGroup?.rules.pickMode ?? .ats
        return week?.resolvedPickMode(leagueMode: league) ?? league
    }

    var needsOnboarding: Bool {
        _ = authService.onboardingRevision
        _ = groupService.groups
        _ = groupService.selectedGroup
        _ = groupService.hasCompletedInitialGroupLoad
        // Wait for the first groups snapshot so we don't flash Onboarding for returning members.
        guard groupService.hasCompletedInitialGroupLoad else { return false }
        return AuthRouting.needsOnboarding(
            userId: currentUserId,
            hasGroup: !groupService.groups.isEmpty || groupService.selectedGroup != nil,
            hasCompletedOnboarding: currentUserId.map { authService.hasCompletedOnboarding(for: $0) } ?? false
        )
    }

    /// Sync ESPN week, then attach Firestore listeners for picks/nominations.
    func syncSelectedWeek() async {
        guard let group = groupService.selectedGroup,
              let userId = currentUserId else { return }
        await groupService.syncCurrentWeekFromESPN(groupId: group.id)
        guard let week = groupService.currentWeek else { return }
        pickService.observeWeek(groupId: group.id, weekId: week.id, userId: userId)
        scheduleSelectionOpen()
    }

    /// Opens Pickems once Selections are complete or the Selection deadline has passed.
    /// The Pickems lock written with that open is first kickoff, or per-game on rolling lock.
    func scheduleSelectionOpen() {
        selectionOpenWatch?.cancel()
        selectionOpenWatch = Task { [weak self] in
            guard let self else { return }
            await self.openPickemsIfSelectionClosed()
            guard let deadline = self.groupService.currentWeek?.selectionDeadline else { return }
            let delay = deadline.timeIntervalSinceNow
            guard delay > 0, delay < 24 * 60 * 60 else { return }
            try? await Task.sleep(nanoseconds: UInt64((delay + 1) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self.openPickemsIfSelectionClosed()
        }
    }

    func openPickemsIfSelectionClosed() async {
        guard let group = groupService.selectedGroup,
              let week = groupService.currentWeek,
              week.status == .selection,
              !week.skipsSelection else { return }
        guard pickService.observedWeekId == week.id else { return }
        await pickService.openPickemsIfReady(
            groupId: group.id,
            week: week,
            rules: group.rules,
            memberIds: group.memberIds,
            eligibleGameCount: picksViewModel.selectionEligibleGameCount(week: week)
        )
    }

    /// Pin Selections, Pickems, and commissioner week-admin to the same week.
    func selectObservedWeek(_ week: WeekSummary) {
        groupService.clearDeepLinkWeekHold()
        picksViewModel.stopLiveRefresh()
        picksViewModel.resetPendingWrite()
        picksViewModel.draftPicks = [:]
        picksViewModel.confidenceGameId = nil
        Task {
            await groupService.selectWeek(weekId: week.id)
            guard let group = groupService.selectedGroup,
                  let userId = currentUserId else { return }
            pickService.observeWeek(groupId: group.id, weekId: week.id, userId: userId)
            picksViewModel.syncDraftFromServer(
                pickService.userPick?.picks,
                confidenceGameId: pickService.userPick?.confidenceGameId
            )
            picksViewModel.refreshNominationSubmissionState(appState: self)
        }
    }

    /// Pull-to-refresh: hit the server for the selected league, week, and Pickems.
    func refreshLeagueData() async {
        await ESPNService.shared.invalidateScoreboardCache()
        await groupService.refreshFromServer()
        guard let group = groupService.selectedGroup,
              let week = groupService.currentWeek,
              let userId = currentUserId else { return }
        pickService.observeWeek(groupId: group.id, weekId: week.id, userId: userId)
        await pickService.refreshFromServer(groupId: group.id, weekId: week.id, userId: userId)
        picksViewModel.resyncWhenVisible(appState: self)
    }

    /// Widget + Live Activity. A Profile pin stays put. With no pin, this is the open league.
    func publishSurfaces(timelineReload: WidgetSnapshotService.TimelineReload = .immediate) {
        WidgetSnapshotService.publish(from: self, timelineReload: timelineReload)
        LiveActivityController.sync(from: self)
    }

    /// One-time: a pin that matches the open league becomes Follow current league.
    func migrateWidgetFollowIfNeeded() {
        WidgetDisplayFollowMigration.applyIfPossible(
            selectedGroupId: groupService.selectedGroup?.id
        )
    }

    func joinGroup(inviteCode: String, markOnboarding: Bool = true) async throws {
        guard let user = authService.currentUser else {
            let error = GroupService.GroupError.signInRequired
            AppEvents.failure(.onboardingJoinFailed, error: error, metadata: [
                "reason": "missing_profile",
            ])
            throw error
        }
        AppEvents.track(.onboardingJoinStarted, metadata: [
            "uid": AppEvents.shortUID(user.id),
            "code_length": "\(inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).count)",
        ])
        do {
            try await groupService.joinGroup(
                inviteCode: inviteCode,
                userId: user.id,
                displayName: user.displayName,
                avatarColorHex: user.avatarColorHex,
                avatarImageURL: user.avatarImageURL
            )
            if markOnboarding {
                finishOnboarding(for: user.id)
            }
            groupService.loadGroups(for: user.id)
            pendingInviteCode = nil
            AppEvents.track(.onboardingJoinSucceeded, metadata: [
                "uid": AppEvents.shortUID(user.id),
                "group_id": groupService.selectedGroup?.id ?? "nil",
            ])
        } catch {
            AppEvents.failure(.onboardingJoinFailed, error: error, metadata: [
                "uid": AppEvents.shortUID(user.id),
            ])
            throw error
        }
    }

    /// Marks onboarding complete, lands on Home, and schedules the favorite-team prompt.
    func finishOnboarding(for userId: String) {
        authService.markOnboardingComplete(for: userId)
        selectedTab = .home
        CrashReport.setValue("false", forKey: "needs_onboarding")
        scheduleFavoriteTeamPrompt()
        scheduleNotificationOnboarding()
        scheduleBowlSeasonExplainer()
    }

    func presentFavoriteTeamPromptIfNeeded() {
        guard let userId = currentUserId else { return }
        guard !needsOnboarding else { return }
        guard presentedSheet == nil else { return }
        guard authService.currentUser?.favoriteTeamId == nil else { return }
        guard !authService.hasDismissedFavoriteTeamPrompt(for: userId) else { return }
        present(.favoriteTeam(isOnboardingPrompt: true), policy: .ifIdle)
        AppEvents.track(.favoriteTeamPromptPresented, metadata: [
            "uid": AppEvents.shortUID(userId),
        ])
    }

    /// Present after any overlapping sheet (create-league wizard) has dismissed.
    func scheduleFavoriteTeamPrompt(delayNanoseconds: UInt64 = 450_000_000) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            presentFavoriteTeamPromptIfNeeded()
        }
    }

    func bowlExplainerReferenceWeek() -> WeekSummary? {
        PicksDisplayedWeek.resolve(
            current: groupService.currentWeek,
            hideFuture: true,
            available: groupService.availableWeeks,
            activeWeekId: groupService.activeWeekId() ?? groupService.currentWeek?.id,
            isFuture: {
                PicksDisplayedWeek.isHiddenOnPickems(
                    week: $0,
                    isFuture: groupService.isFutureWeek($0)
                )
            }
        )
    }

    func bowlSeasonExplainerAutoPresentContext(now: Date = Date()) -> BowlSeasonExplainer.AutoPresentContext {
        BowlSeasonExplainer.AutoPresentContext(
            userId: currentUserId,
            needsOnboarding: needsOnboarding,
            groupsLoaded: groupService.hasCompletedInitialGroupLoad,
            rules: groupService.selectedGroup?.rules,
            referenceWeek: bowlExplainerReferenceWeek(),
            currentWeek: groupService.currentWeek,
            now: now
        )
    }

    func presentBowlSeasonExplainerIfNeeded() {
        guard presentedSheet == nil else { return }
        guard BowlSeasonExplainer.shouldAutoPresent(bowlSeasonExplainerAutoPresentContext()) else { return }
        present(.bowlSeasonExplainer(markSeenOnDismiss: true), policy: .ifIdle)
    }

    /// Deferred auto-present for the one-time Bowl Season explainer (`.ifIdle`).
    func scheduleBowlSeasonExplainer(delayNanoseconds: UInt64 = 500_000_000) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            presentBowlSeasonExplainerIfNeeded()
        }
    }

    func rankedStandings(scope: LeaderboardScope.Scope) -> [StandingEntry] {
        switch scope {
        case .thisWeek:
            return rankedStandings(weekly: true)
        case .season:
            return rankedStandings(weekly: false)
        case .bowl:
            return rankedBowlStandings()
        }
    }

    func rankedStandings(weekly: Bool) -> [StandingEntry] {
        let group = groupService.selectedGroup
        // Ignore a roster still attached to the previous league after a switch.
        let members: [GroupMember]
        if let groupId = group?.id, groupService.membersGroupId == groupId {
            members = groupService.members
        } else {
            members = []
        }
        let baseEntries = StandingBoard.baseEntries(
            standingsEntries: groupService.standings?.entries,
            members: members,
            memberIds: group?.memberIds ?? [],
            standingsWeekNumber: groupService.standings?.weekNumber,
            displayedWeekNumber: groupService.currentWeek?.weekNumber
        )
        guard !baseEntries.isEmpty else { return [] }

        let tieBreaker = group?.rules.tieBreaker ?? .commissionerOverride
        let tieBreakOrder = weekly ? (groupService.currentWeek?.tieBreakOrder ?? []) : []
        return ScoringEngine.boardStandings(
            entries: baseEntries,
            weekly: weekly,
            tieBreaker: tieBreaker,
            allPicks: pickService.allPicks,
            games: pickService.slateGames,
            tieBreakOrder: tieBreakOrder,
            pickMode: selectedPickMode
        )
    }

    func rankedBowlStandings() -> [StandingEntry] {
        let group = groupService.selectedGroup
        let members: [GroupMember]
        if let groupId = group?.id, groupService.membersGroupId == groupId {
            members = groupService.members
        } else {
            members = []
        }
        let synthetic = members.map { member -> StandingEntry in
            var entry = StandingEntry.placeholder(from: member)
            entry.seasonWins = member.bowlWins ?? 0
            entry.seasonLosses = member.bowlLosses ?? 0
            entry.weeklyWins = 0
            entry.weeklyLosses = 0
            return entry
        }
        guard !synthetic.isEmpty else { return [] }
        let tieBreaker = group?.rules.tieBreaker ?? .commissionerOverride
        return ScoringEngine.boardStandings(
            entries: synthetic,
            weekly: false,
            tieBreaker: tieBreaker,
            allPicks: [],
            games: [],
            tieBreakOrder: [],
            pickMode: selectedPickMode
        )
    }

    /// Weekly W–L and rank from a specific week's picks and games (history / recap).
    func weeklyRankedStandings(
        fromPicks picks: [UserPick],
        games: [SlateGame],
        tieBreakOrder: [String] = [],
        pickMode: PickMode? = nil
    ) -> [StandingEntry] {
        let group = groupService.selectedGroup
        let members: [GroupMember]
        if let groupId = group?.id, groupService.membersGroupId == groupId {
            members = groupService.members
        } else {
            members = []
        }
        let baseEntries = StandingBoard.baseEntries(
            standingsEntries: nil,
            members: members,
            memberIds: group?.memberIds ?? []
        )
        guard !baseEntries.isEmpty else { return [] }

        let pickMode = pickMode ?? selectedPickMode
        let pickByUser = Dictionary(picks.map { ($0.userId, $0) }, uniquingKeysWith: { _, last in last })
        let scored = baseEntries.map { entry -> StandingEntry in
            var next = entry
            let pick = pickByUser[entry.id]
            let result = ScoringEngine.scorePicks(
                picks: pick?.picks ?? [:],
                games: games,
                confidenceGameId: pick?.confidenceGameId,
                pickMode: pickMode
            )
            next.weeklyWins = result.wins
            next.weeklyLosses = result.losses
            return next
        }

        return ScoringEngine.rankedStandings(
            entries: scored,
            weekly: true,
            tieBreaker: group?.rules.tieBreaker ?? .commissionerOverride,
            allPicks: picks,
            games: games,
            tieBreakOrder: tieBreakOrder,
            pickMode: pickMode
        )
    }
}
