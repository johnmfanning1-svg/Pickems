import Foundation
import FirebaseAuth
import FirebaseFirestore

@MainActor
@Observable
final class PickService {
    var nominations: [Nomination] = []
    var slateGames: [SlateGame] = []
    /// Games plus any nominations not already on the slate — used while `.selection`
    /// after Reopen, when commissioner-mode games may have been copied to noms.
    var displaySlateGames: [SlateGame] {
        SlateGameDecoding.mergedSlate(games: slateGames, nominations: nominations)
    }
    var userPick: UserPick?
    /// True while the own-pick doc has local writes the server hasn't confirmed.
    private(set) var userPickHasPendingWrites = false
    /// Last own pick the server confirmed (no pending local writes). A failed save
    /// rolls the draft back to this, never to the optimistic local copy.
    private(set) var lastConfirmedUserPick: UserPick?
    /// Bumped when a local commissioner set/clear (or week reset) must beat a
    /// pending Picks-tab draft, including empty wipes from Group Pickems.
    private(set) var userPickEpoch = 0
    /// Shared Selections "submitted" ack so Groups and the Picks tab cannot diverge.
    private(set) var didSubmitNominations = false
    var allPicks: [UserPick] = []
    /// Public per-game pick projection for rolling lock. Empty until games start.
    var revealedPicksByGameId: [String: RevealedGamePicks] = [:]
    var submissions: [PickSubmission] = []
    /// Successful vetoes this week. A member cannot renominate their own vetoed game.
    var vetoes: [SelectionVeto] = []
    /// Eligible vote counts keyed by nomination id. Voter names are not included.
    var vetoTallies: [String: Int] = [:]
    /// Nomination ids the signed-in member has already voted on.
    var myVetoNominationIds: Set<String> = []
    var isLoading = false
    var errorMessage: String?

    /// Lazy so constructing `AppState` cannot touch Firestore before Firebase configure.
    @ObservationIgnored
    private lazy var db = Firestore.firestore()
    @ObservationIgnored
    private var nominationsListener: ListenerRegistration?
    @ObservationIgnored
    private var gamesListener: ListenerRegistration?
    @ObservationIgnored
    private var pickListener: ListenerRegistration?
    @ObservationIgnored
    private var revealedPicksListener: ListenerRegistration?
    @ObservationIgnored
    private var submissionsListener: ListenerRegistration?
    private var vetoesListener: ListenerRegistration?
    private var vetoTalliesListener: ListenerRegistration?
    private var ownVetoRefreshGeneration = 0
    @ObservationIgnored
    private var observedUserId: String?
    @ObservationIgnored
    private var observedGroupId: String?
    /// Week the live pick listeners are attached to. Views hide stale lists when this lags `currentWeek`.
    private(set) var observedWeekId: String?
    /// League the slate, nominations, and submissions belong to.
    var observingGroupId: String? { observedGroupId }
    /// True after the games listener has delivered a snapshot for `observedWeekId`.
    private(set) var didLoadSlateGames = false
    /// True after nominations have been delivered for `observedWeekId`.
    private(set) var didLoadNominations = false
    /// True after veto records have been delivered for `observedWeekId`.
    private(set) var didLoadVetoes = false
    /// Invalidates in-flight `savePickDraft` local mirrors after a later clear/set.
    @ObservationIgnored
    private var userPickWriteGeneration = 0
    /// Week id currently being moved from Selection to Pickems.
    @ObservationIgnored
    private var openingPickemsWeekId: String?
    /// Fired after nominations or slate games change so a full slate can open Pickems.
    @ObservationIgnored
    var onSlateChanged: (() -> Void)?

