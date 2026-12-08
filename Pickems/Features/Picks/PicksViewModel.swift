import SwiftUI

@MainActor
@Observable
final class PicksViewModel {
    var draftPicks: [String: String] = [:]
    var confidenceGameId: String?
    var espnGames: [ESPNGame] = []
    var isLoadingGames = false
    var livePickCards: [String: ESPNLiveGameCard] = [:]
    var teamRanks: TeamRankLookup = .empty
    var showConfirmSubmit = false
    var showConfirmNominations = false
    var selectionBrowseIntent: SelectionBrowseIntent = .own

    enum SelectionBrowseIntent: Equatable {
        case own
        case addFor(memberId: String, displayName: String)
        case replace(Nomination)
    }

    private var liveRefreshTask: Task<Void, Never>?
    /// Pull-to-refresh live scores in flight; the background loop must not overwrite them with a cached fetch.
    private var liveForceRefreshCount = 0
    private var liveResultsGeneration = 0
    private var saveDraftTask: Task<Void, Never>?
    /// Local Pickems waiting for a Firestore echo. Stale listener snapshots must not clobber this.
    private var pendingWritePicks: [String: String]?
    /// True while `savePickDraft` / submit is on the network. Tab resync must not wipe that.
    private var writeInFlight = false
    /// Commissioner Reopen Selections write on the network.
    var isReopeningSelections = false
    /// Commissioner Skip Selections callable in flight.
    var isSkippingSelections = false

    func resetForSession() {
        draftPicks = [:]
        confidenceGameId = nil
        resetPendingWrite()
        stopLiveRefresh()
        showConfirmSubmit = false
        showConfirmNominations = false
        isReopeningSelections = false
        isSkippingSelections = false
        selectionBrowseIntent = .own
        espnGames = []
        livePickCards = [:]
        teamRanks = .empty
    }

    func loadWeek(appState: AppState) async {
        await appState.syncSelectedWeek()
        // Always mirror server — including empty clears from Group Picks / commissioner wipe.
        resetPendingWrite()
        applyServerPicks(appState.pickService.userPick?.picks, confidenceGameId: appState.pickService.userPick?.confidenceGameId)
        refreshNominationSubmissionState(appState: appState)
    }

    // MARK: - Nomination submission (shared on PickService)

    func refreshNominationSubmissionState(appState: AppState) {
        appState.pickService.refreshNominationSubmissionState(
            groupId: appState.groupService.selectedGroup?.id,
            weekId: appState.groupService.currentWeek?.id,
            userId: appState.currentUserId
        )
    }

    func submitNominations(appState: AppState) {
        guard let groupId = appState.groupService.selectedGroup?.id,
              let weekId = appState.groupService.currentWeek?.id,
              let userId = appState.currentUserId else { return }
        appState.pickService.markNominationsSubmitted(groupId: groupId, weekId: weekId, userId: userId)
        PickemsHaptics.success()
    }

    /// Re-opens submitted Selections so a member can remove a game and pick another
    /// before the Selection deadline — same idea as Edit Pickems.
    func unlockSelectionsForEditing(appState: AppState) {
        guard let groupId = appState.groupService.selectedGroup?.id,
              let week = appState.groupService.currentWeek,
              let userId = appState.currentUserId,
              WeekTransition.canRemakeSelections(week) else { return }
        appState.pickService.clearNominationsSubmitted(groupId: groupId, weekId: week.id, userId: userId)
        PickemsHaptics.lightImpact()
    }

    /// Re-opens a submitted pick for editing before the deadline by saving it back as a draft.
    func unlockPicksForEditing(appState: AppState) {
        saveDraft(appState: appState)
        PickemsHaptics.lightImpact()
    }

    /// Mirrors Firestore picks into the local draft. Empty/nil clears stale Pickems so
    /// Group Picks clears and Picks-tab UI stay in sync. Blank team ids are dropped so
    /// tap-to-clear can be re-picked. In-flight local writes win until their echo arrives
    /// so a stale empty snapshot cannot wipe a re-pick. `force` is for local writes that
    /// already landed (commissioner clear, save) — those must beat a pending draft.
    func syncDraftFromServer(
        _ picks: [String: String]?,
        confidenceGameId: String? = nil,
        force: Bool = false
    ) {
        let cleaned = PickService.sanitizedPicks(picks ?? [:])
        if force {
            resetPendingWrite()
            applyServerPicks(cleaned, confidenceGameId: confidenceGameId)
            return
        }
        if let pending = pendingWritePicks {
            if cleaned == pending {
                pendingWritePicks = nil
                applyServerPicks(cleaned, confidenceGameId: confidenceGameId)
            }
            return
        }
        applyServerPicks(cleaned, confidenceGameId: confidenceGameId)
    }

