import Foundation
import FirebaseCore
import FirebaseFirestore

enum AppTab: Hashable {
    case home
    case leagues
    case selections
    case pickems
    case profile
}

@MainActor
@Observable
final class AppState {
    let authService = AuthService()
    let groupService = GroupService()
    let pickService = PickService()
    /// One draft for Picks tab and Groups > Group Slate / Group Pickems. Separate
    /// view-model instances were why Group clears kept missing the Picks tab.
    let picksViewModel = PicksViewModel()
    let chatService = ChatService()
    let liveConfig = LiveAppConfigService()
    let notificationService = NotificationService()
    let alertCenterService = AlertCenterService()
    let appTheme = AppTheme()

    var selectedTab: AppTab = .home
    /// Set when Selections "Make Pickems" should open Pickems on the same week (e.g. open Bowl Bonanza).
    var pendingPickemsObservedWeekId: String?
    var pendingInviteCode: String?
    /// Single app-level sheet. Do not add competing `.sheet` modifiers on tabs.
    var presentedSheet: AppSheet?
    /// Set by selection-deadline push; Leagues tab opens Commissioner Settings.
    var pendingCommissionerSettings = false
    /// Deadline editor Commissioner Settings should open once it appears
    /// (countdown prompt tap or `set_selection_deadline` push).
    var pendingDeadlineEditor: CommissionerDeadlineTarget?
    /// League to select when a push/deep link includes `groupId`.
    var pendingDeepLinkGroupId: String?
    /// Shared league link waiting for the membership list before join/open resolution.
    var pendingSharedLeagueGroupId: String?
    /// Game-final / no-pick / lead route waiting for the membership list (cold launch).
    var pendingNotificationRoute: DeepLinkAction?
    /// Game to scroll to and present after a game-final or single no-pick tap.
    var focusedGameId: String?
    /// Week that `focusedGameId` belongs to. The game sheet waits for this week to load.
    var focusedWeekId: String?
    /// Lead alert: force the Leagues leaderboard onto This Week for `requestedLeaderboardGroupId`.
    var requestedLeaderboardThisWeek = false
    var requestedLeaderboardGroupId: String?
    /// Set when Firebase failed to boot; RootView can show a non-crash error screen.
    var firebaseBootFailed = false

    func present(_ sheet: AppSheet, policy: AppSheetPresentPolicy = .replace) {
        presentedSheet = AppSheetRouting.nextPresented(
            current: presentedSheet,
            incoming: sheet,
            policy: policy
        )
    }

    func dismissSheet() {
        presentedSheet = nil
    }

    /// Opens week settings straight into the Selection or Pickems deadline
    /// editor for `target`. Commissioner or a current coordinator; anyone else gets nothing.
    func openCommissionerDeadlineEditor(_ target: CommissionerDeadlineTarget) {
        guard canOperateWeek, let groupId = groupService.selectedGroup?.id,
              target.matches(groupId: groupId) else { return }
        pendingDeadlineEditor = target
        present(.commissionerSettings)
    }

    /// Waits out a Selection deadline that is already inside the next day.
    var selectionOpenWatch: Task<Void, Never>?
    /// Bumps on each `onAuthStateReady` so overlapping login callbacks cannot finish out of order.
    private var authReadyGeneration = 0
    private var authReadyTask: Task<Void, Never>?
    /// Distinguishes the latest bootstrap task so a superseded await does not clear a newer one.
    private var authReadyTaskID = 0

    func configure() {
        let ok = FirebaseBootstrap.configureIfNeeded()
        firebaseBootFailed = !ok
        guard ok else { return }
        authService.start()
        liveConfig.start()
        notificationService.start()
        appTheme.sync(from: authService.currentUser)
        pickService.onSlateChanged = { [weak self] in
            guard let self else { return }
            Task { await self.openPickemsIfSelectionClosed() }
        }
    }

    func bootstrapSession() async {
        #if DEBUG
        if DevAuthBypass.isEnabled {
            AppEvents.track(.sessionBootstrapStarted, metadata: ["mode": "dev_bypass"])
            await authService.activateDevBypass()
            await onAuthStateReady()
            return
        }
        #endif

        guard !firebaseBootFailed else {
            AppEvents.track(.sessionBootstrapFailed, metadata: ["reason": "firebase_boot_failed"])
            return
        }

        guard authService.authStateDetermined, authService.isAuthenticated else {
            AppEvents.track(.sessionBootstrapSkipped, metadata: [
                "auth_determined": authService.authStateDetermined ? "true" : "false",
                "signed_in": authService.isSignedIn ? "true" : "false",
            ])
            return
        }
        AppEvents.track(.sessionBootstrapStarted, metadata: ["mode": "persisted"])
        await onAuthStateReady()
    }