    func observeWeek(groupId: String, weekId: String, userId: String) {
        if observedGroupId == groupId, observedWeekId == weekId, observedUserId == userId,
           gamesListener != nil {
            return
        }
        nominationsListener?.remove()
        gamesListener?.remove()
        pickListener?.remove()
        revealedPicksListener?.remove()
        submissionsListener?.remove()
        vetoesListener?.remove()
        vetoTalliesListener?.remove()
        nominations = []
        slateGames = []
        vetoes = []
        vetoTallies = [:]
        myVetoNominationIds = []
        didLoadSlateGames = false
        didLoadNominations = false
        didLoadVetoes = false
        ownVetoRefreshGeneration += 1
        observedUserId = userId
        observedGroupId = groupId
        observedWeekId = weekId
        userPickWriteGeneration += 1
        userPick = nil
        userPickHasPendingWrites = false
        lastConfirmedUserPick = nil
        userPickEpoch += 1
        allPicks = []
        revealedPicksByGameId = [:]
        submissions = []
        refreshNominationSubmissionState(groupId: groupId, weekId: weekId, userId: userId)

        nominationsListener = db.week(groupId: groupId, weekId: weekId)
            .nominations
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    guard self.observedWeekId == weekId else { return }
                    if let error {
                        UserFacingError.apply(error, to: &self.errorMessage, context: .listener)
                        self.didLoadNominations = true
                        AppEvents.failure(.picksListenerError, error: error, metadata: [
                            "listener": "nominations",
                            "group_id": groupId,
                            "week_id": weekId,
                        ], recordNonFatal: false)
                        return
                    }
                    self.nominations = snapshot?.documents.compactMap { try? $0.data(as: Nomination.self) } ?? []
                    self.didLoadNominations = true
                    self.refreshOwnVetoVotes(groupId: groupId, weekId: weekId, userId: userId)
                    self.onSlateChanged?()
                }
            }

        gamesListener = db.week(groupId: groupId, weekId: weekId)
            .games
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    guard self.observedWeekId == weekId else { return }
                    if let error {
                        UserFacingError.apply(error, to: &self.errorMessage, context: .listener)
                        AppEvents.failure(.picksListenerError, error: error, metadata: [
                            "listener": "games",
                            "group_id": groupId,
                            "week_id": weekId,
                        ], recordNonFatal: false)
                        return
                    }
                    self.slateGames = SlateGameDecoding.sortedByKickoff(
                        snapshot?.documents.compactMap { doc in
                            SlateGame.fromDocument(id: doc.documentID, data: doc.data())
                        } ?? []
                    )
                    self.didLoadSlateGames = true
                    self.onSlateChanged?()
                }
            }

        pickListener = db.week(groupId: groupId, weekId: weekId)
            .picks.document(userId)
            .addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    guard self.observedWeekId == weekId else { return }
                    if let error {
                        UserFacingError.apply(error, to: &self.errorMessage, context: .listener)
                        AppEvents.failure(.picksListenerError, error: error, metadata: [
                            "listener": "user_pick",
                            "group_id": groupId,
                            "week_id": weekId,
                        ], recordNonFatal: false)
                        return
                    }
                    let pick = try? snapshot?.data(as: UserPick.self)
                    let pending = snapshot?.metadata.hasPendingWrites ?? false
                    self.userPickHasPendingWrites = pending
                    self.lastConfirmedUserPick = Self.confirmedPick(
                        current: self.lastConfirmedUserPick,
                        snapshotPick: pick,
                        hasPendingWrites: pending
                    )
                    // Metadata-only snapshot (server confirmed a local write): nothing else changed.
                    // Skipping also skips the pick-count reconcile, which already ran for this data.
                    guard pick != self.userPick else { return }
                    self.userPick = pick
                    // Pre-deadline list queries fail; keep own pick visible in Group Picks.
                    self.mergeOwnPickIntoAllPicks(pick)
                    if let pick, !pick.picks.isEmpty {
                        Task { await self.reconcileOwnSubmissionPickCount(
                            groupId: groupId,
                            weekId: weekId,
                            pick: pick
                        ) }
                    }
                }
            }

        revealedPicksListener = db.week(groupId: groupId, weekId: weekId)
            .revealedPicks
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    guard self.observedWeekId == weekId else { return }
                    if let error {
                        UserFacingError.apply(error, to: &self.errorMessage, context: .listener)
                        AppEvents.failure(.picksListenerError, error: error, metadata: [
                            "listener": "revealed_picks",
                            "group_id": groupId,
                            "week_id": weekId,
                        ], recordNonFatal: false)
                        return
                    }
                    var map: [String: RevealedGamePicks] = [:]
                    for doc in snapshot?.documents ?? [] {
                        let data = doc.data()
                        let picks = data["picks"] as? [String: String] ?? [:]
                        let confidence = data["confidenceUserIds"] as? [String] ?? []
                        map[doc.documentID] = RevealedGamePicks(
                            id: doc.documentID,
                            picks: picks,
                            confidenceUserIds: confidence
                        )
                    }
                    self.revealedPicksByGameId = map
                }
            }

        submissionsListener = db.week(groupId: groupId, weekId: weekId)
            .collection(FirestoreCollection.submissions)
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    guard self.observedWeekId == weekId else { return }
                    if let error {
                        UserFacingError.apply(error, to: &self.errorMessage, context: .listener)
                        AppEvents.failure(.picksListenerError, error: error, metadata: [
                            "listener": "submissions",
                            "group_id": groupId,
                            "week_id": weekId,
                        ], recordNonFatal: false)
                        return
                    }
                    self.submissions = snapshot?.documents.compactMap {
                        try? $0.data(as: PickSubmission.self)
                    } ?? []
                }
            }

        let weekRef = db.week(groupId: groupId, weekId: weekId)
        vetoesListener = weekRef.vetoes.addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                guard self.observedWeekId == weekId else { return }
                if let error {
                    UserFacingError.apply(error, to: &self.errorMessage, context: .listener)
                    self.didLoadVetoes = true
                    return
                }
                self.vetoes = snapshot?.documents.compactMap { try? $0.data(as: SelectionVeto.self) } ?? []
                self.didLoadVetoes = true
            }
        }
        vetoTalliesListener = weekRef.vetoTallies.addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                guard self.observedWeekId == weekId else { return }
                if error != nil { return }
                var counts: [String: Int] = [:]
                for doc in snapshot?.documents ?? [] {
                    counts[doc.documentID] = doc.data()["count"] as? Int ?? 0
                }
                self.vetoTallies = counts
            }
        }
    }

    func resetSession() {
        nominationsListener?.remove()
        gamesListener?.remove()
        pickListener?.remove()
        revealedPicksListener?.remove()
        submissionsListener?.remove()
        vetoesListener?.remove()
        vetoTalliesListener?.remove()
        nominationsListener = nil
        gamesListener = nil
        pickListener = nil
        revealedPicksListener = nil
        submissionsListener = nil
        vetoesListener = nil
        vetoTalliesListener = nil
        nominations = []
        slateGames = []
        vetoes = []
        vetoTallies = [:]
        myVetoNominationIds = []
        didLoadSlateGames = false
        didLoadNominations = false
        didLoadVetoes = false
        ownVetoRefreshGeneration += 1
        observedUserId = nil
        observedGroupId = nil
        observedWeekId = nil
        userPickWriteGeneration += 1
        userPick = nil
        userPickHasPendingWrites = false
        lastConfirmedUserPick = nil
        userPickEpoch += 1
        allPicks = []
        revealedPicksByGameId = [:]
        submissions = []
        didSubmitNominations = false
        errorMessage = nil
        isLoading = false
    }

    // MARK: - Selections submitted acknowledgement (shared)

    private func nominationsSubmittedKey(groupId: String, weekId: String, userId: String) -> String {
        "pickems.nominationsSubmitted.\(groupId).\(weekId).\(userId)"
    }

    func refreshNominationSubmissionState(groupId: String?, weekId: String?, userId: String?) {
        guard let groupId, let weekId, let userId else {
            didSubmitNominations = false
            return
        }
        didSubmitNominations = UserDefaults.standard.bool(
            forKey: nominationsSubmittedKey(groupId: groupId, weekId: weekId, userId: userId)
        )
    }

    func markNominationsSubmitted(groupId: String, weekId: String, userId: String) {
        UserDefaults.standard.set(
            true,
            forKey: nominationsSubmittedKey(groupId: groupId, weekId: weekId, userId: userId)
        )
        if userId == Auth.auth().currentUser?.uid {
            didSubmitNominations = true
        }
    }

    func clearNominationsSubmitted(groupId: String, weekId: String, userId: String) {
        UserDefaults.standard.set(
            false,
            forKey: nominationsSubmittedKey(groupId: groupId, weekId: weekId, userId: userId)
        )
        if userId == Auth.auth().currentUser?.uid {
            didSubmitNominations = false
        }
    }

    func loadAllPicks(groupId: String, weekId: String) async {
        let picksQuery = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
            .collection("picks")
        do {
            let snapshot = try await picksQuery.getDocuments(source: .server)
            applyAllPicksSnapshot(snapshot)
        } catch {
            // Before lock/deadline, rules hide other members' picks — expected, not a user error.
            // Collection list fails; explicitly get picks/{uid} (readable for self) and merge.
            if UserFacingError.isPermissionDenied(error) {
                // Keep only self while list is denied — never drop an in-memory own pick before get.
                let ownId = Auth.auth().currentUser?.uid
                allPicks = allPicks.filter { $0.userId == ownId }
                mergeOwnPickIntoAllPicks(userPick)
                await fetchAndMergeOwnPick(groupId: groupId, weekId: weekId)
                AppLog.notice(AppLog.firestore, "loadAllPicks deferred until picks are public", metadata: [
                    "group_id": groupId,
                    "week_id": weekId,
                    "own_pick_loaded": allPicks.isEmpty ? "false" : "true",
                ])
                if let current = errorMessage, UserFacingError.looksLikePermissionMessage(current) {
                    errorMessage = nil
                }
                return
            }
            if UserFacingError.isServerSourceUnavailable(error) {
                AppLog.notice(AppLog.firestore, "loadAllPicks server hop failed; falling back to cache", metadata: [
                    "group_id": groupId,
                    "week_id": weekId,
                ])
                do {
                    let snapshot = try await picksQuery.getDocuments()
                    applyAllPicksSnapshot(snapshot)
                    errorMessage = UserFacingError.refreshUnavailableMessage
                    return
                } catch {
                    UserFacingError.apply(error, to: &errorMessage)
                    return
                }
            }
            UserFacingError.apply(error, to: &errorMessage)
        }
    }

    private func applyAllPicksSnapshot(_ snapshot: QuerySnapshot) {
        allPicks = snapshot.documents.compactMap { try? $0.data(as: UserPick.self) }
        // Ensure own pick stays present even if the list snapshot raced ahead of a write.
        mergeOwnPickIntoAllPicks(userPick)
        if let current = errorMessage, UserFacingError.looksLikePermissionMessage(current) {
            errorMessage = nil
        }
    }

    /// One-shot server fetch for pull-to-refresh. Does not tear down live listeners.
    func refreshFromServer(groupId: String, weekId: String, userId: String) async {
        isLoading = true
        defer { isLoading = false }
        let weekRef = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
        do {
            try await applyWeekRefreshPayload(
                weekRef: weekRef,
                groupId: groupId,
                weekId: weekId,
                userId: userId,
                source: .server
            )
            errorMessage = nil
        } catch {
            if UserFacingError.isServerSourceUnavailable(error) {
                AppLog.notice(AppLog.firestore, "refreshFromServer server hop failed; falling back to cache", metadata: [
                    "group_id": groupId,
                    "week_id": weekId,
                ])
                do {
                    try await applyWeekRefreshPayload(
                        weekRef: weekRef,
                        groupId: groupId,
                        weekId: weekId,
                        userId: userId,
                        source: .default
                    )
                    // Server refresh failed but cache/default recovered — soft banner, keep UI.
                    errorMessage = UserFacingError.refreshUnavailableMessage
                } catch {
                    UserFacingError.apply(error, to: &errorMessage)
                }
            } else {
                UserFacingError.apply(error, to: &errorMessage)
            }
        }
        await loadAllPicks(groupId: groupId, weekId: weekId)
    }

    private func applyWeekRefreshPayload(
        weekRef: DocumentReference,
        groupId: String,
        weekId: String,
        userId: String,
        source: FirestoreSource
    ) async throws {
        async let nomsSnap = weekRef.collection("nominations").getDocuments(source: source)
        async let gamesSnap = weekRef.collection("games").getDocuments(source: source)
        async let pickSnap = weekRef.collection("picks").document(userId).getDocument(source: source)
        async let subsSnap = weekRef.collection("submissions").getDocuments(source: source)
        let (nominationsSnap, gamesSnapshot, ownPickSnap, submissionsSnap) = try await (
            nomsSnap, gamesSnap, pickSnap, subsSnap
        )
        // Observation can remount during this await. Apply the payload for the
        // week we fetched; re-observe if listeners landed on a different week.
        if observedWeekId != weekId || observedGroupId != groupId {
            observeWeek(groupId: groupId, weekId: weekId, userId: userId)
        }
        nominations = nominationsSnap.documents.compactMap { try? $0.data(as: Nomination.self) }
        slateGames = SlateGameDecoding.sortedByKickoff(
            gamesSnapshot.documents.compactMap { doc in
                SlateGame.fromDocument(id: doc.documentID, data: doc.data())
            }
        )
        if ownPickSnap.exists, let pick = try? ownPickSnap.data(as: UserPick.self) {
            userPick = pick
            mergeOwnPickIntoAllPicks(pick)
        }
        submissions = submissionsSnap.documents.compactMap { try? $0.data(as: PickSubmission.self) }
        refreshNominationSubmissionState(groupId: groupId, weekId: weekId, userId: userId)
    }

    /// Upserts the signed-in member's pick into `allPicks` without wiping other entries.
    /// Empty unlocked picks are removed so commissioner clears don't leave ghost rows.
    func mergeOwnPickIntoAllPicks(_ pick: UserPick?) {
        guard let pick else { return }
        if pick.picks.isEmpty && !pick.isLocked {
            allPicks.removeAll { $0.userId == pick.userId }
            return
        }
        if let idx = allPicks.firstIndex(where: { $0.userId == pick.userId }) {
            allPicks[idx] = pick
        } else {
            allPicks.append(pick)
        }
    }

    static func mergingRevealedPicks(
        base: [UserPick],
        revealed: [String: RevealedGamePicks],
        members: [GroupMember] = []
    ) -> [UserPick] {
        var map = Dictionary(uniqueKeysWithValues: base.map { ($0.userId, $0) })
        for (gameId, revealedGame) in revealed {
            for (uid, teamId) in revealedGame.picks {
                var pick = map[uid] ?? UserPick(
                    id: uid,
                    userId: uid,
                    displayName: members.first(where: { $0.id == uid })?.displayName ?? uid,
                    picks: [:],
                    submittedAt: nil,
                    isLocked: false
                )
                pick.picks[gameId] = teamId
                if revealedGame.confidenceUserIds.contains(uid) {
                    pick.confidenceGameId = gameId
                }
                map[uid] = pick
            }
        }
        return Array(map.values)
    }

    func boardPicksByUserId(members: [GroupMember], ownUserId: String?) -> [String: UserPick] {
        var merged = Self.mergingRevealedPicks(
            base: allPicks,
            revealed: revealedPicksByGameId,
            members: members
        )
        var map = Dictionary(uniqueKeysWithValues: merged.map { ($0.userId, $0) })
        if let own = userPick {
            map[own.userId] = own
        } else if let ownUserId, let existing = map[ownUserId] {
            map[ownUserId] = existing
        }
        return map
    }

    /// Backfill public `pickCount` on submissions written before that field existed,
    /// so Group Picks can show 3/3 without waiting for the week to lock.
    private func reconcileOwnSubmissionPickCount(
        groupId: String,
        weekId: String,
        pick: UserPick
    ) async {
        let existing = submissions.first { $0.userId == pick.userId }
        let needsCount = (existing?.pickCount ?? 0) < pick.picks.count
        let needsLock = pick.isLocked && existing?.isLocked != true
        guard needsCount || needsLock || existing == nil else { return }
        do {
            try await syncSubmission(
                groupId: groupId,
                weekId: weekId,
                userId: pick.userId,
                displayName: pick.displayName,
                isLocked: pick.isLocked,
                submittedAt: pick.submittedAt,
                pickCount: pick.picks.count
            )
        } catch {
            AppLog.notice(AppLog.firestore, "reconcileOwnSubmissionPickCount failed", metadata: [
                "group_id": groupId,
                "week_id": weekId,
                "error": error.localizedDescription,
            ])
        }
    }

    /// Document get for `picks/{currentUid}` — allowed pre-deadline when collection list is not.
    private func fetchAndMergeOwnPick(groupId: String, weekId: String) async {
        let uid = Auth.auth().currentUser?.uid
        if let uid {
            do {
                let snapshot = try await db.week(groupId: groupId, weekId: weekId)
                    .picks.document(uid)
                    .getDocument()
                if snapshot.exists, let pick = try? snapshot.data(as: UserPick.self) {
                    userPick = pick
                    mergeOwnPickIntoAllPicks(pick)
                    return
                }
            } catch {
                AppLog.notice(AppLog.firestore, "fetchAndMergeOwnPick get failed", metadata: [
                    "group_id": groupId,
                    "week_id": weekId,
                    "error": error.localizedDescription,
                ])
            }
        }
        mergeOwnPickIntoAllPicks(userPick)
    }

    /// Drops blank game/team ids so a cleared Pickem is stored as "no pick", not a fake selection.
    nonisolated static func sanitizedPicks(_ picks: [String: String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: picks.compactMap { key, value in
            let gameId = key.trimmingCharacters(in: .whitespacesAndNewlines)
            let teamId = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !gameId.isEmpty, !teamId.isEmpty else { return nil }
            return (gameId, teamId)
        })
    }

    static func preservingLockedPicks(
        incoming: [String: String],
        existing: [String: String],
        games: [SlateGame],
        week: WeekSummary
    ) -> [String: String] {
        var result = incoming
        for game in games where WeekTransition.isGameLocked(game, week: week) {
            if let old = existing[game.id] {
                result[game.id] = old
            } else {
                result.removeValue(forKey: game.id)
            }
        }
        return result
    }

    /// Server-confirmed own pick: a snapshot with pending local writes keeps the prior one.
    static func confirmedPick(
        current: UserPick?,
        snapshotPick: UserPick?,
        hasPendingWrites: Bool
    ) -> UserPick? {
        hasPendingWrites ? current : snapshotPick
    }

    /// True when any picked game has already started, so a rules denial means kickoff.
    static func includesStartedGame(
        _ picks: [String: String],
        games: [SlateGame],
        week: WeekSummary,
        now: Date = Date()
    ) -> Bool {
        games.contains { game in
            picks[game.id] != nil && WeekTransition.gameHasStarted(
                gameId: game.id,
                kickoff: game.kickoff,
                status: game.status,
                week: week,
                now: now
            )
        }
    }

    /// First save has no server doc to fall back on. Drop picks on games that already
    /// started so one kicked-off game cannot make the rules reject the whole write.
    static func droppingStartedGames(
        _ picks: [String: String],
        games: [SlateGame],
        week: WeekSummary,
        now: Date = Date()
    ) -> [String: String] {
        var result = picks
        for game in games where WeekTransition.gameHasStarted(
            gameId: game.id,
            kickoff: game.kickoff,
            status: game.status,
            week: week,
            now: now
        ) {
            result.removeValue(forKey: game.id)
        }
        return result
    }

    func submitNomination(
        groupId: String,
        weekId: String,
        nomination: Nomination,
        rules: GroupRules,
        week: WeekSummary,
        memberIds: [String],
        isCommissioner: Bool = false
    ) async throws {
        let result = try await submitNominations(
            groupId: groupId,
            weekId: weekId,
            nominations: [nomination],
            rules: rules,
            week: week,
            memberIds: memberIds,
            isCommissioner: isCommissioner
        )
        if result.savedCount > 0 { return }
        if !result.collidedEventIds.isEmpty { throw PickError.duplicateGame }
        throw PickError.nominationLimitReached
    }

    /// Writes every still-free Selection in one pass after a server re-read.
    /// Games another member claimed since browse opened are returned as collisions
    /// instead of failing the whole save.
    func submitNominations(
        groupId: String,
        weekId: String,
        nominations requested: [Nomination],
        rules: GroupRules,
        week: WeekSummary,
        memberIds: [String],
        isCommissioner: Bool = false,
        eligibleGameCount: Int? = nil
    ) async throws -> SelectionBrowseSaveResult {
        switch week.status {
        case .locked, .scored, .picking:
            // After lock-early or the Selection deadline, members cannot remake
            // Selections. Commissioner fill uses `submitCommissionerGame`.
            throw PickError.selectionClosed
        case .selection:
            if !WeekTransition.canRemakeSelections(week) {
                guard isCommissioner else { throw PickError.selectionClosed }
            }
        }
        guard !requested.isEmpty else {
            return SelectionBrowseSaveResult(savedEventIds: [], collidedEventIds: [], collidedLabels: [])
        }
        try rejectKickedOffNominations(requested)

        let weekRef = db.week(groupId: groupId, weekId: weekId)
        // Prefer server week.slateSize so a stale client snapshot cannot falsely zero slots.
        let serverWeekSnap = try await weekRef.getDocument(source: .server)
        let serverSlateSize = (try? serverWeekSnap.data(as: WeekSummary.self))?.slateSize ?? week.slateSize
        let expectedSlate = rules.expectedSlateSize(memberCount: max(memberIds.count, 1))
        let effectiveSlateSize = SelectionSlateReconcile.effectiveSlateSize(
            weekSlateSize: max(week.slateSize, serverSlateSize),
            expected: expectedSlate,
            eligibleGameCount: eligibleGameCount
        )
        // Self-heal a stale week snapshot (e.g. late joiner before reconcile landed).
        if effectiveSlateSize > serverSlateSize {
            try? await weekRef.updateData(["slateSize": effectiveSlateSize])
        }

        let nomsSnap = try await weekRef.nominations.getDocuments(source: .server)
        let serverNoms = nomsSnap.documents.compactMap { try? $0.data(as: Nomination.self) }
        let gamesSnap = try await weekRef.games.getDocuments(source: .server)
        let serverGameEventIds = Set(gamesSnap.documents.compactMap { doc -> String? in
            SlateGame.fromDocument(id: doc.documentID, data: doc.data())?.espnEventId
        })

        let submittedBy = requested[0].submittedBy
        let taken = Set(serverNoms.map(\.espnEventId)).union(serverGameEventIds)
        let perMember = week.selectionsPerMember > 0 ? week.selectionsPerMember : rules.selectionsPerMember
        let uniqueCount = taken.count
        let userCount = serverNoms.filter { $0.submittedBy == submittedBy }.count
        let remainingUser = max(perMember - userCount, 0)
        let remainingSlate = SelectionSlateReconcile.remainingSlateSlots(
            slateSize: effectiveSlateSize,
            takenUniqueGames: uniqueCount
        )

        // Deadline is its own path — never conflate with personal/slate limits.
        if !isCommissioner, ScoringEngine.isPastDeadline(deadline: week.selectionDeadline) {
            throw PickError.selectionClosed
        }
        if !isCommissioner {
            let blocked = SelectionVetoPolicy.blockedEventIds(vetoes: vetoes, userId: submittedBy)
            if let hit = requested.first(where: { blocked.contains($0.espnEventId) }) {
                throw PickError.selectionVetoed(matchupLabel(for: hit))
            }
        }
        if remainingUser <= 0 {
            throw PickError.nominationLimitReached
        }
        if remainingSlate <= 0 {
            throw PickError.slateFull
        }
        let remainingSlots = min(remainingUser, remainingSlate)

        let plan = SelectionBatchPlanner.plan(
            requestedIds: requested.map(\.espnEventId),
            takenIds: taken,
            remainingSlots: remainingSlots
        )
        let byEventId = Dictionary(
            requested.map { ($0.espnEventId, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var saved: [Nomination] = []
        var collidedIds = plan.collidedIds
        var collidedLabels = plan.collidedIds.map { matchupLabel(for: byEventId[$0]) }

        for eventId in plan.acceptedIds {
            guard var nom = byEventId[eventId] else { continue }
            nom.id = eventId
            let ref = weekRef.nominations.document(eventId)
            do {
                try await createNominationIfFree(ref, nomination: nom)
                saved.append(nom)
            } catch PickError.duplicateGame {
                collidedIds.append(eventId)
                collidedLabels.append(matchupLabel(for: nom))
            }
        }

        if !saved.isEmpty {
            let savedIds = Set(saved.map(\.id))
            nominations.removeAll { savedIds.contains($0.id) || savedIds.contains($0.espnEventId) }
            nominations.append(contentsOf: saved)
            let countSnap = try await weekRef.nominations.getDocuments(source: .server)
            try await weekRef.updateData([
                FirestoreField.nominationCount: countSnap.count
            ])
        }

        return SelectionBrowseSaveResult(
            savedEventIds: saved.map(\.espnEventId),
            collidedEventIds: collidedIds,
            collidedLabels: collidedLabels
        )
    }

    private func matchupLabel(for nomination: Nomination?) -> String {
        guard let nomination else { return "That game" }
        let away = nomination.awayTeamAbbreviation ?? nomination.awayTeamName
        let home = nomination.homeTeamAbbreviation ?? nomination.homeTeamName
        return "\(away) @ \(home)"
    }

    /// Nominations only store kickoff, not live status. In-progress games are
    /// rejected in the picker; this stops a past kickoff from being written.
    private func rejectKickedOffNominations(_ nominations: [Nomination]) throws {
        let kickedOff = nominations.filter { SelectionKickoffGate.hasKickedOff(kickoff: $0.kickoff) }
        guard !kickedOff.isEmpty else { return }
        throw PickError.gameKickedOff(
            SelectionKickoffGate.rejectionMessage(matchups: kickedOff.map { matchupLabel(for: $0) })
        )
    }

    /// Creates the replacement Selection and deletes the previous one together.
    /// Another member already holding the new game fails the whole transaction,
    /// so a rules or network failure cannot leave both Selections in place.
    private func swapNomination(
        newRef: DocumentReference,
        oldRef: DocumentReference,
        nomination: Nomination
    ) async throws {
        do {
            _ = try await db.runTransaction { transaction, errorPointer in
                do {
                    let newSnap = try transaction.getDocument(newRef)
                    if newSnap.exists {
                        let owner = newSnap.data()?["submittedBy"] as? String
                        if owner != nomination.submittedBy {
                            let taken = NSError(
                                domain: "Pickems.NominationClaim",
                                code: 409,
                                userInfo: [NSLocalizedDescriptionKey: "taken"]
                            )
                            errorPointer?.pointee = taken
                            return nil
                        }
                    }
                    _ = try transaction.getDocument(oldRef)
                    try transaction.setData(from: nomination, forDocument: newRef)
                    transaction.deleteDocument(oldRef)
                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
        } catch {
            let ns = error as NSError
            if ns.domain == "Pickems.NominationClaim", ns.code == 409 {
                throw PickError.duplicateGame
            }
            throw error
        }
    }

    /// Creates `nominations/{espnEventId}` only if nobody else claimed it.
    /// Same member retry is treated as already saved.
    private func createNominationIfFree(
        _ ref: DocumentReference,
        nomination: Nomination
    ) async throws {
        do {
            _ = try await db.runTransaction { transaction, errorPointer in
                do {
                    let snap = try transaction.getDocument(ref)
                    if snap.exists {
                        let owner = snap.data()?["submittedBy"] as? String
                        if owner == nomination.submittedBy {
                            return nil
                        }
                        let taken = NSError(
                            domain: "Pickems.NominationClaim",
                            code: 409,
                            userInfo: [NSLocalizedDescriptionKey: "taken"]
                        )
                        errorPointer?.pointee = taken
                        return nil
                    }
                    try transaction.setData(from: nomination, forDocument: ref)
                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
        } catch {
            let ns = error as NSError
            if ns.domain == "Pickems.NominationClaim", ns.code == 409 {
                throw PickError.duplicateGame
            }
            throw error
        }
    }

    /// Copies nominations into `games` for any event that is not already on the slate.
    /// Does not overwrite existing game docs (spread edits stay).
    func materializeNominationsIfNeeded(groupId: String, weekId: String) async throws {
        let weekRef = db.collection("groups").document(groupId).collection("weeks").document(weekId)
        let gamesSnap = try await weekRef.collection("games").getDocuments()
        var seenEventIds = Set<String>()
        for doc in gamesSnap.documents {
            seenEventIds.insert(doc.documentID)
            if let game = SlateGame.fromDocument(id: doc.documentID, data: doc.data()) {
                seenEventIds.insert(game.espnEventId)
                seenEventIds.insert(game.id)
            }
        }

        let nomsSnap = try await weekRef.collection("nominations").getDocuments()
        let nominations = nomsSnap.documents.compactMap { try? $0.data(as: Nomination.self) }
        var seenFromNoms = Set<String>()
        for nom in nominations {
            if !seenFromNoms.insert(nom.espnEventId).inserted {
                AppLog.notice(AppLog.picks, "materializeNominations skipped duplicate espnEventId", metadata: [
                    "espnEventId": nom.espnEventId,
                    "groupId": groupId,
                    "weekId": weekId
                ])
                continue
            }
            if seenEventIds.contains(nom.espnEventId) { continue }
            seenEventIds.insert(nom.espnEventId)
            let game = nom.asSlateGame()
            try await weekRef.collection("games").document(game.id).setData(from: game)
            if !slateGames.contains(where: { $0.espnEventId == game.espnEventId || $0.id == game.id }) {
                slateGames.append(game)
            }
        }
    }

    func castSelectionVeto(
        groupId: String,
        weekId: String,
        nomination: Nomination,
        rules: GroupRules,
        week: WeekSummary,
        userId: String
    ) async throws {
        guard rules.vetoEnabled else { throw PickError.selectionVetoClosed }
        guard nomination.submittedBy != userId else { throw PickError.selectionVetoOwn }
        guard WeekTransition.canRemakeSelections(week) else { throw PickError.selectionClosed }
        guard !SelectionKickoffGate.hasKickedOff(kickoff: nomination.kickoff) else {
            throw PickError.gameKickedOff(
                SelectionKickoffGate.rejectionMessage(matchups: [matchupLabel(for: nomination)])
            )
        }
        guard !myVetoNominationIds.contains(nomination.id) else {
            throw PickError.selectionVetoAlreadyVoted
        }

        let ref = db.week(groupId: groupId, weekId: weekId)
            .collection(FirestoreCollection.nominations)
            .document(nomination.id)
            .collection(FirestoreCollection.vetoVotes)
            .document(userId)
        try await ref.setData([
            "userId": userId,
            "createdAt": FieldValue.serverTimestamp(),
        ])
        myVetoNominationIds.insert(nomination.id)
    }

    /// Reads this member's own vote docs so the button can show "Voted" without listing anyone else.
    private func refreshOwnVetoVotes(groupId: String, weekId: String, userId: String) {
        ownVetoRefreshGeneration += 1
        let generation = ownVetoRefreshGeneration
        let targets = nominations.filter { $0.submittedBy != userId }
        Task {
            var voted = Set<String>()
            for nomination in targets {
                let ref = db.week(groupId: groupId, weekId: weekId)
                    .collection(FirestoreCollection.nominations)
                    .document(nomination.id)
                    .collection(FirestoreCollection.vetoVotes)
                    .document(userId)
                if let snap = try? await ref.getDocument(), snap.exists {
                    voted.insert(nomination.id)
                }
            }
            guard generation == ownVetoRefreshGeneration, observedWeekId == weekId else { return }
            myVetoNominationIds = voted
        }
    }

    func removeNomination(
        groupId: String,
        weekId: String,
        nomination: Nomination,
        rules: GroupRules,
        week: WeekSummary,
        isCommissioner: Bool,
        userId: String
    ) async throws {
        if nomination.submittedBy != userId {
            guard isCommissioner else { throw PickError.unauthorized }
            guard WeekTransition.commissionerCanManageSelections(week)
                    || WeekTransition.isSlateEditable(week) else {
                throw PickError.cannotModifyLockedSlate
            }
        } else {
            guard WeekTransition.canRemakeSelections(week)
                    || (isCommissioner && WeekTransition.commissionerCanManageSelections(week)) else {
                throw PickError.selectionClosed
            }
        }

        let weekRef = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)

        try await weekRef.collection("nominations").document(nomination.id).delete()
        nominations.removeAll { $0.id == nomination.id }
        try await weekRef.updateData(["nominationCount": FieldValue.increment(Int64(-1))])

        // Clearing a Selection must drop the slate game too, or remake hits
        // duplicateGame and Pickems keeps showing the cleared game.
        try await deleteSlateGames(matchingEventId: nomination.espnEventId, weekRef: weekRef)
        userPickEpoch += 1

        clearNominationsSubmitted(groupId: groupId, weekId: weekId, userId: nomination.submittedBy)
    }

    /// Swap a Selection for another game, keeping the same member attribution.
    func replaceNomination(
        groupId: String,
        weekId: String,
        nomination: Nomination,
        game: ESPNGame,
        rules: GroupRules,
        week: WeekSummary,
        isCommissioner: Bool,
        userId: String
    ) async throws {
        let managingOther = nomination.submittedBy != userId
        if managingOther {
            guard isCommissioner else { throw PickError.unauthorized }
            guard WeekTransition.commissionerCanManageSelections(week) else {
                throw PickError.cannotModifyLockedSlate
            }
        } else {
            guard WeekTransition.canRemakeSelections(week)
                    || (isCommissioner && WeekTransition.commissionerCanManageSelections(week)) else {
                throw PickError.selectionClosed
            }
        }

        if let message = ScheduledGameEligibility.selectionRejectionMessage(for: [game]) {
            throw PickError.gameDisrupted(message)
        }
        if SelectionKickoffGate.hasKickedOff(game) {
            throw PickError.gameKickedOff(
                SelectionKickoffGate.rejectionMessage(matchups: [SelectionKickoffGate.matchupLabel(game)])
            )
        }

        let newEventId = game.espnEventId
        if !isCommissioner,
           SelectionVetoPolicy.blockedEventIds(vetoes: vetoes, userId: nomination.submittedBy)
            .contains(newEventId) {
            throw PickError.selectionVetoed(SelectionKickoffGate.matchupLabel(game))
        }
        let weekRef = db.week(groupId: groupId, weekId: weekId)
        let nomsSnap = try await weekRef.nominations.getDocuments(source: .server)
        let takenByOtherNom = nomsSnap.documents.contains { doc in
            doc.documentID != nomination.id
                && SlateGameDecoding.stringValue(doc.data()["espnEventId"]) == newEventId
        }
        let gamesSnap = try await weekRef.games.getDocuments(source: .server)
        let takenBySlate = gamesSnap.documents.contains { doc in
            let eventId = SlateGame.fromDocument(id: doc.documentID, data: doc.data())?.espnEventId
            return eventId == newEventId && eventId != nomination.espnEventId
        }
        guard !takenByOtherNom, !takenBySlate else {
            throw PickError.duplicateGame
        }
        var updated = Nomination.fromESPNGame(
            game,
            id: nomination.id,
            submittedBy: nomination.submittedBy,
            submitterName: nomination.submitterName,
            createdAt: nomination.createdAt
        )
        updated.id = nomination.id
        // Members cannot rewrite kickoff on an existing Selection. A different
        // game is a new Selection so the create rules check its own kickoff.
        if !isCommissioner, newEventId != nomination.espnEventId {
            updated.id = newEventId
            let newRef = weekRef.nominations.document(newEventId)
            if nomination.id != newEventId {
                let oldRef = weekRef.nominations.document(nomination.id)
                try await swapNomination(newRef: newRef, oldRef: oldRef, nomination: updated)
            } else {
                try await createNominationIfFree(newRef, nomination: updated)
            }
            try await deleteSlateGames(matchingEventId: nomination.espnEventId, weekRef: weekRef)
            nominations.removeAll { $0.id == nomination.id || $0.espnEventId == nomination.espnEventId }
            nominations.append(updated)
            let countSnap = try await weekRef.nominations.getDocuments(source: .server)
            try await weekRef.updateData([
                FirestoreField.nominationCount: countSnap.count
            ])
            userPickEpoch += 1
            return
        }
        if !isCommissioner {
            updated.kickoff = nomination.kickoff
        }
        try await weekRef.collection("nominations").document(nomination.id).setData(from: updated)

        if nomination.espnEventId != newEventId {
            try await deleteSlateGames(matchingEventId: nomination.espnEventId, weekRef: weekRef)
        }
        if let idx = nominations.firstIndex(where: { $0.id == nomination.id }) {
            nominations[idx] = updated
        }
        userPickEpoch += 1
    }

    private func deleteSlateGames(
        matchingEventId eventId: String,
        weekRef: DocumentReference
    ) async throws {
        var gameIds = Set(
            slateGames
                .filter { $0.espnEventId == eventId || $0.id == eventId }
                .map(\.id)
        )
        gameIds.insert(eventId)
        if let extra = try? await weekRef.collection("games")
            .whereField("espnEventId", isEqualTo: eventId)
            .getDocuments() {
            for doc in extra.documents { gameIds.insert(doc.documentID) }
        }
        for gameId in gameIds {
            try? await weekRef.collection("games").document(gameId).delete()
        }
        slateGames.removeAll { $0.espnEventId == eventId || $0.id == eventId || gameIds.contains($0.id) }
    }

    func submitCommissionerGame(
        groupId: String,
        weekId: String,
        game: SlateGame,
        rules: GroupRules,
        week: WeekSummary
    ) async throws {
        let result = try await submitCommissionerGames(
            groupId: groupId,
            weekId: weekId,
            games: [game],
            rules: rules,
            week: week
        )
        if result.savedCount > 0 { return }
        if !result.collidedEventIds.isEmpty { throw PickError.duplicateGame }
        throw PickError.slateFull
    }

    func submitCommissionerGames(
        groupId: String,
        weekId: String,
        games requested: [SlateGame],
        rules: GroupRules,
        week: WeekSummary
    ) async throws -> SelectionBrowseSaveResult {
        switch week.status {
        case .locked, .scored:
            throw PickError.cannotModifyLockedSlate
        case .picking:
            if ScoringEngine.isPastDeadline(deadline: week.pickDeadline) {
                throw PickError.cannotModifyLockedSlate
            }
        case .selection:
            break
        }
        guard !requested.isEmpty else {
            return SelectionBrowseSaveResult(savedEventIds: [], collidedEventIds: [], collidedLabels: [])
        }
        let kickedOff = requested.filter { SelectionKickoffGate.hasKickedOff($0) }
        if !kickedOff.isEmpty {
            throw PickError.gameKickedOff(
                SelectionKickoffGate.rejectionMessage(matchups: kickedOff.map { SelectionKickoffGate.matchupLabel($0) })
            )
        }

        // Ensure member nominations are on the slate before commissioner fill.
        if week.selectionMode == .member, week.status == .selection {
            try await materializeNominationsIfNeeded(groupId: groupId, weekId: weekId)
        }

        let weekRef = db.week(groupId: groupId, weekId: weekId)
        let gamesSnap = try await weekRef.games.getDocuments(source: .server)
        let serverGames = gamesSnap.documents.compactMap { doc in
            SlateGame.fromDocument(id: doc.documentID, data: doc.data())
        }
        var occupiedEvents = Set(serverGames.map(\.espnEventId))
        if week.status != .picking {
            let nomsSnap = try await weekRef.nominations.getDocuments(source: .server)
            occupiedEvents.formUnion(nomsSnap.documents.compactMap { doc -> String? in
                SlateGameDecoding.stringValue(doc.data()["espnEventId"])
            })
        }
        var taken = occupiedEvents
        taken.formUnion(gamesSnap.documents.map(\.documentID))

        let slateSize = week.slateSize > 0 ? week.slateSize : rules.slateSize
        let currentCount = week.status == .picking ? serverGames.count : occupiedEvents.count
        let remainingSlots = max(slateSize - currentCount, 0)
        if remainingSlots <= 0 {
            throw PickError.slateFull
        }

        let plan = SelectionBatchPlanner.plan(
            requestedIds: requested.map(\.espnEventId),
            takenIds: taken,
            remainingSlots: remainingSlots
        )
        let byEventId = Dictionary(
            requested.map { ($0.espnEventId, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var saved: [SlateGame] = []
        var collidedIds = plan.collidedIds
        var collidedLabels = plan.collidedIds.map { matchupLabel(for: byEventId[$0]) }

        for eventId in plan.acceptedIds {
            guard let game = byEventId[eventId] else { continue }
            let ref = weekRef.games.document(game.id)
            do {
                try await createSlateGameIfFree(ref, game: game)
                saved.append(game)
            } catch PickError.duplicateGame {
                collidedIds.append(eventId)
                collidedLabels.append(matchupLabel(for: game))
            }
        }

        if !saved.isEmpty {
            let savedIds = Set(saved.map(\.espnEventId) + saved.map(\.id))
            slateGames.removeAll { savedIds.contains($0.espnEventId) || savedIds.contains($0.id) }
            slateGames.append(contentsOf: saved)
            if week.status == .selection {
                try await weekRef.updateData([
                    FirestoreField.nominationCount: week.selectionMode == .member
                        ? nominations.count
                        : slateGames.count
                ])
            }
        }

        return SelectionBrowseSaveResult(
            savedEventIds: saved.map(\.espnEventId),
            collidedEventIds: collidedIds,
            collidedLabels: collidedLabels
        )
    }

    private func matchupLabel(for game: SlateGame?) -> String {
        guard let game else { return "That game" }
        return "\(game.awayTeamAbbreviation) \(game.matchupSeparator) \(game.homeTeamAbbreviation)"
    }

    private func createSlateGameIfFree(
        _ ref: DocumentReference,
        game: SlateGame
    ) async throws {
        do {
            _ = try await db.runTransaction { transaction, errorPointer in
                do {
                    let snap = try transaction.getDocument(ref)
                    if snap.exists {
                        let taken = NSError(
                            domain: "Pickems.NominationClaim",
                            code: 409,
                            userInfo: [NSLocalizedDescriptionKey: "taken"]
                        )
                        errorPointer?.pointee = taken
                        return nil
                    }
                    try transaction.setData(from: game, forDocument: ref)
                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
        } catch {
            let ns = error as NSError
            if ns.domain == "Pickems.NominationClaim", ns.code == 409 {
                throw PickError.duplicateGame
            }
            throw error
        }
    }

    #if DEBUG
    /// Unit tests only. When set, replaces the Firestore slate-clear write.
    var unitTestClearSlateGamesForSelectionReopen: (
        (String, String, String, String) async throws -> Void
    )?
    #endif

    /// Drops materialized slate games after Reopen Selections so remake cannot
    /// hit `duplicateGame` on leftover games. Nominations stay and rematerialize
    /// the next time the commissioner opens the week.
    ///
    /// Commissioner-mode slates often have games and no nominations. Those games
    /// are copied to nominations first, then **kept** so Settings / Selections
    /// do not go empty. Member-mode (nominations already exist) still deletes games.
    func clearSlateGamesForSelectionReopen(
        groupId: String,
        weekId: String,
        commissionerUserId: String,
        commissionerName: String
    ) async throws {
        #if DEBUG
        if let unitTestClearSlateGamesForSelectionReopen {
            try await unitTestClearSlateGamesForSelectionReopen(
                groupId,
                weekId,
                commissionerUserId,
                commissionerName
            )
            return
        }
        #endif
        let weekRef = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
        let gamesSnap = try await weekRef.collection("games").getDocuments()
        let nomsSnap = try await weekRef.collection("nominations").getDocuments()
        let existingNomEventIds = Set(nomsSnap.documents.compactMap { doc -> String? in
            SlateGameDecoding.stringValue(doc.data()["espnEventId"])
        })

        var copied = 0
        for doc in gamesSnap.documents {
            guard let game = SlateGame.fromDocument(id: doc.documentID, data: doc.data()) else { continue }
            let eventId = game.espnEventId
            guard !eventId.isEmpty, !existingNomEventIds.contains(eventId) else { continue }
            let ref = weekRef.collection("nominations").document()
            var nom = Nomination(
                id: ref.documentID,
                submittedBy: commissionerUserId,
                submitterName: commissionerName,
                espnEventId: eventId,
                spread: game.spread,
                spreadTeamId: game.spreadTeamId,
                homeTeamId: game.homeTeamId,
                homeTeamName: game.homeTeamName,
                homeTeamAbbreviation: game.homeTeamAbbreviation,
                homeTeamLogoURL: game.homeTeamLogoURL,
                awayTeamId: game.awayTeamId,
                awayTeamName: game.awayTeamName,
                awayTeamAbbreviation: game.awayTeamAbbreviation,
                awayTeamLogoURL: game.awayTeamLogoURL,
                kickoff: game.kickoff,
                createdAt: Date()
            )
            nom.id = ref.documentID
            do {
                try await ref.setData(from: nom)
                if !nominations.contains(where: { $0.espnEventId == eventId }) {
                    nominations.append(nom)
                }
                copied += 1
            } catch {
                AppLog.notice(AppLog.picks, "reopen copied nomination failed", metadata: [
                    "espnEventId": eventId,
                    "error": error.localizedDescription
                ])
            }
        }
        if copied > 0 {
            try? await weekRef.updateData([
                "nominationCount": FieldValue.increment(Int64(copied))
            ])
        }

        // Member remake needs leftover games gone. Commissioner-mode (no noms
        // before this pass) keeps the game docs so the slate stays visible.
        let hadNominationsBeforeCopy = !existingNomEventIds.isEmpty
        guard hadNominationsBeforeCopy, !gamesSnap.documents.isEmpty else { return }

        let batch = db.batch()
        for doc in gamesSnap.documents {
            batch.deleteDocument(doc.reference)
        }
        try await batch.commit()
        slateGames = []
        userPickEpoch += 1
    }

    /// Wipes Selections and Pickems after an ATS commissioner changes this week's scoring.
    /// Fixed-slate weeks (Week 0) keep games and only clear Pickems.
    func resetWeekWorkForPickModeChange(
        groupId: String,
        weekId: String,
        keepFixedSlate: Bool
    ) async throws {
        let weekRef = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)

        try await deleteAllDocuments(in: weekRef.collection("picks"))
        try await deleteAllDocuments(in: weekRef.collection("submissions"))

        if !keepFixedSlate {
            try await deleteAllDocuments(in: weekRef.collection("games"))
            try await deleteAllDocuments(in: weekRef.collection("nominations"))
            try await weekRef.updateData([
                FirestoreField.nominationCount: 0,
            ])
            nominations = []
            slateGames = []
        }

        userPick = nil
        allPicks = []
        submissions = []
        revealedPicksByGameId = [:]
        userPickWriteGeneration += 1
        userPickEpoch += 1
        didSubmitNominations = false
    }

    private func deleteAllDocuments(in collection: CollectionReference) async throws {
        let snap = try await collection.getDocuments()
        guard !snap.documents.isEmpty else { return }
        let batch = db.batch()
        for doc in snap.documents {
            batch.deleteDocument(doc.reference)
        }
        try await batch.commit()
    }

    /// Nomination count and lock fallback for `openWeekWithCurrentSlate`, read
    /// before any await. A nil count and empty fallback mean the listeners are
    /// not on this league, so a mid-call switch cannot stamp the other slate.
    nonisolated static func openWeekSnapshot(
        observingGroupId: String?,
        groupId: String,
        nominations: [Nomination],
        slate: [SlateGame]
    ) -> (count: Int?, fallback: [(id: String, kickoff: Date)]) {
        guard observingGroupId == groupId else {
            let empty: [(id: String, kickoff: Date)] = []
            return (nil, empty)
        }
        let fallback: [(id: String, kickoff: Date)] =
            nominations.map { (id: $0.espnEventId, kickoff: $0.kickoff) }
            + slate.map { (id: $0.id, kickoff: $0.kickoff) }
        return (nominations.count, fallback)
    }

    /// Nomination count and lock fallback for `openPickemsIfReady`, captured
    /// before any await. Nil count and an empty fallback mean the listeners
    /// are on another league, so that slate cannot open or stamp this week.
    /// The count is the larger of the pinned nominations and the week doc.
    nonisolated static func openPickemsLockInputs(
        observingGroupId: String?,
        groupId: String,
        nominations: [Nomination],
        slate: [SlateGame],
        weekNominationCount: Int
    ) -> (count: Int?, fallback: [(id: String, kickoff: Date)]) {
        let snapshot = openWeekSnapshot(
            observingGroupId: observingGroupId,
            groupId: groupId,
            nominations: nominations,
            slate: slate
        )
        guard let count = snapshot.count else {
            return (nil, [])
        }
        return (max(count, weekNominationCount), snapshot.fallback)
    }

    /// Commissioner path: materialize every eligible ESPN game and open Pickems (special weeks).
    func skipSelectionsPickAllEligible(
        groupId: String,
        weekId: String,
        week: WeekSummary
    ) async throws {
        guard CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week) else {
            throw PickError.unauthorized
        }
        guard week.status == .selection else { throw PickError.selectionClosed }
        do {
            _ = try await CloudFunctionsClient.call(
                "skipSelectionsPickAllEligible",
                data: [
                    "groupId": groupId,
                    "weekId": weekId,
                ]
            )
        } catch let error as CloudFunctionsClient.CallableError {
            switch error.status {
            case "PERMISSION_DENIED", "UNAUTHENTICATED":
                throw PickError.unauthorized
            case "FAILED_PRECONDITION":
                throw PickError.slateFull
            default:
                throw error
            }
        }
    }

    /// Opens picking with whatever unique games/nominations exist (may be under slateSize).
    func openWeekWithCurrentSlate(
        groupId: String,
        weekId: String,
        rules: GroupRules
    ) async throws {
        let snapshot = Self.openWeekSnapshot(
            observingGroupId: observingGroupId,
            groupId: groupId,
            nominations: nominations,
            slate: slateGames
        )
        try await materializeNominationsIfNeeded(groupId: groupId, weekId: weekId)
        let games = await slateLockGames(
            groupId: groupId,
            weekId: weekId,
            fallback: snapshot.fallback
        )
        guard !games.isEmpty else {
            throw PickError.slateFull
        }
        try await transitionToPicking(
            groupId: groupId,
            weekId: weekId,
            rules: rules,
            games: games,
            nominationCount: snapshot.count,
            lockSlate: true
        )
    }

    /// Opens Pickems when every Selection is in or the Selection deadline has passed.
    /// The lock snapshot is first kickoff, or per-game kickoff on rolling lock.
    /// Does not stamp `lockedAt` — that early lock is commissioner-only.
    ///
    /// The listener snapshot is taken before the first await. A call that starts
    /// while the listener is on another league returns without writing.
    func openPickemsIfReady(
        groupId: String,
        week: WeekSummary,
        rules: GroupRules,
        memberIds: [String],
        eligibleGameCount: Int? = nil,
        now: Date = Date()
    ) async {
        let pinnedNominations = nominations
        let pinnedSlate = slateGames
        let lock = Self.openPickemsLockInputs(
            observingGroupId: observingGroupId,
            groupId: groupId,
            nominations: pinnedNominations,
            slate: pinnedSlate,
            weekNominationCount: week.nominationCount
        )
        guard lock.count != nil else { return }

        let uniqueCount = Set(
            pinnedNominations.map(\.espnEventId) + pinnedSlate.map(\.espnEventId)
        ).count
        var byUser: [String: Int] = [:]
        for nomination in pinnedNominations {
            byUser[nomination.submittedBy, default: 0] += 1
        }
        let expectedSlate = rules.expectedSlateSize(memberCount: max(memberIds.count, 1))
        let configuredSlate = max(week.slateSize, expectedSlate)
        let cappedSlate = SelectionSlateReconcile.effectiveSlateSize(
            weekSlateSize: week.slateSize,
            expected: expectedSlate,
            eligibleGameCount: eligibleGameCount
        )
        let slateIsComplete = ScoringEngine.isMemberNominationRoundComplete(
            nominationsByUser: byUser,
            memberIds: memberIds,
            selectionsPerMember: max(week.selectionsPerMember, rules.selectionsPerMember),
            uniqueNominationCount: max(uniqueCount, pinnedSlate.count),
            slateSize: configuredSlate,
            eligibleGameCount: eligibleGameCount,
            shortSlateCapEnabled: CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week)
        )
        let shortCap = CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week)
            && ShortSlateCap.isShortSlateCapActive(
                configured: configuredSlate,
                eligibleGameCount: eligibleGameCount
            )
        let commissionerTarget = shortCap ? cappedSlate : configuredSlate
        let commissionerFull = week.selectionMode == .commissioner
            && max(uniqueCount, pinnedSlate.count) >= commissionerTarget
        guard WeekTransition.shouldOpenPickems(
            week,
            slateIsComplete: week.selectionMode == .commissioner ? commissionerFull : slateIsComplete,
            now: now
        ) else { return }
        // Never open a slate that has already kicked off. Check before
        // materializing so a stale week gets no writes.
        let localKickoffs = pinnedSlate.isEmpty
            ? pinnedNominations.map(\.kickoff)
            : pinnedSlate.map(\.kickoff)
        let localGameCount = localKickoffs.count
        let specialWeek = CFBRegularSeasonSpecialWeek.offersPickAllEligibleSlate(week)
        let pickAllPath =
            week.pickAllEligibleSlate == true
            || CFBRegularSeasonSpecialWeek.shouldAutoPickAllEligibleSlate(week)
        let allowKickoffPassedOpen = specialWeek && pickAllPath && week.pickAllEligibleSlate != false
        if let reason = WeekTransition.pickemsOpenSkipReason(kickoffs: localKickoffs, now: now) {
            switch reason {
            case .noKickoffs:
                logPickemsOpenSkip(groupId: groupId, weekId: week.id, reason: reason)
                return
            case .firstKickoffPassed:
                if !allowKickoffPassedOpen || localGameCount <= 0 {
                    logPickemsOpenSkip(groupId: groupId, weekId: week.id, reason: reason)
                    return
                }
            }
        }
        guard openingPickemsWeekId != week.id else { return }
        openingPickemsWeekId = week.id
        defer { openingPickemsWeekId = nil }

        do {
            try await materializeNominationsIfNeeded(groupId: groupId, weekId: week.id)
            let games = await slateLockGames(
                groupId: groupId,
                weekId: week.id,
                fallback: lock.fallback
            )
            let futureGames = games.filter { $0.kickoff > now }
            let gameKickoffs: [Date] = (allowKickoffPassedOpen ? futureGames : games).map(\.kickoff)
            if let reason = WeekTransition.pickemsOpenSkipReason(kickoffs: gameKickoffs, now: now) {
                switch reason {
                case .noKickoffs:
                    logPickemsOpenSkip(groupId: groupId, weekId: week.id, reason: reason)
                    return
                case .firstKickoffPassed:
                    if !allowKickoffPassedOpen || futureGames.isEmpty {
                        logPickemsOpenSkip(groupId: groupId, weekId: week.id, reason: reason)
                        return
                    }
                }
            }

            let snapshot = try await db.week(groupId: groupId, weekId: week.id).getDocument()
            let status = snapshot.data()?["status"] as? String
            guard status == WeekStatus.selection.rawValue else { return }

            let pickingGames = (allowKickoffPassedOpen ? futureGames : games).map {
                (id: $0.id, kickoff: $0.kickoff)
            }
            try await transitionToPicking(
                groupId: groupId,
                weekId: week.id,
                rules: rules,
                games: pickingGames,
                nominationCount: lock.count,
                lockSlate: false
            )
        } catch {
            AppLog.notice(AppLog.picks, "openPickemsIfReady failed", metadata: [
                "groupId": groupId,
                "weekId": week.id,
                "error": error.localizedDescription
            ])
        }
    }

    private func logPickemsOpenSkip(
        groupId: String,
        weekId: String,
        reason: WeekTransition.PickemsOpenSkipReason
    ) {
        AppLog.info(AppLog.picks, "openPickemsIfReady skipped", metadata: [
            "groupId": groupId,
            "weekId": weekId,
            "reason": reason.rawValue
        ])
    }

    private func slateLockGames(
        groupId: String,
        weekId: String,
        fallback: [(id: String, kickoff: Date)]
    ) async -> [(id: String, kickoff: Date)] {
        let gamesSnap = try? await db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
            .collection("games")
            .getDocuments()
        let fromGames = gamesSnap?.documents.compactMap { doc -> (id: String, kickoff: Date)? in
            guard let game = SlateGame.fromDocument(id: doc.documentID, data: doc.data()) else { return nil }
            return (game.id, game.kickoff)
        } ?? []
        return fromGames.isEmpty ? fallback : fromGames
    }

    private func transitionToPicking(
        groupId: String,
        weekId: String,
        rules: GroupRules,
        games: [(id: String, kickoff: Date)],
        nominationCount: Int?,
        lockSlate: Bool = false
    ) async throws {
        let updates = WeekTransition.toPickingUpdates(
            rules: rules,
            games: games,
            nominationCount: nominationCount,
            setDeadline: true,
            lockSlate: lockSlate
        )
        try await db.week(groupId: groupId, weekId: weekId).updateData(updates)
    }

    /// Returns game ids dropped because they already started (first save only).
    @discardableResult
    func savePickDraft(
        groupId: String,
        weekId: String,
        userId: String,
        displayName: String,
        picks: [String: String],
        confidenceGameId: String? = nil,
        week: WeekSummary? = nil,
        allowLatePicks: Bool = false
    ) async throws -> Set<String> {
        if let week {
            switch week.status {
            case .locked, .scored:
                throw PickError.deadlinePassed
            case .selection:
                throw PickError.pickemsNotOpen
            case .picking:
                if WeekTransition.arePicksFullyLocked(week) {
                    if week.isRollingLock || !allowLatePicks {
                        throw PickError.deadlinePassed
                    }
                }
            }
        }

        let cleaned = Self.sanitizedPicks(picks)
        let validGameIds = Set(slateGames.map(\.id))
        var skipped: Set<String> = []
        var trimmed = validGameIds.isEmpty
            ? cleaned
            : cleaned.filter { validGameIds.contains($0.key) }
        if let week {
            if let existing = userPick?.picks {
                trimmed = Self.preservingLockedPicks(
                    incoming: trimmed,
                    existing: existing,
                    games: slateGames,
                    week: week
                )
            } else {
                let kept = Self.droppingStartedGames(trimmed, games: slateGames, week: week)
                skipped = Set(trimmed.keys).subtracting(kept.keys)
                trimmed = kept
            }
        }
        let trimmedConfidence: String? = {
            if let week,
               let existingConfidence = userPick?.confidenceGameId,
               let game = slateGames.first(where: { $0.id == existingConfidence }),
               WeekTransition.isGameLocked(game, week: week) {
                return existingConfidence
            }
            guard let confidenceGameId, trimmed.keys.contains(confidenceGameId) else { return nil }
            if let week,
               let game = slateGames.first(where: { $0.id == confidenceGameId }),
               WeekTransition.isGameLocked(game, week: week) {
                return userPick?.confidenceGameId
            }
            return confidenceGameId
        }()

        let generation = userPickWriteGeneration
        if let week, CFBBowlSeason.isBowlFullSlateWeek(week) {
            let preservesLocked = userPick?.isLocked ?? false
            let preservedSubmittedAt = preservesLocked ? userPick?.submittedAt : nil
            var payload: [String: Any] = [
                "groupId": groupId,
                "weekId": weekId,
                "picks": trimmed,
                "isLocked": preservesLocked,
            ]
            if let trimmedConfidence {
                payload["confidenceGameId"] = trimmedConfidence
            }
            _ = try await CloudFunctionsClient.call("writeMemberBowlPick", data: payload)
            let pick = UserPick(
                id: userId,
                userId: userId,
                displayName: displayName,
                picks: trimmed,
                submittedAt: preservedSubmittedAt,
                isLocked: preservesLocked,
                confidenceGameId: trimmedConfidence
            )
            guard generation == userPickWriteGeneration else { return skipped }
            userPick = pick
            mergeOwnPickIntoAllPicks(pick)
            try await syncSubmission(
                groupId: groupId,
                weekId: weekId,
                userId: userId,
                displayName: displayName,
                isLocked: preservesLocked,
                submittedAt: preservedSubmittedAt,
                pickCount: trimmed.count
            )
            return skipped
        }

        let ref = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
            .collection("picks").document(userId)

        // Clearing or editing Pickems never touches nominations or slate games.
        let pick = UserPick(
            id: userId,
            userId: userId,
            displayName: displayName,
            picks: trimmed,
            submittedAt: nil,
            isLocked: false,
            confidenceGameId: trimmedConfidence
        )
        try await ref.setData(from: pick)
        guard generation == userPickWriteGeneration else { return skipped }
        userPick = pick
        mergeOwnPickIntoAllPicks(pick)
        try await syncSubmission(
            groupId: groupId,
            weekId: weekId,
            userId: userId,
            displayName: displayName,
            isLocked: false,
            submittedAt: nil,
            pickCount: trimmed.count
        )
        return skipped
    }

    /// Returns game ids dropped because they already started (first rolling submit only).
    @discardableResult
    func submitPicks(
        groupId: String,
        weekId: String,
        userId: String,
        displayName: String,
        picks: [String: String],
        deadline: Date?,
        confidenceGameId: String? = nil,
        allowLatePicks: Bool = false,
        week: WeekSummary? = nil,
        ineligibleGameIds: Set<String> = []
    ) async throws -> Set<String> {
        let rolling = week?.isRollingLock == true
        if rolling {
            if let week, WeekTransition.arePicksFullyLocked(week) {
                throw PickError.deadlinePassed
            }
        } else if ScoringEngine.isPastDeadline(deadline: deadline), !allowLatePicks {
            throw PickError.deadlinePassed
        }
        let slateIds = Set(slateGames.map(\.id))
        let requiredGameIds = ScheduledGameEligibility.requiredPickIds(
            slateGameIds: slateIds,
            ineligibleGameIds: ineligibleGameIds
        )
        var skipped: Set<String> = []
        var cleaned = Self.sanitizedPicks(picks).filter { slateIds.contains($0.key) }
        if let week, rolling {
            if let existing = userPick?.picks {
                cleaned = Self.preservingLockedPicks(
                    incoming: cleaned,
                    existing: existing,
                    games: slateGames,
                    week: week
                )
            } else {
                let kept = Self.droppingStartedGames(cleaned, games: slateGames, week: week)
                skipped = Set(cleaned.keys).subtracting(kept.keys)
                cleaned = kept
            }
        }
        if rolling, let week {
            let openIds = ScheduledGameEligibility.requiredPickIds(
                slateGameIds: slateGames
                    .filter { !WeekTransition.isGameLocked($0, week: week) }
                    .map(\.id),
                ineligibleGameIds: ineligibleGameIds
            )
            guard ScheduledGameEligibility.picksCover(
                requiredGameIds: openIds,
                pickedGameIds: Set(cleaned.keys)
            ) else {
                throw PickError.incompletePicks
            }
        } else {
            guard ScheduledGameEligibility.picksCover(
                requiredGameIds: requiredGameIds,
                pickedGameIds: Set(cleaned.keys)
            ) else {
                throw PickError.incompletePicks
            }
        }

        let resolvedConfidence: String? = {
            if rolling, let week,
               let existingConfidence = userPick?.confidenceGameId,
               let game = slateGames.first(where: { $0.id == existingConfidence }),
               WeekTransition.isGameLocked(game, week: week) {
                return existingConfidence
            }
            return confidenceGameId.flatMap { cleaned.keys.contains($0) ? $0 : nil }
        }()

        let pick = UserPick(
            id: userId,
            userId: userId,
            displayName: displayName,
            picks: cleaned,
            submittedAt: Date(),
            isLocked: true,
            confidenceGameId: resolvedConfidence
        )
        let generation = userPickWriteGeneration
        if let week, CFBBowlSeason.isBowlFullSlateWeek(week) {
            var payload: [String: Any] = [
                "groupId": groupId,
                "weekId": weekId,
                "picks": cleaned,
                "isLocked": true,
            ]
            if let resolvedConfidence {
                payload["confidenceGameId"] = resolvedConfidence
            }
            _ = try await CloudFunctionsClient.call("writeMemberBowlPick", data: payload)
            guard generation == userPickWriteGeneration else { return skipped }
            userPick = pick
            mergeOwnPickIntoAllPicks(pick)
            try await syncSubmission(
                groupId: groupId,
                weekId: weekId,
                userId: userId,
                displayName: displayName,
                isLocked: true,
                submittedAt: pick.submittedAt,
                pickCount: cleaned.count
            )
            return skipped
        }

        let ref = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
            .collection("picks").document(userId)

        try await ref.setData(from: pick)
        guard generation == userPickWriteGeneration else { return skipped }
        userPick = pick
        mergeOwnPickIntoAllPicks(pick)
        try await syncSubmission(
            groupId: groupId,
            weekId: weekId,
            userId: userId,
            displayName: displayName,
            isLocked: true,
            submittedAt: pick.submittedAt,
            pickCount: cleaned.count
        )
        return skipped
    }

    private func syncSubmission(
        groupId: String,
        weekId: String,
        userId: String,
        displayName: String,
        isLocked: Bool,
        submittedAt: Date?,
        pickCount: Int
    ) async throws {
        let submission = PickSubmission(
            id: userId,
            userId: userId,
            displayName: displayName,
            isLocked: isLocked,
            submittedAt: submittedAt,
            pickCount: pickCount
        )
        try await db.week(groupId: groupId, weekId: weekId)
            .collection(FirestoreCollection.submissions)
            .document(userId)
            .setData(from: submission)
        // Keep local mirror in sync so Group Picks updates immediately.
        if let idx = submissions.firstIndex(where: { $0.userId == userId }) {
            submissions[idx] = submission
        } else {
            submissions.append(submission)
        }
    }

    func removeCommissionerGame(
        groupId: String,
        weekId: String,
        gameId: String,
        week: WeekSummary
    ) async throws {
        switch week.status {
        case .locked, .scored:
            throw PickError.cannotModifyLockedSlate
        case .picking:
            if ScoringEngine.isPastDeadline(deadline: week.pickDeadline)
                || !WeekTransition.isSlateEditable(week) {
                throw PickError.cannotModifyLockedSlate
            }
        case .selection:
            break
        }
        if let game = slateGames.first(where: { $0.id == gameId }),
           SelectionKickoffGate.hasKickedOff(game) {
            throw PickError.cannotModifyLockedSlate
        }
        let weekRef = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
        try await weekRef.collection("games").document(gameId).delete()

        let removed = slateGames.first { $0.id == gameId }
        slateGames.removeAll { $0.id == gameId }

        // Drop the matching Selection nomination so a replacement can be added.
        // Never called from Pickem clears — those only write the picks document.
        let eventId = removed?.espnEventId ?? gameId
        let matchingNoms = nominations.filter { $0.espnEventId == eventId }
        for nom in matchingNoms {
            try await weekRef.collection("nominations").document(nom.id).delete()
        }
        if !matchingNoms.isEmpty {
            nominations.removeAll { $0.espnEventId == eventId }
            try await weekRef.updateData([
                "nominationCount": FieldValue.increment(Int64(-matchingNoms.count))
            ])
        }
    }

    /// Commissioner wipe or force-write of another member's picks for the week.
    func commissionerSetPicks(
        groupId: String,
        weekId: String,
        userId: String,
        displayName: String,
        picks: [String: String],
        isLocked: Bool
    ) async throws {
        let cleaned = Self.sanitizedPicks(picks)
        let pick = UserPick(
            id: userId,
            userId: userId,
            displayName: displayName,
            picks: cleaned,
            submittedAt: isLocked ? Date() : nil,
            isLocked: isLocked,
            confidenceGameId: nil
        )
        if userId == observedUserId {
            userPickWriteGeneration += 1
        }
        let pickRef = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
            .collection("picks").document(userId)
        // Full replace so wiped keys actually disappear (merge cannot clear map entries).
        try await pickRef.setData(from: pick)
        try await syncSubmission(
            groupId: groupId,
            weekId: weekId,
            userId: userId,
            displayName: displayName,
            isLocked: isLocked,
            submittedAt: pick.submittedAt,
            pickCount: cleaned.count
        )
        if cleaned.isEmpty && !isLocked {
            allPicks.removeAll { $0.userId == userId }
        } else if allPicks.contains(where: { $0.userId == userId }) {
            allPicks = allPicks.map { $0.userId == userId ? pick : $0 }
        } else {
            allPicks.append(pick)
        }
        if userId == observedUserId {
            userPick = cleaned.isEmpty && !isLocked ? nil : pick
            userPickEpoch += 1
        }
    }

    func commissionerClearPicks(
        groupId: String,
        weekId: String,
        userId: String,
        displayName: String
    ) async throws {
        try await commissionerSetPicks(
            groupId: groupId,
            weekId: weekId,
            userId: userId,
            displayName: displayName,
            picks: [:],
            isLocked: false
        )
    }

    /// Unlocks every member's submitted picks so they can edit again after a deadline extension.
    func commissionerUnlockAllPicks(groupId: String, weekId: String) async throws {
        let picksSnap = try await db.week(groupId: groupId, weekId: weekId)
            .collection(FirestoreCollection.picks)
            .getDocuments()
        guard !picksSnap.documents.isEmpty else { return }

        let batch = db.batch()
        for doc in picksSnap.documents {
            batch.updateData(
                [
                    "isLocked": false,
                    "submittedAt": FieldValue.delete(),
                ],
                forDocument: doc.reference
            )
            let submissionRef = db.week(groupId: groupId, weekId: weekId)
                .collection(FirestoreCollection.submissions)
                .document(doc.documentID)
            batch.setData(
                [
                    "id": doc.documentID,
                    "userId": doc.documentID,
                    "isLocked": false,
                    "submittedAt": FieldValue.delete(),
                ],
                forDocument: submissionRef,
                merge: true
            )
        }
        try await batch.commit()

        allPicks = allPicks.map { pick in
            var unlocked = pick
            unlocked.isLocked = false
            unlocked.submittedAt = nil
            return unlocked
        }
        if var own = userPick {
            own.isLocked = false
            own.submittedAt = nil
            userPick = own
        }
        submissions = submissions.map { sub in
            var unlocked = sub
            unlocked.isLocked = false
            unlocked.submittedAt = nil
            return unlocked
        }
    }

    func updateGameSpread(
        groupId: String,
        weekId: String,
        game: SlateGame,
        spread: Double,
        spreadTeamId: String,
        week: WeekSummary? = nil
    ) async throws {
        if let week, WeekTransition.isSpreadLocked(game, week: week) {
            throw PickError.spreadLocked
        }
        let weekRef = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
        let gamesRef = weekRef.collection("games")
        let patch: [String: Any] = [
            "spread": spread,
            "spreadTeamId": spreadTeamId,
            "lockedSpread": FieldValue.delete(),
            "lockedSpreadTeamId": FieldValue.delete(),
        ]

        var wroteGame = false
        if let gameRef = try await existingGameDocument(in: gamesRef, game: game) {
            try await gameRef.updateData(patch)
            wroteGame = true
        }

        let nomSnap = try await weekRef.collection("nominations")
            .whereField("espnEventId", isEqualTo: game.espnEventId)
            .getDocuments()
        var wroteNomination = false
        for doc in nomSnap.documents {
            try await doc.reference.updateData(patch)
            wroteNomination = true
        }

        for index in nominations.indices where nominations[index].espnEventId == game.espnEventId {
            nominations[index].spread = spread
            nominations[index].spreadTeamId = spreadTeamId
        }
        if let index = slateGames.firstIndex(where: {
            $0.id == game.id || $0.espnEventId == game.espnEventId
        }) {
            slateGames[index].spread = spread
            slateGames[index].spreadTeamId = spreadTeamId
        }

        guard wroteGame || wroteNomination else {
            throw PickError.slateGameNotFound
        }
    }

    /// Resolves the live game document. Never creates a new doc.
    private func existingGameDocument(
        in gamesRef: CollectionReference,
        game: SlateGame
    ) async throws -> DocumentReference? {
        var seen = Set<String>()
        for candidate in [game.id, game.espnEventId] where seen.insert(candidate).inserted && !candidate.isEmpty {
            let snap = try await gamesRef.document(candidate).getDocument()
            if snap.exists { return snap.reference }
        }
        let query = try await gamesRef
            .whereField("espnEventId", isEqualTo: game.espnEventId)
            .limit(to: 1)
            .getDocuments()
        return query.documents.first?.reference
    }

    func bulkImportGames(
        groupId: String,
        weekId: String,
        games: [SlateGame],
        rules: GroupRules,
        week: WeekSummary
    ) async throws {
        let slateSize = week.slateSize > 0 ? week.slateSize : rules.slateSize
        let gamesRef = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
            .collection("games")
        let existingSnap = try await gamesRef.getDocuments()
        let existing = existingSnap.documents.compactMap { doc in
            SlateGame.fromDocument(id: doc.documentID, data: doc.data())
        }
        let existingIds = Set(existing.map(\.espnEventId) + existingSnap.documents.map(\.documentID))
        let remaining = slateSize - existingSnap.documents.count
        guard remaining > 0 else { throw PickError.slateFull }

        var added: [SlateGame] = []
        for game in games {
            guard added.count < remaining else { break }
            guard !SelectionKickoffGate.hasKickedOff(game) else { continue }
            guard !existingIds.contains(game.espnEventId) else { continue }
            guard !added.contains(where: { $0.espnEventId == game.espnEventId }) else { continue }
            try await gamesRef.document(game.id).setData(from: game)
            added.append(game)
        }
    }

    /// One-shot league board for a week. Does **not** assign `slateGames` / `allPicks`
    /// so browsing Season History cannot clobber the live current week.
    func fetchLeagueBoard(
        groupId: String,
        weekId: String
    ) async throws -> (week: WeekSummary, games: [SlateGame], picks: [UserPick]) {
        let weekRef = db.week(groupId: groupId, weekId: weekId)
        let weekDoc = try await weekRef.getDocument()
        let week = try weekDoc.data(as: WeekSummary.self)

        let gamesSnap = try await weekRef.collection(FirestoreCollection.games).getDocuments()
        let games = SlateGameDecoding.sortedByKickoff(
            gamesSnap.documents.compactMap { doc in
                SlateGame.fromDocument(id: doc.documentID, data: doc.data())
            }
        )

        var picks: [UserPick] = []
        do {
            let picksSnap = try await weekRef.collection(FirestoreCollection.picks).getDocuments(source: .server)
            picks = picksSnap.documents.compactMap { try? $0.data(as: UserPick.self) }
        } catch {
            if UserFacingError.isPermissionDenied(error) {
                picks = []
            } else if UserFacingError.isServerSourceUnavailable(error) {
                AppLog.notice(AppLog.firestore, "fetchLeagueBoard picks server hop failed; falling back to cache", metadata: [
                    "group_id": groupId,
                    "week_id": weekId,
                ])
                do {
                    let picksSnap = try await weekRef.collection(FirestoreCollection.picks).getDocuments()
                    picks = picksSnap.documents.compactMap { try? $0.data(as: UserPick.self) }
                } catch {
                    throw error
                }
            } else {
                throw error
            }
        }

        let revealedSnap = try await weekRef.collection(FirestoreCollection.revealedPicks).getDocuments()
        var revealed: [String: RevealedGamePicks] = [:]
        for doc in revealedSnap.documents {
            let data = doc.data()
            revealed[doc.documentID] = RevealedGamePicks(
                id: doc.documentID,
                picks: data["picks"] as? [String: String] ?? [:],
                confidenceUserIds: data["confidenceUserIds"] as? [String] ?? []
            )
        }
        picks = Self.mergingRevealedPicks(base: picks, revealed: revealed)

        return (week, games, picks)
    }

    func loadWeekHistory(groupId: String, weekId: String, userId: String) async throws -> WeekHistoryEntry? {
        let weekRef = db.collection("groups").document(groupId).collection("weeks").document(weekId)
        let weekDoc = try await weekRef.getDocument()
        guard let week = try? weekDoc.data(as: WeekSummary.self) else { return nil }

        let gamesSnap = try await weekRef.collection("games").getDocuments()
        let games = gamesSnap.documents.compactMap { doc in
            SlateGame.fromDocument(id: doc.documentID, data: doc.data())
        }

        let pickDoc = try await weekRef.collection("picks").document(userId).getDocument()
        let pick = try? pickDoc.data(as: UserPick.self)

        return WeekHistoryEntry(id: weekId, week: week, userPick: pick, slateGames: games)
    }

    enum PickError: LocalizedError {
        case duplicateGame
        case nominationLimitReached
        case slateFull
        case deadlinePassed
        case incompletePicks
        case unauthorized
        case cannotModifyLockedSlate
        case selectionClosed
        case pickemsNotOpen
        case slateGameNotFound
        case spreadLocked
        case gameKickedOff(String)
        case gameDisrupted(String)
        case selectionVetoed(String)
        case selectionVetoClosed
        case selectionVetoOwn
        case selectionVetoAlreadyVoted

        var errorDescription: String? {
            switch self {
            case .duplicateGame: return "This game has already been selected."
            case .nominationLimitReached: return "You've reached your Selection limit."
            case .slateFull: return "The league slate is full — no Selection slots left this week."
            case .deadlinePassed: return "The Pickems deadline has passed."
            case .incompletePicks: return "Please pick every game before submitting your Pickems."
            case .unauthorized: return "You can't remove this Selection."
            case .cannotModifyLockedSlate: return "The slate is locked — games can't be removed."
            case .selectionClosed: return "Selections can't be changed after the Selection deadline."
            case .pickemsNotOpen: return "Pickems open when every Selection is in or the Selection deadline passes. Your commissioner can lock early."
            case .slateGameNotFound: return "Couldn't find that game to update the spread. Pull to refresh and try again."
            case .spreadLocked: return "This game is locked, so the spread can't be changed."
            case .gameKickedOff(let message): return message
            case .gameDisrupted(let message): return message
            case .selectionVetoed(let matchup):
                return "\(matchup) was vetoed. Pick a different game."
            case .selectionVetoClosed:
                return "Veto is off for this league."
            case .selectionVetoOwn:
                return "You can't veto your own Selection."
            case .selectionVetoAlreadyVoted:
                return "You already voted to veto this Selection."
            }
        }
    }
}