    /// Opening the Picks tab: server `userPick` wins unless a save is on the wire.
    func resyncWhenVisible(appState: AppState) {
        resyncDraftIfIdle(
            from: appState.pickService.userPick?.picks,
            confidenceGameId: appState.pickService.userPick?.confidenceGameId
        )
        refreshNominationSubmissionState(appState: appState)
    }

    func resyncDraftIfIdle(from picks: [String: String]?, confidenceGameId: String? = nil) {
        if writeInFlight { return }
        pendingWritePicks = nil
        applyServerPicks(picks, confidenceGameId: confidenceGameId)
    }

    /// Test seam: mark a local write that must not be overwritten by a stale snapshot.
    func markPendingWrite(_ picks: [String: String], inFlight: Bool = false) {
        pendingWritePicks = PickService.sanitizedPicks(picks)
        writeInFlight = inFlight
    }

    /// Shown under the Pickems list while a save is waiting on the server.
    static let notSyncedCaption = "Not synced yet"

    /// A failed save must not leave picks on screen the server never took.
    /// Rolls the draft back to the last server pick unless a newer save is in flight.
    @discardableResult
    func revertFailedWrite(
        _ attempted: [String: String],
        serverPicks: [String: String]?,
        serverConfidenceGameId: String?
    ) -> Bool {
        guard pendingWritePicks == attempted else { return false }
        pendingWritePicks = nil
        writeInFlight = false
        applyServerPicks(serverPicks, confidenceGameId: serverConfidenceGameId)
        return true
    }

    /// A save that dropped started games echoes fewer picks than were attempted,
    /// so the pending draft would never match. Settle on what was saved.
    @discardableResult
    func applySkippedStartedGames(
        _ skipped: Set<String>,
        attempted: [String: String],
        saved: UserPick?
    ) -> Bool {
        guard !skipped.isEmpty, pendingWritePicks == attempted else { return false }
        pendingWritePicks = nil
        writeInFlight = false
        applyServerPicks(saved?.picks, confidenceGameId: saved?.confidenceGameId)
        return true
    }

    private func settleSuccessfulWrite(_ picks: [String: String], skipped: Set<String>, appState: AppState) {
        if applySkippedStartedGames(skipped, attempted: picks, saved: appState.pickService.userPick) {
            appState.pickService.errorMessage = UserFacingError.skippedStartedGamesMessage
        } else if pendingWritePicks == picks {
            writeInFlight = false
        }
    }

    /// Rules denials only blame kickoff when the attempt actually touched a started game.
    static func pickWriteErrorContext(
        attempted: [String: String],
        games: [SlateGame],
        week: WeekSummary?,
        now: Date = Date()
    ) -> UserFacingError.Context {
        guard let week,
              PickService.includesStartedGame(attempted, games: games, week: week, now: now) else {
            return .pickWrite
        }
        return .pickWriteStartedGame
    }

    func resetPendingWrite() {
        pendingWritePicks = nil
        writeInFlight = false
        saveDraftTask?.cancel()
        saveDraftTask = nil
    }

    private func applyServerPicks(_ picks: [String: String]?, confidenceGameId: String?) {
        let cleaned = PickService.sanitizedPicks(picks ?? [:])
        draftPicks = cleaned
        if let confidenceGameId, cleaned.keys.contains(confidenceGameId) {
            self.confidenceGameId = confidenceGameId
        } else {
            self.confidenceGameId = nil
        }
    }

    func startLiveRefresh(week: WeekSummary, appState: AppState) {
        liveRefreshTask = LiveScoreRefresh.start(existing: liveRefreshTask) { [weak self] in
            guard let self, self.liveForceRefreshCount == 0 else { return }
            await self.refreshLiveResults(week: week, appState: appState)
        }
    }

    func stopLiveRefresh() {
        LiveScoreRefresh.stop(&liveRefreshTask)
    }