    func onAuthStateReady() async {
        // Cancel any in-flight bootstrap so a newer sign-in/out identity is not skipped
        // after awaiting a stale task (coalesce-and-return left sessions half-loaded).
        authReadyTask?.cancel()
        authReadyTaskID += 1
        let taskID = authReadyTaskID
        let task = Task { @MainActor in
            await performAuthStateReady()
        }
        authReadyTask = task
        await task.value
        if taskID == authReadyTaskID {
            authReadyTask = nil
        }
    }

    private func performAuthStateReady() async {
        guard !Task.isCancelled else { return }
        authReadyGeneration += 1
        let generation = authReadyGeneration
        CrashReport.breadcrumb("session.on_auth_ready_begin", metadata: [
            "gen": "\(generation)",
            "signed_in": authService.isSignedIn ? "true" : "false",
            "uid": AppEvents.shortUID(authService.currentUserId),
        ])

        guard let userId = authService.currentUserId else {
            AppLog.notice(AppLog.session, "onAuthStateReady aborted — missing userId", metadata: [
                "signed_in": authService.isSignedIn ? "true" : "false",
                "has_profile": authService.currentUser != nil ? "true" : "false",
                "gen": "\(generation)",
            ])
            return
        }

        if authService.currentUser == nil {
            AppLog.info(AppLog.session, "refreshing profile before session ready", metadata: [
                "uid": AppEvents.shortUID(userId),
                "gen": "\(generation)",
            ])
            await authService.refreshSession()
        }

        guard generation == authReadyGeneration else {
            AppLog.info(AppLog.session, "onAuthStateReady superseded after profile refresh", metadata: [
                "gen": "\(generation)",
                "current_gen": "\(authReadyGeneration)",
            ])
            return
        }

        appTheme.sync(from: authService.currentUser)
        groupService.loadGroups(for: userId)
        CrashReport.setUserID(userId)
        CrashReport.setValue(needsOnboarding ? "true" : "false", forKey: "needs_onboarding")
        CrashReport.setValue(authService.currentUser?.favoriteTeamId ?? "none", forKey: "favorite_team_id")
        AppEvents.track(.sessionBootstrapReady, metadata: [
            "uid": AppEvents.shortUID(userId),
            "needs_onboarding": needsOnboarding ? "true" : "false",
            "has_favorite_team": authService.currentUser?.favoriteTeamId != nil ? "true" : "false",
            "gen": "\(generation)",
        ])

        // Defer so RootView can leave onboarding and any auth sheets can dismiss first.
        scheduleFavoriteTeamPrompt()
        scheduleNotificationOnboarding()
        scheduleBowlSeasonExplainer()

        guard generation == authReadyGeneration else {
            AppLog.info(AppLog.session, "onAuthStateReady superseded after notifications", metadata: [
                "gen": "\(generation)",
                "current_gen": "\(authReadyGeneration)",
            ])
            return
        }

        await notificationService.saveToken(for: userId)
        let accountCreatedAt = authService.currentUser?.createdAt ?? .distantPast
        alertCenterService.start(userId: userId, userCreatedAt: accountCreatedAt)
        LiveActivityController.resume()
        if groupService.hasCompletedInitialGroupLoad {
            flushPendingSharedLeagueLink()
        }
        CrashReport.breadcrumb("session.on_auth_ready_complete", metadata: [
            "gen": "\(generation)",
            "uid": AppEvents.shortUID(userId),
        ])
    }

    func scheduleNotificationOnboarding() {
        Task { @MainActor in
            await notificationService.refreshAuthorizationStatus()
            guard notificationService.authorizationStatus == .notDetermined else {
                if let userId = currentUserId {
                    await notificationService.saveToken(for: userId)
                }
                return
            }
            guard let userId = currentUserId else { return }
            guard !authService.hasDismissedNotificationOnboarding(for: userId) else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !needsOnboarding else { return }
            present(.stayOnTime, policy: .ifIdle)
        }
    }

    func handleDeepLink(_ action: DeepLinkAction) {
        AppLog.info(AppLog.session, "deep link", metadata: ["action": "\(action)"])
        if let launch = NotificationLaunch.resolve(
            action: action,
            groupsLoaded: groupService.hasCompletedInitialGroupLoad,
            memberGroupIds: groupService.groups.map(\.id)
        ) {
            applyNotificationLaunch(launch, action: action)
            return
        }
        switch action {
        case .joinGroup(let code):
            pendingInviteCode = code
            if authService.isAuthenticated {
                present(.joinGroup)
            }
        case .openPickems(let groupId), .openLiveSlate(let groupId):
            selectDeepLinkGroup(groupId)
            selectedTab = .pickems
        case .openSelections(let groupId):
            selectDeepLinkGroup(groupId)
            selectedTab = .selections
        case .openSharedLeague(let groupId):
            handleSharedLeagueDeepLink(groupId: groupId)
        case .openLeagues(let groupId):
            handleNotificationLeaguesDeepLink(groupId: groupId)
        case .openHome:
            selectedTab = .home
        case .openDiscover:
            selectedTab = .leagues
        case .openSelectionDeadline(let groupId):
            selectDeepLinkGroup(groupId)
            pendingDeadlineEditor = CommissionerDeadlineTarget(kind: .selections, groupId: groupId, weekId: nil)
            pendingCommissionerSettings = true
            selectedTab = .leagues
        case .openGame, .openWeekPickems, .openLeaderboard:
            break
        }
    }