    func loadESPNGames(appState: AppState) async {
        isLoadingGames = true
        defer { isLoadingGames = false }
        do {
            if let week = appState.groupService.currentWeek {
                espnGames = try await ESPNService.shared.fetchScoreboard(for: week)
            } else {
                let weekInfo = try await ESPNService.shared.currentWeek()
                let app = CFBWeekCalendar.resolve(espn: weekInfo)
                espnGames = try await ESPNService.shared.fetchScoreboard(
                    week: app.espnWeekNumber,
                    seasonType: weekInfo.seasonType
                ).matching(seasonYear: app.seasonYear, appWeekNumber: app.weekNumber)
            }
            teamRanks = TeamRankLookup(games: espnGames)
        } catch {
            espnGames = []
            teamRanks = .empty
            UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
        }
    }

    func beginAddSelection(for member: GroupMember, appState: AppState) {
        selectionBrowseIntent = .addFor(memberId: member.id, displayName: member.displayName)
        appState.present(.gameBrowse)
    }

    func beginReplaceSelection(_ nomination: Nomination, appState: AppState) {
        selectionBrowseIntent = .replace(nomination)
        appState.present(.gameBrowse)
    }

    /// ESPN eligible games for short-slate special weeks (W14/W15); nil on normal weeks or empty board.
    func selectionEligibleGameCount(week: WeekSummary, now: Date = Date()) -> Int? {
        guard CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week) else { return nil }
        guard !espnGames.isEmpty else { return nil }
        return ShortSlateCap.eligibleGameCount(from: espnGames, now: now)
    }

    func effectiveWeekSlateSize(
        week: WeekSummary,
        rules: GroupRules,
        memberCount: Int,
        now: Date = Date()
    ) -> Int {
        let expected = rules.expectedSlateSize(memberCount: memberCount)
        let weekSlate = week.slateSize > 0 ? week.slateSize : rules.slateSize
        return SelectionSlateReconcile.effectiveSlateSize(
            weekSlateSize: weekSlate,
            expected: expected,
            eligibleGameCount: selectionEligibleGameCount(week: week, now: now)
        )
    }

    func gameBrowseSelectionLimit(appState: AppState) -> Int {
        guard let week = appState.groupService.currentWeek,
              let group = appState.groupService.selectedGroup else { return 1 }
        let rules = group.rules
        let eligible = selectionEligibleGameCount(week: week)
        let perMember = max(
            week.selectionsPerMember > 0 ? week.selectionsPerMember : rules.selectionsPerMember,
            1
        )
        let noms = appState.pickService.nominations
        let slate = appState.pickService.slateGames
        let expected = rules.expectedSlateSize(memberCount: max(group.memberCount, 1))

        switch selectionBrowseIntent {
        case .replace:
            return 1
        case .addFor(let memberId, _):
            let used = noms.filter { $0.submittedBy == memberId }.count
            let unique = Set(noms.map(\.espnEventId) + slate.map(\.espnEventId)).count
            let slateSize = SelectionSlateReconcile.effectiveSlateSize(
                weekSlateSize: week.slateSize > 0 ? week.slateSize : rules.slateSize,
                expected: expected,
                eligibleGameCount: eligible
            )
            let remainingSlate = SelectionSlateReconcile.remainingSlateSlots(
                slateSize: slateSize,
                takenUniqueGames: unique
            )
            return max(0, min(perMember - used, remainingSlate))
        case .own:
            if usesCommissionerGameWrite(week: week, appState: appState) {
                let slateSize = SelectionSlateReconcile.effectiveSlateSize(
                    weekSlateSize: week.slateSize > 0 ? week.slateSize : rules.slateSize,
                    expected: expected,
                    eligibleGameCount: eligible
                )
                let current: Int
                if week.status == .picking {
                    current = slate.count
                } else {
                    current = max(
                        slate.count,
                        Set(noms.map(\.espnEventId) + slate.map(\.espnEventId)).count
                    )
                }
                return max(slateSize - current, 0)
            }
            let userId = appState.currentUserId ?? ""
            let used = noms.filter { $0.submittedBy == userId }.count
            let unique = Set(noms.map(\.espnEventId) + slate.map(\.espnEventId)).count
            let slateSize = SelectionSlateReconcile.effectiveSlateSize(
                weekSlateSize: week.slateSize,
                expected: expected,
                eligibleGameCount: eligible
            )
            let remainingSlate = SelectionSlateReconcile.remainingSlateSlots(
                slateSize: slateSize,
                takenUniqueGames: unique
            )
            return max(0, min(perMember - used, remainingSlate))
        }
    }

    /// True when the member still has personal slots but the league slate has no room.
    func isLeagueSlateFullForOwnSelections(appState: AppState) -> Bool {
        guard let week = appState.groupService.currentWeek,
              let group = appState.groupService.selectedGroup,
              week.status == .selection,
              week.selectionMode == .member else { return false }
        let rules = group.rules
        let perMember = max(
            week.selectionsPerMember > 0 ? week.selectionsPerMember : rules.selectionsPerMember,
            1
        )
        let userId = appState.currentUserId ?? ""
        let noms = appState.pickService.nominations
        let slate = appState.pickService.slateGames
        let used = noms.filter { $0.submittedBy == userId }.count
        guard used < perMember else { return false }
        let unique = Set(noms.map(\.espnEventId) + slate.map(\.espnEventId)).count
        let expected = rules.expectedSlateSize(memberCount: max(group.memberCount, 1))
        let slateSize = SelectionSlateReconcile.effectiveSlateSize(
            weekSlateSize: week.slateSize,
            expected: expected,
            eligibleGameCount: selectionEligibleGameCount(week: week)
        )
        return SelectionSlateReconcile.remainingSlateSlots(
            slateSize: slateSize,
            takenUniqueGames: unique
        ) <= 0
    }

    func saveBrowseSelections(
        _ games: [ESPNGame],
        appState: AppState
    ) async throws -> SelectionBrowseSaveResult {
        guard let group = appState.groupService.selectedGroup,
              let week = appState.groupService.currentWeek,
              appState.groupService.currentWeekGroupId == group.id else {
            throw PickService.PickError.unauthorized
        }
        return try await saveBrowseSelections(games, group: group, week: week, appState: appState)
    }

    /// `group` and `week` are the league the editor was opened on. Callers must
    /// not pass the live selection after a league switch — week ids are shared.
    func saveBrowseSelections(
        _ games: [ESPNGame],
        group: PickemGroup,
        week: WeekSummary,
        appState: AppState
    ) async throws -> SelectionBrowseSaveResult {
        guard let user = appState.authService.currentUser else {
            throw PickService.PickError.unauthorized
        }
        let empty = SelectionBrowseSaveResult(
            savedEventIds: [],
            collidedEventIds: [],
            collidedLabels: []
        )
        guard !games.isEmpty else { return empty }
        if let message = ScheduledGameEligibility.selectionRejectionMessage(for: games) {
            throw PickService.PickError.gameDisrupted(message)
        }

        let rules = group.rules
        switch selectionBrowseIntent {
        case .replace(let nomination):
            try await appState.pickService.replaceNomination(
                groupId: group.id,
                weekId: week.id,
                nomination: nomination,
                game: games[0],
                rules: rules,
                week: week,
                isCommissioner: appState.canOperateWeek,
                userId: user.id
            )
            return SelectionBrowseSaveResult(
                savedEventIds: [games[0].espnEventId],
                collidedEventIds: [],
                collidedLabels: []
            )
        case .addFor(let memberId, let displayName):
            let nominations = games.map {
                Nomination.fromESPNGame(
                    $0,
                    id: $0.espnEventId,
                    submittedBy: memberId,
                    submitterName: displayName
                )
            }
            return try await appState.pickService.submitNominations(
                groupId: group.id,
                weekId: week.id,
                nominations: nominations,
                rules: rules,
                week: week,
                memberIds: group.memberIds,
                isCommissioner: true,
                eligibleGameCount: selectionEligibleGameCount(week: week)
            )
        case .own:
            if usesCommissionerGameWrite(week: week, appState: appState) {
                return try await appState.pickService.submitCommissionerGames(
                    groupId: group.id,
                    weekId: week.id,
                    games: games.map { $0.toSlateGame() },
                    rules: rules,
                    week: week
                )
            }
            let nominations = games.map {
                Nomination.fromESPNGame(
                    $0,
                    id: $0.espnEventId,
                    submittedBy: user.id,
                    submitterName: user.displayName
                )
            }
            return try await appState.pickService.submitNominations(
                groupId: group.id,
                weekId: week.id,
                nominations: nominations,
                rules: rules,
                week: week,
                memberIds: group.memberIds,
                isCommissioner: appState.canOperateWeek,
                eligibleGameCount: selectionEligibleGameCount(week: week)
            )
        }
    }

    private func usesCommissionerGameWrite(week: WeekSummary, appState: AppState) -> Bool {
        guard appState.canOperateWeek else { return false }
        let selectionMode = week.selectionMode
        let operatorFill =
            (selectionMode == .member && week.isSelectionDeadlinePassed)
            || week.status == .picking
        return selectionMode == .commissioner || operatorFill
    }

    func saveDraft(appState: AppState) {
        guard let group = appState.groupService.selectedGroup,
              let week = appState.groupService.currentWeek,
              let user = appState.authService.currentUser else { return }
        let gameIds = Set(appState.pickService.slateGames.map(\.id))
        var picks = PickService.sanitizedPicks(draftPicks)
        if !gameIds.isEmpty {
            picks = picks.filter { gameIds.contains($0.key) }
        }
        if picks != draftPicks {
            draftPicks = picks
        }
        if let cid = confidenceGameId, !picks.keys.contains(cid) {
            confidenceGameId = nil
        }
        let confidenceToSave = group.rules.allowConfidencePick ? confidenceGameId : nil
        pendingWritePicks = picks
        writeInFlight = true
        let previous = saveDraftTask
        saveDraftTask = Task {
            _ = await previous?.value
            guard !Task.isCancelled else {
                if pendingWritePicks == picks { writeInFlight = false }
                return
            }
            do {
                let skipped = try await appState.pickService.savePickDraft(
                    groupId: group.id,
                    weekId: week.id,
                    userId: user.id,
                    displayName: user.displayName,
                    picks: picks,
                    confidenceGameId: confidenceToSave,
                    week: week,
                    allowLatePicks: group.rules.allowLatePicks
                )
                settleSuccessfulWrite(picks, skipped: skipped, appState: appState)
            } catch {
                // Server-confirmed copy: the optimistic local pick may still be in `userPick`
                // until the rolled-back snapshot lands.
                let serverPick = appState.pickService.lastConfirmedUserPick
                revertFailedWrite(
                    picks,
                    serverPicks: serverPick?.picks,
                    serverConfidenceGameId: serverPick?.confidenceGameId
                )
                UserFacingError.apply(
                    error,
                    to: &appState.pickService.errorMessage,
                    context: Self.pickWriteErrorContext(
                        attempted: picks,
                        games: appState.pickService.slateGames,
                        week: week
                    )
                )
            }
        }
    }

    func submitPicks(week: WeekSummary, appState: AppState) {
        guard let group = appState.groupService.selectedGroup,
              let user = appState.authService.currentUser else { return }
        let picks = PickService.sanitizedPicks(draftPicks)
        let confidence = group.rules.allowConfidencePick ? confidenceGameId : nil
        let ineligibleGameIds = Set(
            appState.pickService.slateGames.compactMap { game in
                allowsPicks(game) ? nil : game.id
            }
        )
        pendingWritePicks = picks
        writeInFlight = true
        Task {
            _ = await saveDraftTask?.value
            guard !Task.isCancelled else {
                if pendingWritePicks == picks { writeInFlight = false }
                return
            }
            do {
                let skipped = try await appState.pickService.submitPicks(
                    groupId: group.id,
                    weekId: week.id,
                    userId: user.id,
                    displayName: user.displayName,
                    picks: picks,
                    deadline: week.pickDeadline,
                    confidenceGameId: confidence,
                    allowLatePicks: group.rules.allowLatePicks,
                    week: week,
                    ineligibleGameIds: ineligibleGameIds
                )
                settleSuccessfulWrite(picks, skipped: skipped, appState: appState)
                PickemsHaptics.success()
            } catch {
                // Server-confirmed copy: the optimistic local pick may still be in `userPick`
                // until the rolled-back snapshot lands.
                let serverPick = appState.pickService.lastConfirmedUserPick
                revertFailedWrite(
                    picks,
                    serverPicks: serverPick?.picks,
                    serverConfidenceGameId: serverPick?.confidenceGameId
                )
                UserFacingError.apply(
                    error,
                    to: &appState.pickService.errorMessage,
                    context: Self.pickWriteErrorContext(
                        attempted: picks,
                        games: appState.pickService.slateGames,
                        week: week
                    )
                )
            }
        }
    }

    func lockRemainingGamesNow(groupId: String, weekId: String, appState: AppState) {
        Task {
            do {
                try await appState.groupService.lockRemainingGamesNow(
                    groupId: groupId,
                    weekId: weekId
                )
                PickemsHaptics.success()
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
            }
        }
    }

    func skipSelectionsPickAllEligible(appState: AppState) async throws {
        guard let group = appState.groupService.selectedGroup,
              let week = appState.groupService.currentWeek else {
            throw PickService.PickError.unauthorized
        }
        try await skipSelectionsPickAllEligible(groupId: group.id, week: week, appState: appState)
    }

    func skipSelectionsPickAllEligible(
        groupId: String,
        week: WeekSummary,
        appState: AppState
    ) async throws {
        guard appState.canOperateWeek,
              week.status == .selection else {
            throw PickService.PickError.unauthorized
        }
        guard !isSkippingSelections else { return }
        isSkippingSelections = true
        defer { isSkippingSelections = false }
        try await appState.pickService.skipSelectionsPickAllEligible(
            groupId: groupId,
            weekId: week.id,
            week: week
        )
    }

    func pickAllEligibleButtonTitle(week: WeekSummary, appState: AppState) -> String? {
        guard CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week),
              week.status == .selection,
              week.pickAllEligibleSlate != true else { return nil }
        let count = selectionEligibleGameCount(week: week) ?? espnGames.filter {
            ShortSlateCap.isEligibleSelectionGame($0)
        }.count
        guard count > 0 else { return nil }
        return "Skip Selections — pick all \(count) game\(count == 1 ? "" : "s")"
    }

    func openWeekWithCurrentSlate(
        groupId: String,
        week: WeekSummary,
        rules: GroupRules,
        appState: AppState
    ) {
        Task {
            do {
                try await appState.pickService.openWeekWithCurrentSlate(
                    groupId: groupId,
                    weekId: week.id,
                    rules: rules
                )
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
            }
        }
    }

    func reopenSelections(groupId: String, weekId: String, appState: AppState) {
        reopenSelectionsWithDeadline(
            deadline: nil,
            groupId: groupId,
            weekId: weekId,
            appState: appState
        )
    }

    /// Reopens Selections, clears the materialized slate, then sets the new deadline.
    /// When `deadline` is nil, only reopen + slate clear run (legacy call sites).
    func reopenSelectionsWithDeadline(
        deadline: Date?,
        groupId: String,
        weekId: String,
        appState: AppState
    ) {
        guard !isReopeningSelections else { return }
        guard let group = appState.groupService.groups.first(where: { $0.id == groupId }) else {
            appState.pickService.errorMessage = ReopenSelectionsPrompt.leagueUnavailableMessage
            PickemsHaptics.warning()
            return
        }
        guard let userId = appState.currentUserId else {
            appState.pickService.errorMessage = ReopenSelectionsPrompt.signInRequiredMessage
            PickemsHaptics.warning()
            return
        }
        let commissionerName = appState.authService.currentUser?.displayName ?? "Commissioner"
        isReopeningSelections = true
        Task {
            defer { isReopeningSelections = false }
            do {
                switch try await ReopenSelectionsWriter.perform(
                    deadline: deadline,
                    groupId: groupId,
                    weekId: weekId,
                    userId: userId,
                    commissionerName: commissionerName,
                    reopenWeekForSelections: appState.groupService.reopenWeekForSelections(groupId:weekId:),
                    setSelectionDeadline: appState.groupService.setSelectionDeadline(groupId:weekId:deadline:setByUserId:),
                    clearSlateGamesForSelectionReopen: appState.pickService.clearSlateGamesForSelectionReopen(groupId:weekId:commissionerUserId:commissionerName:)
                ) {
                case .deadlineSaveFailed:
                    appState.pickService.errorMessage =
                        ReopenSelectionsPrompt.deadlineSaveFailedAfterReopenMessage
                    PickemsHaptics.warning()
                case .completed:
                    PickemsHaptics.success()
                }
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
            }
        }
    }

    func setWeekPickMode(_ pickMode: PickMode?, resetWork: Bool, appState: AppState) {
        guard let group = appState.groupService.selectedGroup,
              let week = appState.groupService.currentWeek else { return }
        Task {
            do {
                if resetWork {
                    if !week.skipsSelection, WeekTransition.canReopenSelections(week) {
                        try await appState.groupService.reopenWeekForSelections(
                            groupId: group.id,
                            weekId: week.id
                        )
                    }
                    try await appState.pickService.resetWeekWorkForPickModeChange(
                        groupId: group.id,
                        weekId: week.id,
                        keepFixedSlate: week.skipsSelection
                    )
                    draftPicks = [:]
                    confidenceGameId = nil
                    resetPendingWrite()
                }
                try await appState.groupService.setWeekPickMode(
                    groupId: group.id,
                    weekId: week.id,
                    pickMode: pickMode,
                    week: week
                )
                PickemsHaptics.success()
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
            }
        }
    }

    func setSelectionDeadline(
        _ deadline: Date,
        groupId: String,
        weekId: String,
        appState: AppState
    ) {
        guard let userId = appState.currentUserId else { return }
        Task {
            do {
                try await appState.groupService.setSelectionDeadline(
                    groupId: groupId,
                    weekId: weekId,
                    deadline: deadline,
                    setByUserId: userId
                )
                PickemsHaptics.success()
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
            }
        }
    }

    /// Commissioner sets/extends pick deadline; optionally reopens a locked week and unlocks submissions.
    /// `groupId`, `weekId`, and `isRollingLock` are the week the editor opened on.
    func setPickDeadline(
        _ deadline: Date,
        groupId: String,
        weekId: String,
        isRollingLock: Bool,
        reopenWeek: Bool,
        unlockMemberPicks: Bool,
        appState: AppState
    ) {
        Task {
            do {
                if reopenWeek {
                    try await appState.groupService.reopenWeekForPicking(
                        groupId: groupId,
                        weekId: weekId,
                        deadline: deadline,
                        isRollingLock: isRollingLock
                    )
                } else {
                    try await appState.groupService.setPickDeadline(
                        groupId: groupId,
                        weekId: weekId,
                        deadline: deadline,
                        isRollingLock: isRollingLock
                    )
                }
                if unlockMemberPicks {
                    try await appState.pickService.commissionerUnlockAllPicks(
                        groupId: groupId,
                        weekId: weekId
                    )
                }
                PickemsHaptics.success()
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
            }
        }
    }

    func castSelectionVeto(_ nomination: Nomination, appState: AppState) {
        guard let group = appState.groupService.selectedGroup,
              let week = appState.groupService.currentWeek,
              let userId = appState.currentUserId else { return }
        Task {
            do {
                try await appState.pickService.castSelectionVeto(
                    groupId: group.id,
                    weekId: week.id,
                    nomination: nomination,
                    rules: group.rules,
                    week: week,
                    userId: userId
                )
                PickemsHaptics.success()
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
                PickemsHaptics.warning()
            }
        }
    }

    func removeNomination(_ nomination: Nomination, rules: GroupRules, appState: AppState) {
        guard let group = appState.groupService.selectedGroup,
              let week = appState.groupService.currentWeek,
              appState.groupService.currentWeekGroupId == group.id else { return }
        removeNomination(nomination, groupId: group.id, week: week, rules: rules, appState: appState)
    }

    func removeNomination(
        _ nomination: Nomination,
        groupId: String,
        week: WeekSummary,
        rules: GroupRules,
        appState: AppState
    ) {
        guard let userId = appState.currentUserId else { return }
        Task {
            do {
                try await appState.pickService.removeNomination(
                    groupId: groupId,
                    weekId: week.id,
                    nomination: nomination,
                    rules: rules,
                    week: week,
                    isCommissioner: appState.canOperateWeek,
                    userId: userId
                )
                let eventId = nomination.espnEventId
                for game in appState.pickService.slateGames where game.espnEventId == eventId || game.id == eventId {
                    draftPicks.removeValue(forKey: game.id)
                    if confidenceGameId == game.id { confidenceGameId = nil }
                }
                draftPicks.removeValue(forKey: eventId)
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
            }
        }
    }

    func removeCommissionerGame(
        _ game: SlateGame,
        groupId: String,
        week: WeekSummary,
        appState: AppState
    ) {
        Task {
            do {
                try await appState.pickService.removeCommissionerGame(
                    groupId: groupId,
                    weekId: week.id,
                    gameId: game.id,
                    week: week
                )
                draftPicks.removeValue(forKey: game.id)
                if confidenceGameId == game.id {
                    confidenceGameId = nil
                }
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
            }
        }
    }

    func updateSpread(
        _ game: SlateGame,
        spread: Double,
        spreadTeamId: String,
        groupId: String,
        week: WeekSummary,
        appState: AppState
    ) {
        guard !WeekTransition.isSpreadLocked(game, week: week) else { return }
        Task {
            do {
                try await appState.pickService.updateGameSpread(
                    groupId: groupId,
                    weekId: week.id,
                    game: game,
                    spread: spread,
                    spreadTeamId: spreadTeamId,
                    week: week
                )
            } catch {
                UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
            }
        }
    }

    func bulkImportScheduled(week: WeekSummary, rules: GroupRules, appState: AppState) async {
        guard let group = appState.groupService.selectedGroup else { return }
        do {
            let espn = try await ESPNService.shared.fetchScoreboard(for: week)
            let scheduled = ScheduledGameEligibility
                .gamesEligibleForScheduledImport(espn)
                .map { $0.toSlateGame() }
            try await appState.pickService.bulkImportGames(
                groupId: group.id,
                weekId: week.id,
                games: scheduled,
                rules: rules,
                week: week
            )
            PickemsHaptics.success()
        } catch {
            UserFacingError.apply(error, to: &appState.pickService.errorMessage, context: .write)
        }
    }

    /// ESPN label for this event. A loaded live card wins, even when its label is nil.
    func disruptionLabel(forEventId espnEventId: String) -> String? {
        ScheduledGameEligibility.resolvedStatusLabel(
            liveCardPresent: livePickCards[espnEventId] != nil,
            liveLabel: livePickCards[espnEventId]?.statusLabel,
            espnLabel: espnGames.first {
                $0.espnEventId == espnEventId || $0.id == espnEventId
            }?.statusLabel
        )
    }

    func allowsPicks(_ game: SlateGame) -> Bool {
        if game.status == .voided { return false }
        guard ScheduledGameEligibility.canSelectOrPick(
            statusLabel: disruptionLabel(forEventId: game.espnEventId)
        ) else { return false }
        return !BowlCatalogClientSeed.teamsPending(game)
    }

    func pickBlockCaption(_ game: SlateGame) -> String? {
        if game.status == .voided {
            return SlateGame.GameStatus.voidedDisplayTitle
        }
        if BowlCatalogClientSeed.teamsPending(game) {
            return "Teams not set yet"
        }
        return ESPNService.canonicalDisruptionLabel(disruptionLabel(forEventId: game.espnEventId))
    }

    func refreshLiveNow(appState: AppState, forceRefresh: Bool = true) async {
        guard let week = appState.groupService.currentWeek else { return }
        if forceRefresh { liveForceRefreshCount += 1 }
        defer { if forceRefresh { liveForceRefreshCount = max(0, liveForceRefreshCount - 1) } }
        await refreshLiveResults(week: week, appState: appState, forceRefresh: forceRefresh)
    }

    private func refreshLiveResults(
        week: WeekSummary,
        appState: AppState,
        forceRefresh: Bool = false
    ) async {
        let slateIds = Set(appState.pickService.slateGames.map(\.espnEventId))
        let hasNominations = !appState.pickService.nominations.isEmpty
        guard !slateIds.isEmpty || hasNominations else { return }
        if !forceRefresh, liveForceRefreshCount > 0 { return }
        liveResultsGeneration += 1
        let generation = liveResultsGeneration
        do {
            let cards = try await ESPNService.shared.liveGameCards(
                for: week,
                slateEventIds: slateIds,
                userPicks: draftPicks,
                slateGames: appState.pickService.slateGames,
                forceRefresh: forceRefresh,
                pickMode: appState.selectedPickMode
            )
            guard generation == liveResultsGeneration else { return }
            if !forceRefresh, liveForceRefreshCount > 0 { return }
            livePickCards = Dictionary(uniqueKeysWithValues: cards.map { ($0.espnEventId, $0) })
            teamRanks = teamRanks.merging(TeamRankLookup(cards: cards))
        } catch {
            // Live refresh is best-effort during locked weeks.
        }
    }

    func ensureTeamRanks(appState: AppState) async {
        guard teamRanks.isEmpty else { return }
        await loadESPNGames(appState: appState)
    }
}

/// Keeps the shared Picks draft in sync with `PickService.userPick` from any screen.
private struct PicksDraftSyncModifier: ViewModifier {
    @Environment(AppState.self) private var appState

    func body(content: Content) -> some View {
        content
            .onChange(of: appState.pickService.userPick) { _, newPick in
                appState.picksViewModel.syncDraftFromServer(
                    newPick?.picks,
                    confidenceGameId: newPick?.confidenceGameId
                )
            }
            .onChange(of: appState.pickService.userPickEpoch) { _, _ in
                appState.picksViewModel.syncDraftFromServer(
                    appState.pickService.userPick?.picks,
                    confidenceGameId: appState.pickService.userPick?.confidenceGameId,
                    force: true
                )
            }
            .onChange(of: appState.pickService.nominations) { _, _ in
                appState.picksViewModel.refreshNominationSubmissionState(appState: appState)
            }
    }
}

extension View {
    func syncPicksDraftFromServer() -> some View {
        modifier(PicksDraftSyncModifier())
    }
}