    /// Retry a tap that arrived before the membership list (app was killed).
    func flushPendingNotificationRoute() {
        guard let pending = pendingNotificationRoute else { return }
        handleDeepLink(pending)
    }

    func flushPendingSharedLeagueLink() {
        guard let groupId = pendingSharedLeagueGroupId else { return }
        guard groupService.hasCompletedInitialGroupLoad else { return }
        pendingSharedLeagueGroupId = nil
        handleSharedLeagueDeepLink(groupId: groupId)
    }

    private func handleNotificationLeaguesDeepLink(groupId: String?) {
        selectedTab = .leagues
        guard let groupId, !groupId.isEmpty else { return }
        guard groupService.groups.contains(where: { $0.id == groupId }) else { return }
        selectDeepLinkGroup(groupId)
    }

    private func handleSharedLeagueDeepLink(groupId: String?) {
        guard let groupId, !groupId.isEmpty else {
            selectedTab = .leagues
            return
        }
        guard authService.isAuthenticated else {
            pendingSharedLeagueGroupId = groupId
            selectedTab = .leagues
            return
        }
        if groupService.groups.contains(where: { $0.id == groupId }) {
            selectDeepLinkGroup(groupId)
            selectedTab = .leagues
            return
        }
        if groupService.hasCompletedInitialGroupLoad {
            Task { await presentJoinForSharedLeague(groupId: groupId) }
        } else {
            pendingSharedLeagueGroupId = groupId
            selectedTab = .leagues
        }
    }

    private func presentJoinForSharedLeague(groupId: String) async {
        selectedTab = .leagues
        guard authService.isAuthenticated else { return }
        if let listing = await groupService.fetchPublicLeagueListing(groupId: groupId),
           let code = PublicLeagueBrowse.joinCode(for: listing) {
            pendingInviteCode = code
        }
        present(.joinGroup)
    }

    private func applyNotificationLaunch(_ launch: NotificationLaunch, action: DeepLinkAction) {
        switch launch {
        case .deferred:
            pendingNotificationRoute = action
        case .home:
            pendingNotificationRoute = nil
            clearNotificationFocus()
            if case .gameDetail = presentedSheet {
                presentedSheet = nil
            }
            selectedTab = .home
        case .pickems(let groupId, let weekId, let gameId):
            pendingNotificationRoute = nil
            requestedLeaderboardThisWeek = false
            requestedLeaderboardGroupId = nil
            focusedWeekId = weekId
            focusedGameId = gameId
            groupService.selectGroup(id: groupId, weekId: weekId)
            selectedTab = .pickems
            if let gameId {
                present(.gameDetail(gameId: gameId))
            } else if case .gameDetail = presentedSheet {
                presentedSheet = nil
            }
        case .leaderboard(let groupId, let weekId):
            pendingNotificationRoute = nil
            focusedGameId = nil
            focusedWeekId = weekId
            if case .gameDetail = presentedSheet {
                presentedSheet = nil
            }
            requestedLeaderboardGroupId = groupId
            requestedLeaderboardThisWeek = true
            groupService.selectGroup(id: groupId, weekId: weekId)
            selectedTab = .leagues
        }
    }

    private func clearNotificationFocus() {
        focusedGameId = nil
        focusedWeekId = nil
        requestedLeaderboardThisWeek = false
        requestedLeaderboardGroupId = nil
    }

    private func selectDeepLinkGroup(_ groupId: String?) {
        pendingDeepLinkGroupId = groupId
        guard let groupId else { return }
        groupService.selectGroup(id: groupId)
    }

    func processPendingInviteIfNeeded() {
        guard pendingInviteCode != nil, authService.isAuthenticated else { return }
        present(.joinGroup)
    }

    func resetSession() {
        presentedSheet = nil
        pendingDeadlineEditor = nil
        pendingNotificationRoute = nil
        pendingSharedLeagueGroupId = nil
        focusedGameId = nil
        focusedWeekId = nil
        requestedLeaderboardThisWeek = false
        requestedLeaderboardGroupId = nil
        groupService.resetSession()
        pickService.resetSession()
        picksViewModel.resetForSession()
        chatService.stopObserving()
        alertCenterService.stop()
        notificationService.forgetPendingUser()
        SeasonLedgerLoader.clearAllCache()
    }

    func signOut() async throws {
        let uid = currentUserId
        LiveActivityController.suspend()
        await LiveActivityController.endAll()
        await LiveActivityController.drainTokenWrites()
        if let uid {
            await notificationService.clearStoredToken(for: uid)
        }
        try authService.signOut()
        resetSession()
    }
}
