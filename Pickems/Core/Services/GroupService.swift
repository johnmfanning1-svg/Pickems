import Foundation
import Security
import FirebaseFirestore
import FirebaseAuth

@MainActor
@Observable
final class GroupService {
    var groups: [PickemGroup] = []
    var selectedGroup: PickemGroup?
    var members: [GroupMember] = []
    /// League `members` currently belong to. Nil while loading or after a switch.
    var membersGroupId: String?
    var standings: GroupStandings?
    var currentWeek: WeekSummary?
    /// League `currentWeek` is being observed for. Week ids are shared, so a
    /// matching id is not enough to treat `currentWeek` as this league.
    var currentWeekGroupId: String? { observedGroupId }
    /// Weeks available for the selected group (Picks tab week bar). Ascending by season/week.
    var availableWeeks: [WeekSummary] = []
    /// League `availableWeeks` was loaded for. Week ids are shared across leagues,
    /// so a deadline mirror must not treat a matching id as this list.
    private(set) var availableWeeksGroupId: String?
    /// Commissioner Settings chip list — separate from Picks so a pin does not race the live selection.
    var commissionerAvailableWeeks: [WeekSummary] = []
    private(set) var commissionerAvailableWeeksGroupId: String?
    var seasonDateRangeByWeekId: [String: String] = [:]
    var cfbWeek: CFBWeekInfo?
    var seasonArchives: [SeasonArchive] = []
    var careerRecords: [CareerRecord] = []
    var isLoading = false
    var isClosingSeason = false
    var errorMessage: String?
    /// First `loadGroups` snapshot has arrived (even if empty). Gates onboarding vs main.
    var hasCompletedInitialGroupLoad = false
    /// True while a notification tap is holding the Pickems week against the live-week snap.
    var isHoldingDeepLinkWeek: Bool { deepLinkWeekHold != nil }

    /// Lazy so constructing `AppState` cannot touch Firestore before Firebase configure.
    @ObservationIgnored
    @ObservationIgnored private lazy var db = Firestore.firestore()
    @ObservationIgnored
    private var groupListener: ListenerRegistration?
    @ObservationIgnored
    private var weekListener: ListenerRegistration?
    @ObservationIgnored
    private var standingsListener: ListenerRegistration?
    @ObservationIgnored
    private var membersListener: ListenerRegistration?
    @ObservationIgnored
    private var seasonsListener: ListenerRegistration?
    @ObservationIgnored
    private var careerListener: ListenerRegistration?
    @ObservationIgnored
    private var observedWeekId: String?
    @ObservationIgnored
    private var observedGroupId: String?
    /// When true, Picks is browsing a non-active week — don't snap back to ESPN current on sync.
    @ObservationIgnored
    private var weekSelectionPinned = false
    /// Deep-link league id waiting for `loadGroups` to finish.
    @ObservationIgnored
    private var pendingGroupId: String?
    /// Week a notification asked for. Consumed by `selectGroup` or the next groups snapshot.
    @ObservationIgnored
    private var queuedDeepLink: (groupId: String, weekId: String)?
    @ObservationIgnored
    private var deepLinkWeekHold: String?
    @ObservationIgnored
    private var deepLinkWeekApplyInFlight = false
    @ObservationIgnored
    private var availableWeeksLoadToken = 0
    @ObservationIgnored
    private var commissionerAvailableWeeksLoadToken = 0

    func loadGroups(for userId: String) {
        groupListener?.remove()
        // Do not clear `hasCompletedInitialGroupLoad`. RootView unmounts MainTabView
        // (and every sheet) when this flag goes false after the first snapshot.
        AppLog.info(AppLog.firestore, "loadGroups listener attached", metadata: [
            "uid": AppEvents.shortUID(userId),
        ])
        groupListener = db.collection("groups")
            .whereField("memberIds", arrayContains: userId)
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let error {
                        self.hasCompletedInitialGroupLoad = true
                        UserFacingError.apply(error, to: &self.errorMessage, context: .listener)
                        AppEvents.failure(.groupsListenerError, error: error, metadata: [
                            "uid": AppEvents.shortUID(userId),
                        ])
                        return
                    }
                    var dropped = 0
                    self.groups = snapshot?.documents.compactMap { doc in
                        do {
                            return try doc.data(as: PickemGroup.self)
                        } catch {
                            dropped += 1
                            AppEvents.track(.groupsDecodeDropped, metadata: [
                                "doc_id": doc.documentID,
                                "error": AppLog.describe(error),
                            ])
                            return nil
                        }
                    } ?? []
                    if dropped > 0 {
                        AppLog.notice(AppLog.firestore, "dropped undecodable group docs", metadata: [
                            "count": "\(dropped)",
                            "kept": "\(self.groups.count)",
                        ])
                    }
                    self.hasCompletedInitialGroupLoad = true
                    Task { @MainActor in
                        await self.backfillInviteCodeIndexes(for: userId)
                    }
                    let previousSelectedId = self.selectedGroup?.id
                    if let pendingId = self.pendingGroupId,
                       let pending = self.groups.first(where: { $0.id == pendingId }) {
                        self.pendingGroupId = nil
                        self.selectedGroup = pending
                    } else if let selected = self.selectedGroup {
                        if let latest = self.groups.first(where: { $0.id == selected.id }) {
                            self.selectedGroup = latest
                            self.trimMembersToSelectedRoster()
                        } else {
                            self.selectedGroup = self.groups.first
                            self.clearWeekObservationIfNeeded()
                        }
                    } else {
                        self.selectedGroup = self.groups.first
                    }
                    if previousSelectedId != self.selectedGroup?.id {
                        self.resetRosterForGroupChange()
                    }
                    if let group = self.selectedGroup {
                        let groupId = group.id
                        // Avoid re-entrant ESPN/week observe on every membership metadata tick.
                        let selectionChanged = previousSelectedId != groupId
                        if let queued = self.queuedDeepLink, queued.groupId == groupId {
                            self.queuedDeepLink = nil
                            self.deepLinkWeekHold = queued.weekId
                            self.deepLinkWeekApplyInFlight = true
                            self.weekSelectionPinned = true
                            await self.selectWeek(weekId: queued.weekId)
                            self.deepLinkWeekApplyInFlight = false
                            await self.reconcileSelectionWeekSnapshot(
                                groupId: groupId,
                                rules: group.rules,
                                memberCount: group.memberCount
                            )
                            await self.loadAvailableWeeks(groupId: groupId)
                        } else if self.deepLinkWeekApplyInFlight {
                            await self.reconcileSelectionWeekSnapshot(
                                groupId: groupId,
                                rules: group.rules,
                                memberCount: group.memberCount
                            )
                        } else if selectionChanged || self.observedGroupId != groupId || self.currentWeek == nil {
                            await self.syncCurrentWeekFromESPN(groupId: groupId)
                        } else {
                            // Late joiners: membership grew while already observing this week.
                            // Expand selection-week slateSize without a full ESPN remount.
                            await self.reconcileSelectionWeekSnapshot(
                                groupId: groupId,
                                rules: group.rules,
                                memberCount: group.memberCount
                            )
                        }
                    } else {
                        self.clearWeekObservationIfNeeded()
                    }
                    CrashReport.setValue("\(self.groups.count)", forKey: "group_count")
                }
            }
    }

    /// Updates the open league. `MainTabView` reloads the widget and Live Activity
    /// immediately when `selectedGroup` changes, so Follow tracks this switch.
    func selectGroup(_ group: PickemGroup) {
        let queuedWeek = queuedDeepLink?.groupId == group.id ? queuedDeepLink?.weekId : nil
        queuedDeepLink = nil
        pendingGroupId = nil
        adoptSelectedGroup(group)
        if let queuedWeek {
            deepLinkWeekHold = queuedWeek
            deepLinkWeekApplyInFlight = true
            weekSelectionPinned = true
        } else {
            deepLinkWeekHold = nil
            deepLinkWeekApplyInFlight = false
            weekSelectionPinned = false
        }
        invalidateAvailableWeeksLoads()
        availableWeeks = []
        availableWeeksGroupId = nil
        seasonDateRangeByWeekId = [:]
        Task {
            if let queuedWeek {
                await selectWeek(weekId: queuedWeek)
                deepLinkWeekApplyInFlight = false
            } else {
                await syncCurrentWeekFromESPN(groupId: group.id)
            }
            await reconcileSelectionWeekSnapshot(
                groupId: group.id,
                rules: group.rules,
                memberCount: group.memberCount
            )
            await loadAvailableWeeks(groupId: group.id)
        }
    }

    /// Select by id (push / deep link). If the league is not loaded yet, remember it.
    /// `weekId` pins that week instead of the calendar's current week.
    func selectGroup(id: String, weekId: String? = nil) {
        if let weekId {
            queuedDeepLink = (groupId: id, weekId: weekId)
        } else {
            queuedDeepLink = nil
            deepLinkWeekApplyInFlight = false
        }
        if let group = groups.first(where: { $0.id == id }) {
            selectGroup(group)
        } else {
            pendingGroupId = id
        }
    }

    func clearDeepLinkWeekHold() {
        deepLinkWeekHold = nil
    }

    /// Resolved `weeks/{id}` for the live ESPN week and league rules.
    nonisolated static func activeWeekId(
        rules: GroupRules,
        espn: CFBWeekInfo,
        now: Date = Date(),
        defaults: UserDefaults = .standard
    ) -> String {
        CFBWeekSync.weekId(for: espn, rules: rules, now: now, defaults: defaults)
    }

    func activeWeekId(rules: GroupRules? = nil) -> String? {
        guard let cfbWeek else { return nil }
        let resolvedRules = rules ?? selectedGroup?.rules ?? .default
        return Self.activeWeekId(rules: resolvedRules, espn: cfbWeek)
    }

    /// True when `week` is after the calendar's current Pickems week (e.g. W1 during Week 0).
    func isFutureWeek(_ week: WeekSummary) -> Bool {
        guard let cfb = cfbWeek else { return false }
        let rules = selectedGroup?.rules ?? .default
        let activeId = Self.activeWeekId(rules: rules, espn: cfb)
        return Self.isFutureWeek(week, comparedToActiveWeekId: activeId)
    }

    /// Compare chip order using the active week's season year (bowl ids carry their own year).
    nonisolated static func isFutureWeek(_ week: WeekSummary, comparedToActiveWeekId activeId: String) -> Bool {
        let activeNumber = CFBWeekSync.parseWeekId(activeId)?.weekNumber ?? 0
        let activeSeasonYear = CFBWeekSync.parseWeekId(activeId)?.seasonYear ?? week.seasonYear
        let weekRank = PickemsWeekSort.rank(
            seasonYear: week.seasonYear,
            weekId: week.id,
            weekNumber: week.weekNumber
        )
        let activeRank = PickemsWeekSort.rank(
            seasonYear: activeSeasonYear,
            weekId: activeId,
            weekNumber: activeNumber
        )
        if weekRank.seasonYear != activeRank.seasonYear {
            return weekRank.seasonYear > activeRank.seasonYear
        }
        return weekRank.ordinal > activeRank.ordinal
    }

    /// Drop a pinned browse immediately so Selections/Pickems don't paint the old week for a frame.
    func unpinToActiveWeekLocally() {
        if deepLinkWeekHold != nil { return }
        weekSelectionPinned = false
        guard let activeId = activeWeekId() else { return }
        if availableWeeksGroupId == selectedGroup?.id,
           let known = availableWeeks.first(where: { $0.id == activeId }),
           currentWeek?.id != known.id {
            currentWeek = known
        }
        guard let groupId = selectedGroup?.id else { return }
        observeGroupDetails(groupId: groupId, weekId: activeId)
    }

    /// Unpin any browsed week and re-attach to the calendar's current week.
    func jumpToActiveWeek() async {
        if deepLinkWeekHold != nil { return }
        unpinToActiveWeekLocally()
        guard let groupId = selectedGroup?.id else { return }
        await syncCurrentWeekFromESPN(groupId: groupId)
    }

    func dateRangeLabel(for weekId: String) -> String? {
        if let label = seasonDateRangeByWeekId[weekId] {
            return label
        }
        return CFBBowlSeason.parseWeekId(weekId)?.slot.chipDateRange
    }

    /// True when the week chip list was loaded for `groupId`.
    /// Week ids are shared, so callers must not read `availableWeeks` for another league.
    func availableWeeksBelong(to groupId: String) -> Bool {
        availableWeeksGroupId == groupId
    }

    func commissionerAvailableWeeksBelong(to groupId: String) -> Bool {
        commissionerAvailableWeeksGroupId == groupId
    }

    /// Switch the observed week for the selected group (Picks week tabs). Defaults stay on the active ESPN week.
    func selectWeek(weekId: String) async {
        guard let groupId = selectedGroup?.id else { return }
        let liveWeekId = activeWeekId()
        weekSelectionPinned = liveWeekId.map { $0 != weekId } ?? (observedWeekId != weekId)
        // Seed immediately so Picks/pick listeners don't briefly attach to the previous week.
        // Only from this league's chip list — `2026-W7` exists in every league.
        if let known = seededWeekSummary(groupId: groupId, weekId: weekId) {
            currentWeek = known
        }
        // Attach the new week observer before any await. Leaving the previous week's
        // listener live during `ensureWeekDocumentExists` lets a stale snapshot
        // overwrite `currentWeek` (Week 1 → Week 0 "Slate is set" → Week 1).
        if !(observedGroupId == groupId && observedWeekId == weekId && weekListener != nil) {
            observeGroupDetails(groupId: groupId, weekId: weekId)
        }
        let rules = selectedGroup?.rules ?? .default
        await ensureWeekDocumentExists(
            groupId: groupId,
            weekId: weekId,
            info: weekInfo(forWeekId: weekId),
            rules: rules
        )
    }

    /// Rules and member count for the explicit `groupId` being loaded — not only
    /// the live selection, so a pinned Commissioner Settings sheet can render chips.
    private func leagueForWeekLoading(groupId: String) -> PickemGroup? {
        if let selectedGroup, selectedGroup.id == groupId { return selectedGroup }
        return groups.first { $0.id == groupId }
    }

    /// Picks tab bar and Commissioner Settings can seed the same browse week.
    func seededWeekSummary(groupId: String, weekId: String) -> WeekSummary? {
        if availableWeeksGroupId == groupId,
           let week = availableWeeks.first(where: { $0.id == weekId }) {
            return week
        }
        if commissionerAvailableWeeksGroupId == groupId,
           let week = commissionerAvailableWeeks.first(where: { $0.id == weekId }) {
            return week
        }
        return nil
    }

    private func invalidateAvailableWeeksLoads() {
        availableWeeksLoadToken += 1
    }

    private func beginAvailableWeeksLoad() -> Int {
        availableWeeksLoadToken += 1
        return availableWeeksLoadToken
    }

    private func beginCommissionerAvailableWeeksLoad() -> Int {
        commissionerAvailableWeeksLoadToken += 1
        return commissionerAvailableWeeksLoadToken
    }

    private func sortedAvailableWeeksForChipBar(groupId: String) async throws -> [WeekSummary] {
        var weeks = try await fetchPastWeeks(groupId: groupId, limit: 20)
        if observedGroupId == groupId,
           let current = currentWeek,
           !weeks.contains(where: { $0.id == current.id }) {
            weeks.append(current)
        }
        let year = currentWeek?.seasonYear
            ?? cfbWeek?.seasonYear
            ?? CFBSeasonCalendar.seasonYear()
        let league = leagueForWeekLoading(groupId: groupId)
        let rules = league?.rules ?? .default
        let calendarWeeks: [CFBSeasonWeek]
        if rules.isBowlSeasonOnly {
            calendarWeeks = []
        } else {
            calendarWeeks = CFBWeekCalendar.seasonWeeksForChipBar(
                await ESPNService.shared.seasonWeeks(year: year)
            )
        }
        let bowlSlots = CFBBowlSeason.calendarSlots(
            seasonYear: year,
            settings: rules.effectiveBowlSeason
        )
        seasonDateRangeByWeekId = Dictionary(
            uniqueKeysWithValues: (calendarWeeks + bowlSlots).map { ($0.id, $0.dateRangeLabel) }
        )
        let memberCount = max(league?.memberCount ?? 1, 1)
        var byId = Dictionary(uniqueKeysWithValues: weeks.map { ($0.id, $0) })
        for slot in calendarWeeks where byId[slot.id] == nil {
            byId[slot.id] = CFBWeekSync.makeWeekSummary(
                id: slot.id,
                info: CFBWeekInfo(
                    seasonYear: slot.seasonYear,
                    weekNumber: slot.espnWeekNumber,
                    seasonType: cfbWeek?.seasonType ?? 2,
                    label: slot.dateRangeLabel
                ),
                rules: rules,
                memberCount: memberCount
            )
        }
        for slot in bowlSlots where byId[slot.id] == nil {
            guard let bowl = CFBBowlSeason.parseWeekId(slot.id) else { continue }
            byId[slot.id] = CFBBowlSeason.makeWeekSummary(
                id: slot.id,
                slot: bowl.slot,
                rules: rules,
                memberCount: memberCount
            )
        }
        let merged = Self.sortedWeeksAscending(Array(byId.values))
        return BowlSeasonLeagueExperience.filteredWeekChipsForBowlConfiguration(merged, rules: rules)
    }

    /// Loads weeks for the horizontal Picks tab bar, filling future ESPN weeks that are not minted yet.
    func loadAvailableWeeks(groupId: String) async {
        let requestToken = beginAvailableWeeksLoad()
        do {
            let sorted = try await sortedAvailableWeeksForChipBar(groupId: groupId)
            guard AvailableWeeksLoadCommit.shouldCommit(
                requestToken: requestToken,
                latestToken: availableWeeksLoadToken
            ), selectedGroup?.id == groupId else { return }
            availableWeeks = sorted
            availableWeeksGroupId = groupId
        } catch {
            guard AvailableWeeksLoadCommit.shouldCommit(
                requestToken: requestToken,
                latestToken: availableWeeksLoadToken
            ), selectedGroup?.id == groupId else { return }
            if let current = currentWeek, observedGroupId == groupId {
                availableWeeks = [current]
            } else {
                availableWeeks = []
            }
            availableWeeksGroupId = groupId
        }
    }

    /// Week chips for Commissioner Settings on the pinned `groupId` (not the shared Picks slot).
    func loadCommissionerAvailableWeeks(groupId: String) async {
        let requestToken = beginCommissionerAvailableWeeksLoad()
        do {
            let sorted = try await sortedAvailableWeeksForChipBar(groupId: groupId)
            guard AvailableWeeksLoadCommit.shouldCommit(
                requestToken: requestToken,
                latestToken: commissionerAvailableWeeksLoadToken
            ) else { return }
            commissionerAvailableWeeks = sorted
            commissionerAvailableWeeksGroupId = groupId
        } catch {
            guard AvailableWeeksLoadCommit.shouldCommit(
                requestToken: requestToken,
                latestToken: commissionerAvailableWeeksLoadToken
            ) else { return }
            if let current = currentWeek, observedGroupId == groupId {
                commissionerAvailableWeeks = [current]
            } else {
                commissionerAvailableWeeks = []
            }
            commissionerAvailableWeeksGroupId = groupId
        }
    }

    func syncCurrentWeekFromESPN(groupId: String) async {
        if deepLinkWeekApplyInFlight { return }
        let rules = selectedGroup?.rules ?? .default
        let weekInfo: CFBWeekInfo
        do {
            weekInfo = try await ESPNService.shared.currentWeek()
        } catch {
            UserFacingError.apply(error, to: &errorMessage)
            if observedWeekId == nil {
                observeGroupDetails(groupId: groupId, weekId: CFBWeekSync.fallbackWeekId())
            }
            return
        }

        cfbWeek = weekInfo
        let weekId = await resolvedWeekIdToObserve(groupId: groupId, espn: weekInfo, rules: rules)

        // Already listening to this week — never remount (remounts clear/jitter Home).
        if observedGroupId == groupId, observedWeekId == weekId {
            await ensureWeekDocumentExists(groupId: groupId, weekId: weekId, info: weekInfo, rules: rules)
            return
        }

        // Picks tab may be browsing a past week — keep that observation; still seed the active week doc.
        if weekSelectionPinned, observedGroupId == groupId, observedWeekId != nil {
            await ensureWeekDocumentExists(groupId: groupId, weekId: weekId, info: weekInfo, rules: rules)
            return
        }

        isLoading = currentWeek == nil
        defer { isLoading = false }

        await ensureWeekDocumentExists(groupId: groupId, weekId: weekId, info: weekInfo, rules: rules)
        observeGroupDetails(groupId: groupId, weekId: weekId)
    }

    /// Week 0 is minted for new/empty groups. In-progress 2026-W1 groups stay on W1 until
    /// the admin migration creates 2026-W0 so every member flips together.
    private func resolvedWeekIdToObserve(
        groupId: String,
        espn: CFBWeekInfo,
        rules: GroupRules
    ) async -> String {
        let app = CFBWeekCalendar.resolve(espn: espn, rules: rules)
        guard app.weekNumber == 0 else { return app.id }

        let weeks = db.collection("groups").document(groupId).collection("weeks")
        if let w0 = try? await weeks.document(app.id).getDocument(), w0.exists {
            return app.id
        }

        let w1Id = "\(app.seasonYear)-W1"
        if let w1 = try? await weeks.document(w1Id).getDocument(), w1.exists,
           weekDocumentHasUserActivity(w1) {
            return w1Id
        }
        return app.id
    }

    private func weekDocumentHasUserActivity(_ snapshot: DocumentSnapshot) -> Bool {
        guard let week = try? snapshot.data(as: WeekSummary.self) else { return false }
        if week.nominationCount > 0 { return true }
        if week.status != .selection { return true }
        if week.selectionDeadline != nil,
           week.selectionDeadlineSetBy != DefaultSelectionLockStamp.setBy {
            return true
        }
        if week.pickDeadline != nil { return true }
        if week.lockedAt != nil { return true }
        return false
    }

    private func weekInfo(forWeekId weekId: String) -> CFBWeekInfo {
        if let bowl = CFBBowlSeason.parseWeekId(weekId) {
            return CFBWeekInfo(
                seasonYear: bowl.seasonYear,
                weekNumber: CFBBowlSeason.espnPostseasonWeek,
                seasonType: CFBBowlSeason.postseasonSeasonType,
                label: CFBBowlSeason.displayLabel(
                    for: WeekSummary(
                        id: weekId,
                        seasonYear: bowl.seasonYear,
                        weekNumber: bowl.slot.pickemsWeekNumber,
                        status: .selection,
                        slateSize: 1,
                        selectionMode: .commissioner,
                        selectionsPerMember: 1,
                        nominationCount: 0,
                        seasonType: CFBBowlSeason.postseasonSeasonType,
                        bowlSlot: bowl.slot.rawValue
                    )
                )
            )
        }
        let parsed = CFBWeekSync.parseWeekId(weekId)
        let year = parsed?.seasonYear ?? cfbWeek?.seasonYear ?? CFBSeasonCalendar.seasonYear()
        let appWeek = parsed?.weekNumber ?? 0
        return CFBWeekInfo(
            seasonYear: year,
            weekNumber: CFBWeekCalendar.espnScoreboardWeek(appWeek),
            seasonType: cfbWeek?.seasonType ?? 2,
            label: "Season \(year) | Week \(appWeek)"
        )
    }

    private static func sortedWeeksAscending(_ weeks: [WeekSummary]) -> [WeekSummary] {
        weeks.sorted(by: CFBBowlSeason.compareWeekOrder)
    }

    private func ensureWeekDocumentExists(
        groupId: String,
        weekId: String,
        info: CFBWeekInfo,
        rules: GroupRules
    ) async {
        let weekRef = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
        do {
            let snapshot = try await weekRef.getDocument()
            if !snapshot.exists {
                let memberCount = selectedGroup?.id == groupId
                    ? max(selectedGroup?.memberIds.count ?? members.count, 1)
                    : max(members.count, 1)
                let week = CFBWeekSync.makeWeekSummary(
                    id: weekId,
                    info: info,
                    rules: rules,
                    memberCount: memberCount
                )
                try await weekRef.setData(from: week)
                // Seed local state immediately so Home doesn't flash an empty week card.
                publishCurrentWeekIfUnpinned(week, groupId: groupId)
                await seedFixedSlateIfNeeded(groupId: groupId, weekId: weekId, week: week, rules: rules)
            } else {
                let existing = try? snapshot.data(as: WeekSummary.self)
                if let existing {
                    publishCurrentWeekIfUnpinned(existing, groupId: groupId)
                    await seedFixedSlateIfNeeded(
                        groupId: groupId,
                        weekId: weekId,
                        week: existing,
                        rules: rules
                    )
                }
                await reconcileSelectionWeekSnapshot(
                    groupId: groupId,
                    rules: rules,
                    memberCount: selectedGroup?.id == groupId
                        ? selectedGroup?.memberCount
                        : nil
                )
            }
        } catch {
            UserFacingError.apply(error, to: &errorMessage)
        }
    }

    /// Keep a pinned Picks/Selections week (including future W1 during Week 0) from
    /// being overwritten when we seed the calendar's active week document.
    private func publishCurrentWeekIfUnpinned(_ week: WeekSummary, groupId: String) {
        // A stale sync for the previous league must not install its week over the
        // one on screen. Matching week ids are not the same document.
        guard selectedGroup?.id == groupId else { return }
        guard WeekObservationSnapshotPolicy.shouldApply(
            weekSelectionPinned: weekSelectionPinned,
            currentWeekId: currentWeek?.id,
            snapshotWeekId: week.id,
            observedWeekId: observedWeekId
        ) else {
            return
        }
        // Same week id in another league is a different document. Replace it.
        // Once we are already observing this league, keep the on-screen copy so a
        // re-fetch does not wipe a deadline the commissioner just saved.
        if observedGroupId == groupId, currentWeek?.id == week.id {
            return
        }
        currentWeek = week
    }

    /// Writes ESPN's Saturday openers onto a fixed-slate Week 0. Idempotent merge.
    private func seedFixedSlateIfNeeded(
        groupId: String,
        weekId: String,
        week: WeekSummary,
        rules: GroupRules
    ) async {
        guard week.skipsSelection else { return }
        do {
            let leagueRules = selectedGroup?.id == groupId
                ? (selectedGroup?.rules ?? rules)
                : rules
            let playoffEventIds: Set<String>
            let catalogGames: [ESPNGame]
            if CFBBowlSeason.isBowlFullSlateWeek(week) {
                let scoreboard = try await ESPNService.shared.fetchScoreboard(for: week)
                guard !scoreboard.isEmpty else { return }
                do {
                    playoffEventIds = try await ESPNService.shared.playoffEventIds(
                        seasonType: week.resolvedSeasonType
                    )
                } catch {
                    AppLog.error(
                        AppLog.network,
                        "playoff event ids fetch failed; seeding without week-999 playoff overlay",
                        error: error
                    )
                    playoffEventIds = []
                }
                catalogGames = BowlCatalogClientSeed.filteredCatalogGames(
                    games: scoreboard,
                    rules: leagueRules,
                    playoffEventIds: playoffEventIds
                )
            } else {
                playoffEventIds = []
                catalogGames = try await ESPNService.shared.fetchScoreboard(for: week)
            }
            guard !catalogGames.isEmpty else { return }
            let games = catalogGames
            let weekRef = db.collection("groups").document(groupId)
                .collection("weeks").document(weekId)
            let gamesRef = weekRef.collection("games")
            let existingSnap = try await gamesRef.getDocuments()
            let existingByEventId: [String: (documentId: String, game: SlateGame)] = Dictionary(
                existingSnap.documents.compactMap { doc in
                    guard let game = SlateGame.fromDocument(id: doc.documentID, data: doc.data()) else {
                        return nil
                    }
                    return (game.espnEventId, (doc.documentID, game))
                },
                uniquingKeysWith: { first, _ in first }
            )
            let existingIds = Set(existingSnap.documents.map(\.documentID))
            var kickoffs: [Date] = existingByEventId.values.map(\.game.kickoff)
            let bowlCatalog = CFBBowlSeason.isBowlFullSlateWeek(week)
            for game in games {
                let slate: SlateGame
                if bowlCatalog {
                    guard let catalogSlate = BowlCatalogClientSeed.slateGame(
                        from: game,
                        playoffEventIds: playoffEventIds
                    ) else { continue }
                    slate = catalogSlate
                } else {
                    slate = game.toSlateGame()
                }
                if !existingIds.contains(slate.espnEventId) {
                    // A game that has already kicked off cannot be created.
                    // Rules reject that write for every client, including the commissioner.
                    if SelectionKickoffGate.hasKickedOff(slate) { continue }
                    do {
                        try await gamesRef.document(slate.espnEventId).setData(from: slate)
                    } catch {
                        AppLog.error(
                            AppLog.network,
                            "fixed slate game create failed \(slate.espnEventId)",
                            error: error
                        )
                    }
                } else if let existing = existingByEventId[slate.espnEventId] {
                    let spreadLocked = WeekTransition.isSpreadLocked(existing.game, week: week)
                    let gameRef = gamesRef.document(existing.documentId)
                    let leaguePatch: [String: Any]
                    let livePatch: [String: Any]
                    if bowlCatalog {
                        leaguePatch = BowlCatalogClientSeed.leagueSpreadRefreshPatch(
                            existing: existing.game,
                            incoming: slate,
                            spreadLocked: spreadLocked
                        )
                        livePatch = BowlCatalogClientSeed.liveSpreadRefreshPatch(
                            existing: existing.game,
                            incoming: slate
                        )
                    } else {
                        leaguePatch = BowlCatalogClientSeed.leagueSpreadRefreshPatch(
                            existing: existing.game,
                            incoming: slate,
                            spreadLocked: spreadLocked
                        )
                        livePatch = BowlCatalogClientSeed.liveSpreadRefreshPatch(
                            existing: existing.game,
                            incoming: slate
                        )
                    }
                    for patch in [leaguePatch, livePatch] where !patch.isEmpty {
                        do {
                            try await gameRef.updateData(patch)
                        } catch {
                            AppLog.error(
                                AppLog.network,
                                "fixed slate line refresh failed \(slate.espnEventId)",
                                error: error
                            )
                        }
                    }
                }
                kickoffs.append(slate.kickoff)
            }
            let postSeedSnap = try await gamesRef.getDocuments()
            var updates: [String: Any] = [
                "slateSize": bowlCatalog ? postSeedSnap.documents.count : games.count,
                "slateSource": bowlCatalog
                    ? CFBBowlSeason.bowlCatalogSlateSource
                    : CFBWeekCalendar.weekZeroSlateSource,
            ]
            if bowlCatalog {
                updates["bowlFullSlate"] = true
            }
            if week.status == .selection {
                updates["status"] = WeekStatus.picking.rawValue
            }
            var lockGames = postSeedSnap.documents.compactMap { doc -> (id: String, kickoff: Date)? in
                guard let slate = SlateGame.fromDocument(id: doc.documentID, data: doc.data()) else { return nil }
                return (slate.id, slate.kickoff)
            }
            if lockGames.isEmpty {
                lockGames = games.map { game -> (id: String, kickoff: Date) in
                    let slate = game.toSlateGame()
                    return (slate.id, slate.kickoff)
                }
            }
            if (week.pickDeadline == nil || week.pickLockMode == nil), selectedGroup?.id == groupId {
                let lockRules = selectedGroup?.id == groupId
                    ? (selectedGroup?.rules ?? leagueRules)
                    : leagueRules
                for (key, value) in WeekTransition.lockSnapshotFields(
                    rules: lockRules,
                    games: lockGames,
                    bowlFullSlate: bowlCatalog
                ) {
                    if key == "pickDeadline", week.pickDeadline != nil { continue }
                    updates[key] = value
                }
            }
            if week.lockedAt == nil {
                updates["lockedAt"] = Timestamp(date: Date())
            }
            try await weekRef.updateData(updates)
            if observedGroupId == groupId, currentWeek?.id == weekId {
                currentWeek?.slateSize = bowlCatalog ? postSeedSnap.documents.count : games.count
                currentWeek?.slateSource = bowlCatalog
                    ? CFBBowlSeason.bowlCatalogSlateSource
                    : CFBWeekCalendar.weekZeroSlateSource
                currentWeek?.bowlFullSlate = bowlCatalog ? true : nil
                if week.status == .selection {
                    currentWeek?.status = .picking
                }
                if currentWeek?.pickDeadline == nil, selectedGroup?.id == groupId {
                    currentWeek?.pickDeadline = kickoffs.min()
                }
                if currentWeek?.pickLockMode == nil, selectedGroup?.id == groupId {
                    currentWeek?.pickLockMode = selectedGroup?.rules.pickDeadline == .rolling ? .rolling : .firstKickoff
                    currentWeek?.weekLockAt = selectedGroup?.rules.pickDeadline == .rolling
                        ? kickoffs.max()
                        : kickoffs.min()
                }
                if currentWeek?.lockedAt == nil {
                    currentWeek?.lockedAt = Date()
                }
            }
        } catch {
            AppLog.error(AppLog.network, "week 0 slate seed failed", error: error)
        }
    }

    #if DEBUG
    /// Unit tests only. When set, replaces the Firestore `setSelectionDeadline` write.
    var unitTestSetSelectionDeadline: (
        (String, String, Date, String) async throws -> Void
    )?
    #endif

    /// Commissioner sets the nomination deadline for one league's week.
    /// `groupId` is the league the editor captured. A shared week id must not
    /// copy the deadline onto another league still on screen.
    func setSelectionDeadline(
        groupId: String,
        weekId: String,
        deadline: Date,
        setByUserId: String
    ) async throws {
        #if DEBUG
        if let unitTestSetSelectionDeadline {
            try await unitTestSetSelectionDeadline(groupId, weekId, deadline, setByUserId)
            return
        }
        #endif
        let setAt = Date()
        let updates: [String: Any] = [
            "selectionDeadline": Timestamp(date: deadline),
            "selectionDeadlineSetAt": Timestamp(date: setAt),
            "selectionDeadlineSetBy": setByUserId,
        ]
        try await db.week(groupId: groupId, weekId: weekId).updateData(updates)
        // Chip switches reseed `currentWeek` from `availableWeeks`. Mirror the
        // write so leaving and coming back does not restore a pre-deadline copy,
        // but only on caches that still belong to this league.
        updateDisplayedWeek(groupId: groupId, weekId: weekId) { week in
            SelectionDeadlineLocal.apply(
                deadline: deadline,
                setAt: setAt,
                setBy: setByUserId,
                to: &week
            )
        }
    }

    /// Commissioner sets or extends the spread-pick deadline for one league's week.
    /// `isRollingLock` comes from the week the editor opened, not from whichever
    /// league is selected when the write finishes.
    func setPickDeadline(
        groupId: String,
        weekId: String,
        deadline: Date,
        isRollingLock: Bool
    ) async throws {
        try await db.week(groupId: groupId, weekId: weekId).updateData(
            PickDeadlineWrite.firestoreFields(deadline: deadline, isRollingLock: isRollingLock)
        )
        updateDisplayedWeek(groupId: groupId, weekId: weekId) { week in
            PickDeadlineWrite.apply(deadline: deadline, isRollingLock: isRollingLock, to: &week)
        }
    }

    /// Freeze every still-open rolling game immediately.
    func lockRemainingGamesNow(groupId: String, weekId: String) async throws {
        let now = Date()
        try await db.week(groupId: groupId, weekId: weekId).updateData(
            PickDeadlineWrite.firestoreFields(deadline: now, isRollingLock: true)
        )
        updateDisplayedWeek(groupId: groupId, weekId: weekId) { week in
            PickDeadlineWrite.apply(deadline: now, isRollingLock: true, to: &week)
        }
    }

    #if DEBUG
    /// Unit tests only. When set, replaces the Firestore reopen-to-selection write.
    var unitTestReopenWeekForSelections: ((String, String) async throws -> Void)?
    #endif

    /// Commissioner returns the week to `.selection` so members can remake Selections.
    func reopenWeekForSelections(groupId: String, weekId: String) async throws {
        #if DEBUG
        if let unitTestReopenWeekForSelections {
            try await unitTestReopenWeekForSelections(groupId, weekId)
            return
        }
        #endif
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        try requireWeekOperator(group)

        try await db.week(groupId: groupId, weekId: weekId).updateData(
            WeekTransition.toSelectionUpdates()
        )
        // Drop a passed (or any) Selection deadline so `canRemakeSelections` and
        // nomination rules open again, and reset the CF bookkeeping flag so a
        // newly set deadline can auto-open Pickems later.
        try await db.week(groupId: groupId, weekId: weekId).updateData([
            "selectionDeadline": FieldValue.delete(),
            "selectionDeadlineSetAt": FieldValue.delete(),
            "selectionDeadlineSetBy": FieldValue.delete(),
            "selectionDeadlinePassedNotified": FieldValue.delete(),
        ])
        updateDisplayedWeek(groupId: groupId, weekId: weekId) { week in
            SelectionDeadlineLocal.clear(on: &week)
        }
    }

    /// Apply a week-field change only when the on-screen cache is still that league.
    private func updateDisplayedWeek(
        groupId: String,
        weekId: String,
        mutate: (inout WeekSummary) -> Void
    ) {
        LeagueWeekCache.update(
            observedGroupId: observedGroupId,
            availableWeeksGroupId: availableWeeksGroupId,
            currentWeek: &currentWeek,
            availableWeeks: &availableWeeks,
            groupId: groupId,
            weekId: weekId,
            mutate: mutate
        )
    }

    /// Sets (or clears) one week's scoring mode directly. Commissioner Settings now
    /// changes league type through `setLeaguePickMode`, which also covers the current
    /// week; this stays for single-week repairs.
    func setWeekPickMode(
        groupId: String,
        weekId: String,
        pickMode: PickMode?,
        week: WeekSummary
    ) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        guard group.commissionerId == Auth.auth().currentUser?.uid else {
            throw GroupError.notCommissioner
        }
        guard WeekTransition.canChangeWeekPickMode(week, leagueMode: group.rules.pickMode) else {
            throw GroupError.weekPickModeLocked
        }

        let weekRef = db.week(groupId: groupId, weekId: weekId)
        let snapshot = try await weekRef.getDocument()
        if !snapshot.exists {
            var minted = week
            minted.pickMode = pickMode
            try await weekRef.setData(from: minted)
        } else if let pickMode {
            try await weekRef.updateData([FirestoreField.pickMode: pickMode.rawValue])
        } else {
            try await weekRef.updateData([FirestoreField.pickMode: FieldValue.delete()])
        }
        applyPickModeLocally(groupId: groupId, weekId: weekId, pickMode: pickMode)
    }

    private func applyPickModeLocally(groupId: String, weekId: String, pickMode: PickMode?) {
        updateDisplayedWeek(groupId: groupId, weekId: weekId) { week in
            week.pickMode = pickMode
        }
    }

    /// Commissioner reopens a locked week for picking with a new deadline.
    /// `isRollingLock` is the week the editor captured, not the league now selected.
    func reopenWeekForPicking(
        groupId: String,
        weekId: String,
        deadline: Date,
        isRollingLock: Bool
    ) async throws {
        var updates: [String: Any] = [
            "status": WeekStatus.picking.rawValue,
            "lockedAt": FieldValue.delete(),
        ]
        for (key, value) in PickDeadlineWrite.firestoreFields(deadline: deadline, isRollingLock: isRollingLock) {
            updates[key] = value
        }
        try await db.week(groupId: groupId, weekId: weekId).updateData(updates)
        updateDisplayedWeek(groupId: groupId, weekId: weekId) { week in
            week.status = .picking
            week.lockedAt = nil
            PickDeadlineWrite.apply(deadline: deadline, isRollingLock: isRollingLock, to: &week)
        }
    }

    func createGroup(
        name: String,
        commissionerId: String,
        displayName: String,
        avatarColorHex: String? = nil,
        avatarImageURL: String? = nil,
        rules: GroupRules = .default,
        isPublic: Bool = false
    ) async throws -> LeagueCreateResult {
        AppEvents.track(.onboardingCreateStarted, metadata: [
            "uid": AppEvents.shortUID(commissionerId),
            "is_public": isPublic ? "true" : "false",
            "season_scope": CreateLeagueWizardSupport.seasonScopeAnalyticsValue(rules.seasonScope),
        ])
        do {
            let inviteCode = generateInviteCode()
            let groupRef = db.collection("groups").document()
            let group = PickemGroup(
                id: groupRef.documentID,
                name: name,
                inviteCode: inviteCode,
                commissionerId: commissionerId,
                memberIds: [commissionerId],
                rules: rules,
                createdAt: Date(),
                isPublic: isPublic
            )
            // `LeagueVisibility.createWriteOrder`: the group document (including
            // isPublic) has to commit before the Browse index. Rules read that
            // document and deny the index row until isPublic is true.
            try await groupRef.setData(from: group)
            try await db.collection("inviteCodes").document(inviteCode).setData(["groupId": groupRef.documentID])

            let member = GroupMember(
                id: commissionerId,
                displayName: displayName,
                avatarColorHex: avatarColorHex ?? AvatarColors.randomHex(),
                role: .commissioner,
                joinedAt: Date(),
                seasonWins: 0,
                seasonLosses: 0,
                avatarImageURL: avatarImageURL
            )
            try await groupRef.collection("members").document(commissionerId)
                .setData(try memberDocumentForCreate(member))
            // Index last, and only once the league itself exists. A miss here
            // does not fail creation — the commissioner can save List in Browse
            // from settings, which writes the same row.
            let browseListingNotice = await listCreatedLeagueInBrowse(group)
            // Put the new league in `groups` before adopting so the membership
            // listener cannot bounce selection back to the previous league.
            if !groups.contains(where: { $0.id == group.id }) {
                groups.insert(group, at: 0)
            }
            adoptSelectedGroup(group)
            await syncCurrentWeekFromESPN(groupId: group.id)
            AppEvents.track(.onboardingCreateSucceeded, metadata: [
                "uid": AppEvents.shortUID(commissionerId),
                "group_id": group.id,
                "is_public": isPublic ? "true" : "false",
                "browse_listed": browseListingNotice == nil && isPublic ? "true" : "false",
                "season_scope": CreateLeagueWizardSupport.seasonScopeAnalyticsValue(rules.seasonScope),
            ])
            return LeagueCreateResult(group: group, browseListingNotice: browseListingNotice)
        } catch {
            AppEvents.failure(.onboardingCreateFailed, error: error, metadata: [
                "uid": AppEvents.shortUID(commissionerId),
            ])
            throw error
        }
    }

    /// Writes `publicLeagues/{id}` after the group doc is already public.
    /// Returns a notice when Browse will not show the league. Never throws.
    private func listCreatedLeagueInBrowse(_ group: PickemGroup) async -> String? {
        guard group.isPublic else { return nil }
        let row = LeagueVisibility.indexRow(
            groupId: group.id,
            name: group.name,
            inviteCode: group.inviteCode,
            memberCount: group.memberCount
        )
        let publishError: Error?
        if let row {
            publishError = await PublicLeagueIndexPublish.attempt {
                var payload = row.storedFields()
                payload["updatedAt"] = FieldValue.serverTimestamp()
                try await self.db.collection(PublicLeagueBrowse.indexCollection)
                    .document(row.groupId)
                    .setData(payload)
            }
            if let publishError {
                AppLog.error(
                    AppLog.firestore,
                    "public league index write failed",
                    error: publishError,
                    metadata: [
                        "group_id": group.id,
                        "attempts": "\(PublicLeagueIndexPublish.maxAttempts)",
                    ]
                )
            }
        } else {
            publishError = nil
            AppLog.notice(AppLog.firestore, "public league index skipped — row would be rejected", metadata: [
                "group_id": group.id,
            ])
        }
        return LeagueVisibility.browseListingNotice(
            isPublic: group.isPublic,
            indexRow: row,
            publishError: publishError
        )
    }

    /// Reads the discoverable index row for a shared league link. Nil when private or missing.
    func fetchPublicLeagueListing(groupId: String) async -> PublicLeagueListing? {
        let trimmed = groupId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            let doc = try await db.collection(PublicLeagueBrowse.indexCollection).document(trimmed).getDocument()
            guard doc.exists else { return nil }
            let row = try doc.data(as: PublicLeagueListing.self)
            guard PublicLeagueBrowse.joinCode(for: row) != nil else { return nil }
            return row
        } catch {
            AppLog.notice(AppLog.firestore, "public league lookup failed", metadata: [
                "groupId": trimmed,
                "error": AppLog.describe(error),
            ])
            return nil
        }
    }

    func joinGroup(
        inviteCode: String,
        userId: String,
        displayName: String,
        avatarColorHex: String,
        avatarImageURL: String? = nil
    ) async throws {
        let normalizedCode = InviteCodeRules.normalize(inviteCode)
        guard InviteCodeRules.isValidFormat(normalizedCode) else {
            throw GroupError.invalidInviteCodeFormat
        }

        let codeDoc = try await db.collection("inviteCodes").document(normalizedCode).getDocument()
        guard codeDoc.exists, let groupId = codeDoc.data()?["groupId"] as? String, !groupId.isEmpty else {
            throw GroupError.invalidInviteCode
        }

        let groupRef = db.collection("groups").document(groupId)
        // Group docs are members-only, so a permission error means "not in yet",
        // not a bad code. The code was already resolved via inviteCodes.
        if let existing = try await readableGroup(groupRef), existing.memberIds.contains(userId) {
            try await ensureOwnMemberDocument(
                groupRef: groupRef,
                userId: userId,
                displayName: displayName,
                avatarColorHex: avatarColorHex,
                avatarImageURL: avatarImageURL,
                role: existing.commissionerId == userId ? .commissioner : .member
            )
            adoptSelectedGroup(existing)
            await syncCurrentWeekFromESPN(groupId: existing.id)
            await reconcileSelectionWeekSnapshot(
                groupId: existing.id,
                rules: existing.rules,
                memberCount: existing.memberCount
            )
            return
        }

        // Ticket must be committed before the memberIds write. Rules read the
        // ticket with get(), which does not see other writes in the same batch.
        // If this build ships before the rules do, the ticket write is denied
        // and the previous memberIds update still works. After the rules deploy,
        // that update is denied unless the ticket was just accepted.
        let ticketRef = groupRef.collection("joinTickets").document(userId)
        let membershipUpdate: [String: Any] = [
            "memberIds": FieldValue.arrayUnion([userId]),
        ]
        var joined = false
        do {
            try await ticketRef.setData([
                "code": normalizedCode,
                "createdAt": FieldValue.serverTimestamp(),
            ])
            try await groupRef.updateData(membershipUpdate)
            joined = true
        } catch {
            if !Self.isPermissionDenied(error) { throw error }
        }
        if !joined {
            do {
                try await groupRef.updateData(membershipUpdate)
            } catch {
                throw joinFailure(from: error)
            }
        }

        await deleteJoinTicket(groupId: groupId, userId: userId)
        try await ensureOwnMemberDocument(
            groupRef: groupRef,
            userId: userId,
            displayName: displayName,
            avatarColorHex: avatarColorHex,
            avatarImageURL: avatarImageURL,
            role: .member
        )

        let doc = try await groupRef.getDocument(source: .server)
        guard var group = try? doc.data(as: PickemGroup.self) else {
            throw GroupError.invalidInviteCode
        }
        if !group.memberIds.contains(userId) {
            group.memberIds.append(userId)
        }
        adoptSelectedGroup(group)
        await syncCurrentWeekFromESPN(groupId: group.id)
        await reconcileSelectionWeekSnapshot(
            groupId: group.id,
            rules: group.rules,
            memberCount: group.memberCount
        )
    }

    /// Server-stamped create payload. Rules reject a client `joinedAt` and any
    /// season record other than 0–0, which is what scoring increments later.
    private func memberDocumentForCreate(_ member: GroupMember) throws -> [String: Any] {
        var payload = try Firestore.Encoder().encode(member)
        payload["joinedAt"] = FieldValue.serverTimestamp()
        return payload
    }

    private func readableGroup(_ ref: DocumentReference) async throws -> PickemGroup? {
        do {
            let doc = try await ref.getDocument(source: .server)
            guard doc.exists else { return nil }
            return try doc.data(as: PickemGroup.self)
        } catch {
            let ns = error as NSError
            if ns.domain == FirestoreErrorDomain,
               ns.code == FirestoreErrorCode.permissionDenied.rawValue {
                return nil
            }
            throw error
        }
    }

    private func ensureOwnMemberDocument(
        groupRef: DocumentReference,
        userId: String,
        displayName: String,
        avatarColorHex: String,
        avatarImageURL: String?,
        role: GroupMember.MemberRole
    ) async throws {
        let ref = groupRef.collection("members").document(userId)
        let snap = try await ref.getDocument(source: .server)
        if snap.exists { return }
        let member = GroupMember(
            id: userId,
            displayName: displayName,
            avatarColorHex: avatarColorHex,
            role: role,
            joinedAt: Date(),
            seasonWins: 0,
            seasonLosses: 0,
            avatarImageURL: avatarImageURL
        )
        try await ref.setData(try memberDocumentForCreate(member))
    }

    private func joinFailure(from error: Error) -> Error {
        if Self.isPermissionDenied(error) {
            return GroupError.invalidInviteCode
        }
        return error
    }

    private static func isPermissionDenied(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == FirestoreErrorDomain
            && ns.code == FirestoreErrorCode.permissionDenied.rawValue
    }

    private func deleteJoinTicket(groupId: String, userId: String) async {
        try? await db.collection("groups").document(groupId)
            .collection("joinTickets").document(userId)
            .delete()
    }

    /// Keeps league member rows in sync when a user changes their unique display name.
    func syncMemberDisplayName(userId: String, displayName: String) async {
        await syncMemberProfileFields(userId: userId, fields: ["displayName": displayName])
    }

    /// Mirrors profile photo onto every league membership doc.
    func syncMemberAvatarURL(userId: String, avatarImageURL: String?) async {
        let fields: [String: Any]
        if let avatarImageURL, !avatarImageURL.isEmpty {
            fields = ["avatarImageURL": avatarImageURL]
        } else {
            fields = ["avatarImageURL": FieldValue.delete()]
        }
        await syncMemberProfileFields(userId: userId, fields: fields)
    }

    func fetchMember(groupId: String, userId: String) async -> GroupMember? {
        do {
            let snap = try await db.group(groupId).members.document(userId).getDocument()
            return try snap.data(as: GroupMember.self)
        } catch {
            AppLog.error(AppLog.firestore, "member notification prefs fetch failed", error: error, metadata: [
                "group_id": groupId,
                "uid": AppEvents.shortUID(userId),
            ])
            return nil
        }
    }

    func updateNotificationPref(
        groupId: String,
        userId: String,
        category: NotificationPrefCategory,
        enabled: Bool
    ) async throws {
        var fields: [String: Any] = [category.firestoreField: enabled]
        if category == .chatMessages {
            fields[FirestoreField.chatMuted] = !enabled
        }
        try await db.group(groupId).members.document(userId).setData(fields, merge: true)
        if membersGroupId == groupId, let idx = members.firstIndex(where: { $0.id == userId }) {
            members[idx].set(category, enabled: enabled)
        }
    }

    private func syncMemberProfileFields(userId: String, fields: [String: Any]) async {
        for group in groups {
            let ref = db.collection("groups").document(group.id)
                .collection("members").document(userId)
            do {
                try await ref.updateData(fields)
                if let idx = members.firstIndex(where: { $0.id == userId }),
                   selectedGroup?.id == group.id {
                    if let name = fields["displayName"] as? String {
                        members[idx].displayName = name
                    }
                    if fields.keys.contains("avatarImageURL") {
                        members[idx].avatarImageURL = fields["avatarImageURL"] as? String
                    }
                }
            } catch {
                AppLog.error(AppLog.firestore, "member profile sync failed", error: error, metadata: [
                    "group_id": group.id,
                    "uid": AppEvents.shortUID(userId),
                ])
            }
        }
    }

    func leaveGroup(groupId: String, userId: String) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) else {
            throw GroupError.groupNotFound
        }
        guard group.memberIds.contains(userId) else { return }

        // Commissioners must transfer the role first (or delete if they are alone).
        if group.commissionerId == userId {
            if group.memberIds.count == 1 {
                try await deleteGroup(groupId: groupId)
                return
            }
            throw GroupError.cannotLeaveAsSoleCommissioner
        }

        try await removeMemberFromGroup(group: group, userId: userId)
    }

    /// Leaves or dissolves every league so account deletion can finish.
    /// Sole-member leagues are deleted; multi-member commissioner leagues auto-transfer first.
    func leaveAllGroupsForAccountDeletion(userId: String) async throws {
        let owned = groups.filter { $0.memberIds.contains(userId) }
        for group in owned {
            try await leaveGroupForAccountDeletion(groupId: group.id, userId: userId)
        }
    }

    private func leaveGroupForAccountDeletion(groupId: String, userId: String) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) else { return }
        guard group.memberIds.contains(userId) else { return }

        if group.commissionerId == userId {
            if group.memberIds.count == 1 {
                try await deleteGroup(groupId: groupId)
                return
            }
            guard let successor = group.memberIds.first(where: { $0 != userId }) else {
                try await deleteGroup(groupId: groupId)
                return
            }
            try await transferCommissioner(groupId: groupId, toUserId: successor)
        }

        guard let updated = groups.first(where: { $0.id == groupId }) else { return }
        try await removeMemberFromGroup(group: updated, userId: userId)
    }

    private func removeMemberFromGroup(group: PickemGroup, userId: String) async throws {
        let groupId = group.id
        let updatedIds = group.memberIds.filter { $0 != userId }
        var rosterUpdate: [String: Any] = ["memberIds": updatedIds]
        var groupAfterLeave = group
        groupAfterLeave.memberIds = updatedIds
        let nextCoordinators = LeagueRolePolicy.clearing(userId, group: groupAfterLeave)
        rosterUpdate.merge(Self.coordinatorFields(from: group.coordinators, to: nextCoordinators)) { _, new in new }
        await deleteJoinTicket(groupId: groupId, userId: userId)
        try await db.collection("groups").document(groupId).updateData(rosterUpdate)
        try await db.collection("groups").document(groupId)
            .collection("members").document(userId).delete()

        groups.removeAll { $0.id == groupId }
        if selectedGroup?.id == groupId {
            if let next = groups.first {
                adoptSelectedGroup(next)
                await syncCurrentWeekFromESPN(groupId: next.id)
            } else {
                selectedGroup = nil
                resetRosterForGroupChange()
                clearWeekObservationIfNeeded()
                seasonArchives = []
                careerRecords = []
            }
        }
        if group.isPublic {
            try? await db.collection("publicLeagues").document(groupId)
                .updateData(["memberCount": updatedIds.count])
        }
    }

    func deleteGroup(groupId: String) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) else {
            throw GroupError.groupNotFound
        }
        guard group.commissionerId == Auth.auth().currentUser?.uid else {
            throw GroupError.notCommissioner
        }

        let groupRef = db.collection("groups").document(groupId)
        let weeks = try await groupRef.collection("weeks").getDocuments()
        for week in weeks.documents {
            try await deleteWeekData(groupRef: groupRef, weekId: week.documentID)
        }
        let members = try await groupRef.collection("members").getDocuments()
        for member in members.documents {
            try await member.reference.delete()
        }
        let seasons = try await groupRef.collection("seasons").getDocuments()
        for season in seasons.documents {
            try await season.reference.delete()
        }
        let careers = try await groupRef.collection("career").getDocuments()
        for career in careers.documents {
            try await career.reference.delete()
        }
        try await groupRef.collection("standings").document("current").delete()
        try await db.collection("inviteCodes").document(group.inviteCode).delete()
        try? await db.collection("publicLeagues").document(groupId).delete()
        try await groupRef.delete()

        groups.removeAll { $0.id == groupId }
        if selectedGroup?.id == groupId {
            if let next = groups.first {
                adoptSelectedGroup(next)
                await syncCurrentWeekFromESPN(groupId: next.id)
            } else {
                selectedGroup = nil
                resetRosterForGroupChange()
                clearWeekObservationIfNeeded()
                seasonArchives = []
                careerRecords = []
            }
        }
    }

    /// Clears listeners and membership state on sign-out.
    func resetSession() {
        groupListener?.remove()
        groupListener = nil
        seasonsListener?.remove()
        careerListener?.remove()
        seasonsListener = nil
        careerListener = nil
        clearWeekObservationIfNeeded()
        groups = []
        selectedGroup = nil
        pendingGroupId = nil
        queuedDeepLink = nil
        deepLinkWeekHold = nil
        deepLinkWeekApplyInFlight = false
        seasonArchives = []
        careerRecords = []
        hasCompletedInitialGroupLoad = false
        errorMessage = nil
    }

    /// Transfers commissioner role to another member. Only one commissioner at a time.
    func transferCommissioner(groupId: String, toUserId: String) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) else {
            throw GroupError.groupNotFound
        }
        guard let currentUid = Auth.auth().currentUser?.uid,
              group.commissionerId == currentUid else {
            throw GroupError.notCommissioner
        }
        guard toUserId != group.commissionerId else { return }
        guard group.memberIds.contains(toUserId) else {
            throw GroupError.groupNotFound
        }

        let previousCommissionerId = group.commissionerId

        var ownershipUpdate: [String: Any] = ["commissionerId": toUserId]
        let nextCoordinators = LeagueRolePolicy.clearing(toUserId, group: group, commissionerId: toUserId)
        ownershipUpdate.merge(Self.coordinatorFields(from: group.coordinators, to: nextCoordinators)) { _, new in new }
        try await db.collection("groups").document(groupId).updateData(ownershipUpdate)
        try await db.collection("groups").document(groupId)
            .collection("members").document(toUserId)
            .updateData(["role": GroupMember.MemberRole.commissioner.rawValue])
        try await db.collection("groups").document(groupId)
            .collection("members").document(previousCommissionerId)
            .updateData(["role": GroupMember.MemberRole.member.rawValue])

        if var group = groups.first(where: { $0.id == groupId }) {
            group.commissionerId = toUserId
            group.coordinators = nextCoordinators.isEmpty ? nil : nextCoordinators
            if let idx = groups.firstIndex(where: { $0.id == groupId }) {
                groups[idx] = group
            }
            if selectedGroup?.id == groupId {
                selectedGroup = group
            }
        }
        if let idx = members.firstIndex(where: { $0.id == toUserId }) {
            members[idx].role = .commissioner
        }
        if let idx = members.firstIndex(where: { $0.id == previousCommissionerId }) {
            members[idx].role = .member
        }
    }

    func fetchPastWeeks(groupId: String, limit: Int = 16) async throws -> [WeekSummary] {
        let snapshot = try await db.collection("groups").document(groupId)
            .collection("weeks")
            .order(by: "weekNumber", descending: true)
            .limit(to: limit)
            .getDocuments()
        return snapshot.documents.compactMap { try? $0.data(as: WeekSummary.self) }
    }

    func loadPlayerSeasonStats(groupId: String, userId: String) async throws -> PlayerSeasonStats {
        let weeks = try await fetchPastWeeks(groupId: groupId, limit: 20)
        var weeklyRecords: [WeeklyRecord] = []
        var seasonWins = 0
        var seasonLosses = 0
        var bestWeek: WeeklyRecord?

        for week in weeks where week.status == .scored {
            let pickSnap = try await db.collection("groups").document(groupId)
                .collection("weeks").document(week.id)
                .collection("picks").document(userId).getDocument()
            let gamesSnap = try await db.collection("groups").document(groupId)
                .collection("weeks").document(week.id)
                .collection("games").getDocuments()
            let games = gamesSnap.documents.compactMap { doc in
                SlateGame.fromDocument(id: doc.documentID, data: doc.data())
            }
            let pick = try? pickSnap.data(as: UserPick.self)
            let pickMode = week.resolvedPickMode(
                leagueMode: (selectedGroup?.id == groupId ? selectedGroup : groups.first { $0.id == groupId })?.rules.pickMode ?? .ats
            )
            let scored = ScoringEngine.scorePicks(
                picks: pick?.picks ?? [:],
                games: games,
                confidenceGameId: pick?.confidenceGameId,
                pickMode: pickMode
            )
            let record = WeeklyRecord(week: week.weekNumber, wins: scored.wins, losses: scored.losses)
            weeklyRecords.append(record)
            seasonWins += scored.wins
            seasonLosses += scored.losses
            if bestWeek == nil || scored.wins > (bestWeek?.wins ?? 0) {
                bestWeek = record
            }
        }

        weeklyRecords.sort { $0.week < $1.week }
        let streak = computeStreak(from: weeklyRecords)

        let member = members.first(where: { $0.id == userId })
        return PlayerSeasonStats(
            id: userId,
            displayName: member?.displayName ?? "Player",
            weeklyRecords: weeklyRecords,
            seasonWins: member?.seasonWins ?? seasonWins,
            seasonLosses: member?.seasonLosses ?? seasonLosses,
            currentStreak: streak,
            bestWeekNumber: bestWeek?.week,
            bestWeekWins: bestWeek?.wins,
            bestWeekLosses: bestWeek?.losses
        )
    }

    private func computeStreak(from records: [WeeklyRecord]) -> Int {
        var streak = 0
        for record in records.reversed() {
            if record.wins > record.losses {
                streak += 1
            } else {
                break
            }
        }
        return streak
    }

    private func deleteWeekData(groupRef: DocumentReference, weekId: String) async throws {
        let weekRef = groupRef.collection("weeks").document(weekId)
        for sub in ["nominations", "games", "picks", "submissions"] {
            let snap = try await weekRef.collection(sub).getDocuments()
            for doc in snap.documents {
                try await doc.reference.delete()
            }
        }
        try await weekRef.delete()
    }

    /// Commissioner renames the league. Keeps local state and the public Discover index in sync.
    func renameGroup(groupId: String, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.count <= 40 else { throw GroupError.invalidGroupName }
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        guard group.commissionerId == Auth.auth().currentUser?.uid else {
            throw GroupError.notCommissioner
        }

        try await db.collection("groups").document(groupId).updateData(["name": trimmed])

        if var g = selectedGroup, g.id == groupId {
            g.name = trimmed
            selectedGroup = g
        }
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].name = trimmed
        }
        if group.isPublic {
            try? await db.collection("publicLeagues").document(groupId).updateData(["name": trimmed])
        }
    }

    /// Commissioner sets a custom invite code (the league "password"). Reserves the new code,
    /// points the group at it, and releases the old code so it can't be reused to join.
    @discardableResult
    func updateInviteCode(groupId: String, newCode rawCode: String) async throws -> String {
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        guard group.commissionerId == Auth.auth().currentUser?.uid else {
            throw GroupError.notCommissioner
        }

        let code = InviteCodeRules.normalize(rawCode)
        guard InviteCodeRules.isValidFormat(code) else {
            throw GroupError.invalidInviteCodeFormat
        }
        if code == group.inviteCode { return code }

        let existing = try await db.collection("inviteCodes").document(code).getDocument()
        if existing.exists { throw GroupError.inviteCodeTaken }

        let previousCode = group.inviteCode
        try await db.collection("inviteCodes").document(code).setData(["groupId": groupId])
        try await db.collection("groups").document(groupId).updateData(["inviteCode": code])
        try? await db.collection("inviteCodes").document(previousCode).delete()

        if var g = selectedGroup, g.id == groupId {
            g.inviteCode = code
            selectedGroup = g
        }
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].inviteCode = code
        }
        if group.isPublic {
            try? await db.collection("publicLeagues").document(groupId).updateData(["inviteCode": code])
        }
        return code
    }

    /// Rolls a fresh random invite code for the league.
    @discardableResult
    func regenerateInviteCode(groupId: String) async throws -> String {
        var code = generateInviteCode()
        for _ in 0..<5 {
            let existing = try await db.collection("inviteCodes").document(code).getDocument()
            if !existing.exists { break }
            code = generateInviteCode()
        }
        return try await updateInviteCode(groupId: groupId, newCode: code)
    }

    /// Commissioner removes another member from the league.
    func removeMember(groupId: String, userId: String) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        guard group.commissionerId == Auth.auth().currentUser?.uid else {
            throw GroupError.notCommissioner
        }
        guard userId != group.commissionerId else {
            throw GroupError.cannotRemoveCommissioner
        }
        guard group.memberIds.contains(userId) else { return }

        let updatedIds = group.memberIds.filter { $0 != userId }
        var rosterUpdate: [String: Any] = ["memberIds": updatedIds]
        var groupAfterRemoval = group
        groupAfterRemoval.memberIds = updatedIds
        let nextCoordinators = LeagueRolePolicy.clearing(userId, group: groupAfterRemoval)
        rosterUpdate.merge(Self.coordinatorFields(from: group.coordinators, to: nextCoordinators)) { _, new in new }
        await deleteJoinTicket(groupId: groupId, userId: userId)
        try await db.collection("groups").document(groupId).updateData(rosterUpdate)
        try await db.collection("groups").document(groupId)
            .collection("members").document(userId).delete()

        if var g = selectedGroup, g.id == groupId {
            g.memberIds = updatedIds
            g.coordinators = nextCoordinators.isEmpty ? nil : nextCoordinators
            selectedGroup = g
        }
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].memberIds = updatedIds
            groups[idx].coordinators = nextCoordinators.isEmpty ? nil : nextCoordinators
        }
        members.removeAll { $0.id == userId }
        if group.isPublic {
            try? await db.collection("publicLeagues").document(groupId)
                .updateData(["memberCount": updatedIds.count])
        }
    }

    func updateRules(groupId: String, rules: GroupRules) async throws {
        let previousRules = groups.first(where: { $0.id == groupId })?.rules
            ?? selectedGroup?.rules
        try await db.collection("groups").document(groupId).updateData([
            "rules": try Firestore.Encoder().encode(rules)
        ])
        selectedGroup?.rules = rules
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].rules = rules
        }

        // Keep an open selection-week snapshot aligned with the active either/or knob.
        await reconcileSelectionWeekSnapshot(
            groupId: groupId,
            rules: rules,
            memberCount: selectedGroup?.memberCount
        )
        await applyDefaultSelectionDeadlineAfterRulesSave(
            groupId: groupId,
            rules: rules,
            previousRules: previousRules
        )
    }

    /// When the default lock is newly enabled or changed, stamp every open selection week if empty.
    private func applyDefaultSelectionDeadlineAfterRulesSave(
        groupId: String,
        rules: GroupRules,
        previousRules: GroupRules?
    ) async {
        guard observedGroupId == groupId else { return }
        let changed = previousRules?.defaultSelectionLock != rules.defaultSelectionLock
        guard changed,
              let lock = rules.defaultSelectionLock,
              lock.enabled,
              rules.selectionMode == .member else { return }

        var candidates = availableWeeksGroupId == groupId ? availableWeeks : []
        if currentWeekGroupId == groupId,
           let current = currentWeek,
           !candidates.contains(where: { $0.id == current.id }) {
            candidates.append(current)
        }
        let targets = DefaultSelectionLockRulesSave.weeksToStamp(among: candidates, lock: lock, rules: rules)
        for target in targets {
            do {
                try await setDefaultSelectionDeadline(
                    groupId: groupId,
                    weekId: target.week.id,
                    deadline: target.deadline
                )
            } catch {
                AppLog.error(AppLog.firestore, "default selection deadline apply failed", error: error, metadata: [
                    "group_id": groupId,
                    "week_id": target.week.id,
                ])
            }
        }
    }

    private func setDefaultSelectionDeadline(groupId: String, weekId: String, deadline: Date) async throws {
        guard deadline > Date() else { return }
        let weekRef = db.week(groupId: groupId, weekId: weekId)
        let setAt = Date()
        let updates: [String: Any] = [
            "selectionDeadline": Timestamp(date: deadline),
            "selectionDeadlineSetAt": Timestamp(date: setAt),
            "selectionDeadlineSetBy": DefaultSelectionLockStamp.setBy,
        ]
        let stamped = try await db.runTransaction { transaction, errorPointer in
            do {
                let snap = try transaction.getDocument(weekRef)
                guard snap.exists, snap.data()?["selectionDeadline"] == nil else { return false as Any? }
                transaction.updateData(updates, forDocument: weekRef)
                return true as Any?
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        } as? Bool
        guard stamped == true else { return }
        updateDisplayedWeek(groupId: groupId, weekId: weekId) { week in
            SelectionDeadlineLocal.apply(
                deadline: deadline,
                setAt: setAt,
                setBy: DefaultSelectionLockStamp.setBy,
                to: &week
            )
        }
    }

    /// Commissioner or coordinator switch to rolling lock through the
    /// `setRollingLock` callable. The server checks the caller, sets
    /// `rules.pickDeadline`, and — when `applyToCurrentWeek` — moves that week
    /// to rolling in one transaction. Returns true when the week itself was switched.
    @discardableResult
    func switchToRollingLock(
        groupId: String,
        weekId: String?,
        applyToCurrentWeek: Bool
    ) async throws -> Bool {
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        try requireWeekOperator(group)
        var payload: [String: Any] = [
            "groupId": groupId,
            "applyToCurrentWeek": applyToCurrentWeek,
        ]
        if applyToCurrentWeek, let weekId {
            payload["weekId"] = weekId
        }
        let result = try await CloudFunctionsClient.call("setRollingLock", data: payload)

        if selectedGroup?.id == groupId {
            selectedGroup?.rules.pickDeadline = .rolling
        }
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].rules.pickDeadline = .rolling
        }
        let weekChanged: Bool? = result["weekChanged"] as? Bool
        return weekChanged ?? false
    }

    /// Switch the league back to first-kickoff lock. Takes effect when the next
    /// week opens. Coordinators can do this; the write touches only `rules.pickDeadline`.
    func switchToFirstKickoffLock(groupId: String) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        try requireWeekOperator(group)
        try await db.collection("groups").document(groupId).updateData([
            "rules.pickDeadline": DeadlinePolicy.firstKickoff.rawValue
        ])
        applyPickDeadlineLocally(groupId: groupId, pickDeadline: .firstKickoff)
    }

    private func applyPickDeadlineLocally(groupId: String, pickDeadline: DeadlinePolicy) {
        if var group = selectedGroup, group.id == groupId {
            group.rules.pickDeadline = pickDeadline
            selectedGroup = group
        }
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].rules.pickDeadline = pickDeadline
        }
    }

    /// Commissioner change of league type through the `setLeaguePickMode` callable.
    /// The server sets `rules.pickMode`, sets or pins the current week, pins old weeks,
    /// and clears overrides on later Selection weeks in one transaction.
    /// Returns true when the change includes the current week.
    @discardableResult
    func setLeaguePickMode(
        groupId: String,
        pickMode: PickMode,
        weekId: String?,
        applyToCurrentWeek: Bool
    ) async throws -> Bool {
        var payload: [String: Any] = [
            "groupId": groupId,
            "pickMode": pickMode.rawValue,
            "applyToCurrentWeek": applyToCurrentWeek,
        ]
        if let weekId {
            payload["weekId"] = weekId
        }
        let result: [String: Any] = try await CloudFunctionsClient.call("setLeaguePickMode", data: payload)

        if selectedGroup?.id == groupId {
            selectedGroup?.rules.pickMode = pickMode
        }
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].rules.pickMode = pickMode
        }
        let weekModes: [String: Any] = (result["weekModes"] as? [String: Any]) ?? [:]
        for (id, value) in weekModes {
            let mode: PickMode? = (value as? String).flatMap { PickMode(rawValue: $0) }
            applyPickModeLocally(groupId: groupId, weekId: id, pickMode: mode)
        }
        let applied: Bool? = result["currentWeekApplied"] as? Bool
        return applied ?? false
    }

    /// Member-mode weeks store a derived slate size (`members × Selections`). Rewrite it
    /// whenever membership or rules change so UI and nomination limits don't keep a
    /// stale smaller snapshot after a late joiner.
    ///
    /// - Parameter memberCount: Prefer the group doc just written (`memberIds.count`).
    ///   Falls back to `selectedGroup` / loaded `members` when omitted.
    func reconcileSelectionWeekSnapshot(
        groupId: String,
        rules: GroupRules,
        memberCount: Int? = nil
    ) async {
        // `currentWeek` is only this league's document while we are still observing it.
        // A shared week id must not push another league's slate size onto `groupId`.
        guard observedGroupId == groupId else { return }
        guard let week = currentWeek, week.status == .selection, !week.skipsSelection else { return }
        let count = max(
            memberCount
                ?? selectedGroup?.memberIds.count
                ?? members.count,
            1
        )
        let expected = rules.expectedSlateSize(memberCount: count)
        var takenUnique = 0
        if expected < week.slateSize {
            // Only pay for a taken-count read when we might shrink.
            takenUnique = await uniqueTakenGameCount(groupId: groupId, weekId: week.id)
        }
        let weekId = week.id
        let target = SelectionSlateReconcile.targetSlateSize(
            expected: expected,
            currentSlateSize: week.slateSize,
            takenUniqueGames: takenUnique
        )
        guard week.slateSize != target
            || week.selectionMode != rules.selectionMode
            || week.selectionsPerMember != rules.selectionsPerMember else { return }
        do {
            try await db.week(groupId: groupId, weekId: weekId).updateData([
                "slateSize": target,
                "selectionMode": rules.selectionMode.rawValue,
                "selectionsPerMember": rules.selectionsPerMember,
            ])
            updateDisplayedWeek(groupId: groupId, weekId: weekId) { displayed in
                displayed.slateSize = target
                displayed.selectionMode = rules.selectionMode
                displayed.selectionsPerMember = rules.selectionsPerMember
            }
        } catch {
            AppLog.error(AppLog.firestore, "selection slate size reconcile failed", error: error, metadata: [
                "group_id": groupId,
                "week_id": week.id,
            ])
        }
    }

    /// Unique espnEventIds across nominations and materialized games for a week.
    private func uniqueTakenGameCount(groupId: String, weekId: String) async -> Int {
        let weekRef = db.week(groupId: groupId, weekId: weekId)
        do {
            async let nomsSnap = weekRef.nominations.getDocuments(source: .server)
            async let gamesSnap = weekRef.games.getDocuments(source: .server)
            let (noms, games) = try await (nomsSnap, gamesSnap)
            var ids = Set(noms.documents.compactMap { doc -> String? in
                SlateGameDecoding.stringValue(doc.data()["espnEventId"])
            })
            for doc in games.documents {
                if let game = SlateGame.fromDocument(id: doc.documentID, data: doc.data()) {
                    ids.insert(game.espnEventId)
                }
            }
            return ids.count
        } catch {
            AppLog.notice(AppLog.firestore, "uniqueTakenGameCount failed", metadata: [
                "group_id": groupId,
                "week_id": weekId,
                "error": error.localizedDescription,
            ])
            // Fail closed for shrink: treat taken as current slateSize so we don't orphan.
            return currentWeek?.slateSize ?? 0
        }
    }

    func setPublic(groupId: String, isPublic: Bool) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        guard group.commissionerId == Auth.auth().currentUser?.uid else {
            throw GroupError.notCommissioner
        }

        try await db.collection("groups").document(groupId).updateData(["isPublic": isPublic])
        let indexRef = db.collection("publicLeagues").document(groupId)
        if isPublic {
            try await indexRef.setData([
                "groupId": groupId,
                "name": group.name,
                "inviteCode": group.inviteCode,
                "memberCount": group.memberCount,
                "updatedAt": FieldValue.serverTimestamp(),
            ])
        } else {
            try await indexRef.delete()
        }

        if var g = selectedGroup, g.id == groupId {
            g.isPublic = isPublic
            selectedGroup = g
        }
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].isPublic = isPublic
        }
    }

    func setCommissionerOnlyInvites(groupId: String, enabled: Bool) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        guard group.commissionerId == Auth.auth().currentUser?.uid else {
            throw GroupError.notCommissioner
        }

        try await db.collection("groups").document(groupId)
            .updateData(["commissionerOnlyInvites": enabled])

        if var g = selectedGroup, g.id == groupId {
            g.commissionerOnlyInvites = enabled
            selectedGroup = g
        }
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].commissionerOnlyInvites = enabled
        }
    }

    func lockSlateEarly(
        groupId: String,
        weekId: String,
        rules: GroupRules,
        games: [(id: String, kickoff: Date)]
    ) async throws {
        let updates = WeekTransition.lockEarlyUpdates(rules: rules, games: games)
        try await db.week(groupId: groupId, weekId: weekId).updateData(updates)
    }

    func resolveTieGroup(
        groupId: String,
        weekId: String,
        orderedUserIds: [String]
    ) async throws {
        let group = selectedGroup?.id == groupId
            ? selectedGroup
            : groups.first(where: { $0.id == groupId })
        guard let group else { throw GroupError.groupNotFound }
        try requireWeekOperator(group)
        guard Set(orderedUserIds).count >= 2 else { return }

        let currentOrder: [String]
        if observedGroupId == groupId, currentWeek?.id == weekId {
            currentOrder = currentWeek?.tieBreakOrder ?? []
        } else if availableWeeksGroupId == groupId,
                  let stored = availableWeeks.first(where: { $0.id == weekId })?.tieBreakOrder {
            currentOrder = stored
        } else {
            currentOrder = []
        }
        let updated = ScoringEngine.rankTieBreakGroup(orderedUserIds, in: currentOrder)

        try await db.week(groupId: groupId, weekId: weekId)
            .updateData([FirestoreField.tieBreakOrder: updated])
        applyTieBreakOrderLocally(groupId: groupId, weekId: weekId, order: updated)
    }

    private func applyTieBreakOrderLocally(groupId: String, weekId: String, order: [String]) {
        updateDisplayedWeek(groupId: groupId, weekId: weekId) { week in
            week.tieBreakOrder = order
        }
    }

    /// Archives the given season year, updates career totals, and resets current-season W–L.
    func closeSeason(groupId: String, seasonYear: Int) async throws {
        guard let group = groups.first(where: { $0.id == groupId })
                ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        guard group.commissionerId == Auth.auth().currentUser?.uid else {
            throw GroupError.notCommissioner
        }
        guard !seasonArchives.contains(where: { $0.seasonYear == seasonYear }) else {
            throw GroupError.seasonAlreadyClosed
        }

        isClosingSeason = true
        defer { isClosingSeason = false }

        let groupRef = db.collection("groups").document(groupId)
        let membersSnapshot = try await groupRef.collection("members").getDocuments()
        let currentMembers = membersSnapshot.documents.compactMap { try? $0.data(as: GroupMember.self) }
        guard !currentMembers.isEmpty else {
            throw GroupError.noMembersToArchive
        }

        let weeksSnapshot = try await groupRef.collection("weeks")
            .whereField("seasonYear", isEqualTo: seasonYear)
            .getDocuments()
        let weekCount = weeksSnapshot.documents.count

        let archive = SeasonCloseEngine.makeArchive(
            seasonYear: seasonYear,
            groupId: groupId,
            members: currentMembers,
            weekCount: weekCount
        )

        var careerUpdates: [(DocumentReference, CareerRecord)] = []
        for member in currentMembers {
            let finish = archive.finalStandings.first(where: { $0.id == member.id })?.rank
                ?? archive.finalStandings.count
            let wonTitle = archive.championUserId == member.id
            let careerRef = groupRef.collection("career").document(member.id)
            let existingSnap = try await careerRef.getDocument()
            let existing = try? existingSnap.data(as: CareerRecord.self)
            let updated = SeasonCloseEngine.updatedCareer(
                existing: existing,
                member: member,
                finish: finish,
                wonTitle: wonTitle
            )
            careerUpdates.append((careerRef, updated))
        }

        let batch = db.batch()
        let seasonRef = groupRef.collection("seasons").document(archive.id)
        try batch.setData(from: archive, forDocument: seasonRef)

        for (careerRef, updated) in careerUpdates {
            try batch.setData(from: updated, forDocument: careerRef)
        }

        for member in currentMembers {
            batch.updateData(
                ["seasonWins": 0, "seasonLosses": 0],
                forDocument: groupRef.collection("members").document(member.id)
            )
        }

        if var standings {
            standings.entries = standings.entries.map { entry in
                var copy = entry
                copy.seasonWins = 0
                copy.seasonLosses = 0
                copy.weeklyWins = 0
                copy.weeklyLosses = 0
                return copy
            }
            standings.updatedAt = Date()
            try batch.setData(from: standings, forDocument: groupRef.collection("standings").document("current"))
            self.standings = standings
        }

        try await batch.commit()

        members = currentMembers.map { member in
            var copy = member
            copy.seasonWins = 0
            copy.seasonLosses = 0
            return copy
        }
        careerRecords = careerUpdates.map(\.1)
        if seasonArchives.contains(where: { $0.id == archive.id }) == false {
            seasonArchives = ([archive] + seasonArchives).sorted { $0.seasonYear > $1.seasonYear }
        }
    }

    func careerRecord(for userId: String) -> CareerRecord? {
        careerRecords.first { $0.id == userId }
    }

    /// Fill missing member photo URLs from `users/{uid}` (and mirror onto the member doc).
    private func hydrateMemberAvatars(_ members: [GroupMember]) async -> [GroupMember] {
        var result = members
        for idx in result.indices {
            if let existing = result[idx].avatarImageURL, !existing.isEmpty { continue }
            let userId = result[idx].id
            do {
                let snap = try await db.collection("users").document(userId).getDocument()
                guard let url = snap.data()?["avatarImageURL"] as? String, !url.isEmpty else { continue }
                result[idx].avatarImageURL = url
                // Best-effort mirror so future loads skip the user doc read.
                if let groupId = selectedGroup?.id {
                    try? await db.collection("groups").document(groupId)
                        .collection("members").document(userId)
                        .updateData(["avatarImageURL": url])
                }
            } catch {
                continue
            }
        }
        return result
    }

    private func observeGroupDetails(groupId: String, weekId: String) {
        if observedGroupId == groupId, observedWeekId == weekId, weekListener != nil {
            return
        }

        weekListener?.remove()
        standingsListener?.remove()
        let groupChanged = observedGroupId != groupId
        if groupChanged {
            seasonsListener?.remove()
            careerListener?.remove()
            membersListener?.remove()
        }
        observedWeekId = weekId
        observedGroupId = groupId
        if groupChanged {
            observeDynasty(groupId: groupId)
            observeMembers(groupId: groupId)
        }

        weekListener = db.collection("groups").document(groupId)
            .collection("weeks").document(weekId)
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    // `remove()` does not cancel an already-queued MainActor hop.
                    guard self.observedWeekId == weekId, self.observedGroupId == groupId else { return }
                    if let error {
                        AppEvents.failure(.weekListenerError, error: error, metadata: [
                            "listener": "week",
                            "group_id": groupId,
                            "week_id": weekId,
                        ], recordNonFatal: false)
                        // Keep the last good week — clearing nil here is what made Home twitch.
                        return
                    }
                    guard let snapshot, snapshot.exists else { return }
                    do {
                        let week = try snapshot.data(as: WeekSummary.self)
                        guard WeekObservationSnapshotPolicy.shouldApply(
                            weekSelectionPinned: self.weekSelectionPinned,
                            currentWeekId: self.currentWeek?.id,
                            snapshotWeekId: week.id,
                            observedWeekId: weekId
                        ) else {
                            return
                        }
                        self.currentWeek = week
                        if week.status == .selection,
                           !week.skipsSelection,
                           let group = self.selectedGroup,
                           group.id == groupId {
                            let expected = group.rules.expectedSlateSize(
                                memberCount: max(group.memberCount, 1)
                            )
                            if week.slateSize != expected
                                || week.selectionMode != group.rules.selectionMode
                                || week.selectionsPerMember != group.rules.selectionsPerMember {
                                await self.reconcileSelectionWeekSnapshot(
                                    groupId: groupId,
                                    rules: group.rules,
                                    memberCount: group.memberCount
                                )
                            }
                        }
                    } catch {
                        AppLog.error(AppLog.firestore, "week decode failed", error: error, metadata: [
                            "group_id": groupId,
                            "week_id": weekId,
                        ])
                    }
                }
            }

        standingsListener = db.collection("groups").document(groupId)
            .collection("standings").document("current")
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    guard self.selectedGroup?.id == groupId, self.observedGroupId == groupId else { return }
                    if let error {
                        AppEvents.failure(.weekListenerError, error: error, metadata: [
                            "listener": "standings",
                            "group_id": groupId,
                        ], recordNonFatal: false)
                        return
                    }
                    guard let snapshot, snapshot.exists else {
                        self.standings = nil
                        return
                    }
                    let decoded = try? snapshot.data(as: GroupStandings.self)
                    if let decoded, !decoded.belongs(to: groupId) {
                        self.standings = nil
                        return
                    }
                    self.standings = decoded
                }
            }
    }

    private func observeMembers(groupId: String) {
        membersListener = db.collection("groups").document(groupId)
            .collection("members")
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    guard self.selectedGroup?.id == groupId, self.observedGroupId == groupId else { return }
                    if let error {
                        AppLog.error(AppLog.firestore, "members listener failed", error: error, metadata: [
                            "group_id": groupId,
                        ])
                        return
                    }
                    var loaded = snapshot?.documents.compactMap { try? $0.data(as: GroupMember.self) } ?? []
                    loaded = await self.hydrateMemberAvatars(loaded)
                    guard self.selectedGroup?.id == groupId, self.observedGroupId == groupId else { return }
                    let allowed = Set(
                        (self.groups.first(where: { $0.id == groupId }) ?? self.selectedGroup)?.memberIds ?? []
                    )
                    if !allowed.isEmpty {
                        loaded = loaded.filter { allowed.contains($0.id) }
                    }
                    self.members = loaded
                    self.membersGroupId = groupId
                }
            }
    }

    /// Standings and current week for another league. Does not change `selectedGroup`.
    func fetchStandings(groupId: String) async -> (standings: GroupStandings?, week: WeekSummary?, members: [GroupMember]) {
        let groupRef = db.collection("groups").document(groupId)

        var standings: GroupStandings?
        do {
            let snap = try await groupRef.collection("standings").document("current").getDocument()
            if snap.exists {
                let decoded = try? snap.data(as: GroupStandings.self)
                standings = decoded?.belongs(to: groupId) == true ? decoded : nil
            }
        } catch {
            AppLog.error(AppLog.firestore, "display standings fetch failed", error: error, metadata: [
                "group_id": groupId,
            ])
        }

        let rules = groups.first(where: { $0.id == groupId })?.rules ?? selectedGroup?.rules ?? .default
        let weekId: String
        if let cfbWeek {
            weekId = await resolvedWeekIdToObserve(groupId: groupId, espn: cfbWeek, rules: rules)
        } else {
            weekId = CFBWeekSync.fallbackWeekId()
        }

        var week: WeekSummary?
        do {
            let weekSnap = try await groupRef.collection("weeks").document(weekId).getDocument()
            if weekSnap.exists {
                week = try? weekSnap.data(as: WeekSummary.self)
            }
        } catch {
            AppLog.error(AppLog.firestore, "display week fetch failed", error: error, metadata: [
                "group_id": groupId,
                "week_id": weekId,
            ])
        }

        var members: [GroupMember] = []
        do {
            let membersSnapshot = try await groupRef.collection("members").getDocuments()
            members = membersSnapshot.documents.compactMap { try? $0.data(as: GroupMember.self) }
        } catch {
            AppLog.error(AppLog.firestore, "display members fetch failed", error: error, metadata: [
                "group_id": groupId,
            ])
        }

        return (standings, week, members)
    }

    /// One-shot server fetch for pull-to-refresh. Listeners stay attached.
    func refreshFromServer() async {
        guard let groupId = selectedGroup?.id else { return }
        let groupRef = db.collection("groups").document(groupId)
        do {
            let groupSnap = try await groupRef.getDocument(source: .server)
            applyRefreshedGroup(groupSnap)
        } catch {
            if UserFacingError.isServerSourceUnavailable(error) {
                AppLog.notice(AppLog.firestore, "group refreshFromServer server hop failed; falling back to cache", metadata: [
                    "group_id": groupId,
                ])
                do {
                    let groupSnap = try await groupRef.getDocument()
                    applyRefreshedGroup(groupSnap)
                    errorMessage = UserFacingError.refreshUnavailableMessage
                } catch {
                    UserFacingError.apply(error, to: &errorMessage)
                }
            } else {
                UserFacingError.apply(error, to: &errorMessage)
            }
        }

        if let info = try? await ESPNService.shared.currentWeek(forceRefresh: true) {
            cfbWeek = info
        }

        // Refresh the week on screen (pinned browse or active), not only ESPN current.
        let weekId = currentWeek?.id ?? observedWeekId
        if let weekId {
            let weekRef = db.collection("groups").document(groupId)
                .collection("weeks").document(weekId)
            do {
                let weekSnap = try await weekRef.getDocument(source: .server)
                applyRefreshedWeek(weekSnap)
            } catch {
                if UserFacingError.isServerSourceUnavailable(error) {
                    AppLog.notice(AppLog.firestore, "week refreshFromServer server hop failed; falling back to cache", metadata: [
                        "group_id": groupId,
                        "week_id": weekId,
                    ])
                    do {
                        let weekSnap = try await weekRef.getDocument()
                        applyRefreshedWeek(weekSnap)
                        errorMessage = UserFacingError.refreshUnavailableMessage
                    } catch {
                        UserFacingError.apply(error, to: &errorMessage)
                    }
                } else {
                    UserFacingError.apply(error, to: &errorMessage)
                }
            }

            do {
                let standingsSnap = try await db.collection("groups").document(groupId)
                    .collection("standings").document("current")
                    .getDocument(source: .server)
                if selectedGroup?.id == groupId {
                    if standingsSnap.exists {
                        let decoded = try? standingsSnap.data(as: GroupStandings.self)
                        standings = decoded?.belongs(to: groupId) == true ? decoded : nil
                    } else {
                        standings = nil
                    }
                }
            } catch {
                if UserFacingError.isServerSourceUnavailable(error) {
                    AppLog.notice(AppLog.firestore, "standings refresh server hop failed; falling back to cache", metadata: [
                        "group_id": groupId,
                    ])
                    do {
                        let standingsSnap = try await db.collection("groups").document(groupId)
                            .collection("standings").document("current")
                            .getDocument()
                        if selectedGroup?.id == groupId {
                            if standingsSnap.exists {
                                let decoded = try? standingsSnap.data(as: GroupStandings.self)
                                standings = decoded?.belongs(to: groupId) == true ? decoded : nil
                            } else {
                                standings = nil
                            }
                        }
                    } catch {
                        AppLog.error(AppLog.firestore, "standings refresh failed", error: error, metadata: [
                            "group_id": groupId,
                        ])
                    }
                } else {
                    AppLog.error(AppLog.firestore, "standings refresh failed", error: error, metadata: [
                        "group_id": groupId,
                    ])
                }
            }
        }

        do {
            let membersSnapshot = try await db.collection("groups").document(groupId)
                .collection("members")
                .getDocuments(source: .server)
            var loaded = membersSnapshot.documents.compactMap { try? $0.data(as: GroupMember.self) }
            loaded = await hydrateMemberAvatars(loaded)
            guard selectedGroup?.id == groupId else { return }
            let allowed = Set(selectedGroup?.memberIds ?? [])
            if !allowed.isEmpty {
                loaded = loaded.filter { allowed.contains($0.id) }
            }
            members = loaded
            membersGroupId = groupId
        } catch {
            if UserFacingError.isServerSourceUnavailable(error) {
                AppLog.notice(AppLog.firestore, "members refresh server hop failed; falling back to cache", metadata: [
                    "group_id": groupId,
                ])
                do {
                    let membersSnapshot = try await db.collection("groups").document(groupId)
                        .collection("members")
                        .getDocuments()
                    var loaded = membersSnapshot.documents.compactMap { try? $0.data(as: GroupMember.self) }
                    loaded = await hydrateMemberAvatars(loaded)
                    guard selectedGroup?.id == groupId else { return }
                    let allowed = Set(selectedGroup?.memberIds ?? [])
                    if !allowed.isEmpty {
                        loaded = loaded.filter { allowed.contains($0.id) }
                    }
                    members = loaded
                    membersGroupId = groupId
                } catch {
                    AppLog.error(AppLog.firestore, "members refresh failed", error: error, metadata: [
                        "group_id": groupId,
                    ])
                }
            } else {
                AppLog.error(AppLog.firestore, "members refresh failed", error: error, metadata: [
                    "group_id": groupId,
                ])
            }
        }

        await loadAvailableWeeks(groupId: groupId)
    }

    private func applyRefreshedGroup(_ groupSnap: DocumentSnapshot) {
        if let group = try? groupSnap.data(as: PickemGroup.self) {
            selectedGroup = group
            if let idx = groups.firstIndex(where: { $0.id == group.id }) {
                groups[idx] = group
            }
        }
    }

    private func applyRefreshedWeek(_ weekSnap: DocumentSnapshot) {
        guard weekSnap.exists, let week = try? weekSnap.data(as: WeekSummary.self) else { return }
        // Apply the displayed week's snapshot. Do not replace a pinned
        // browse with a different week id that raced in during the fetch.
        if currentWeek?.id == nil || currentWeek?.id == week.id {
            currentWeek = week
        }
    }

    private func adoptSelectedGroup(_ group: PickemGroup) {
        if selectedGroup?.id != group.id {
            resetRosterForGroupChange()
        }
        selectedGroup = group
    }

    /// Drop the previous league's roster immediately so standings/widgets cannot mix members.
    private func resetRosterForGroupChange() {
        members = []
        membersGroupId = nil
        standings = nil
        membersListener?.remove()
        membersListener = nil
        standingsListener?.remove()
        standingsListener = nil
    }

    private func trimMembersToSelectedRoster() {
        guard let group = selectedGroup, membersGroupId == group.id else { return }
        let allowed = Set(group.memberIds)
        guard !allowed.isEmpty else { return }
        let trimmed = members.filter { allowed.contains($0.id) }
        if trimmed.count != members.count {
            members = trimmed
        }
    }

    private func clearWeekObservationIfNeeded() {
        weekListener?.remove()
        standingsListener?.remove()
        membersListener?.remove()
        weekListener = nil
        standingsListener = nil
        membersListener = nil
        observedWeekId = nil
        observedGroupId = nil
        weekSelectionPinned = false
        currentWeek = nil
        availableWeeks = []
        availableWeeksGroupId = nil
        commissionerAvailableWeeks = []
        commissionerAvailableWeeksGroupId = nil
        commissionerAvailableWeeksLoadToken += 1
        seasonDateRangeByWeekId = [:]
        cfbWeek = nil
        standings = nil
        members = []
        membersGroupId = nil
    }

    private func observeDynasty(groupId: String) {
        seasonsListener = db.collection("groups").document(groupId)
            .collection("seasons")
            .order(by: "seasonYear", descending: true)
            .addSnapshotListener { [weak self] snapshot, _ in
                Task { @MainActor in
                    self?.seasonArchives = snapshot?.documents.compactMap {
                        try? $0.data(as: SeasonArchive.self)
                    } ?? []
                }
            }

        careerListener = db.collection("groups").document(groupId)
            .collection("career")
            .addSnapshotListener { [weak self] snapshot, _ in
                Task { @MainActor in
                    self?.careerRecords = snapshot?.documents.compactMap {
                        try? $0.data(as: CareerRecord.self)
                    } ?? []
                }
            }
    }

    private func backfillInviteCodeIndexes(for userId: String) async {
        for group in groups where group.commissionerId == userId {
            let ref = db.collection("inviteCodes").document(group.inviteCode)
            do {
                let doc = try await ref.getDocument()
                if !doc.exists {
                    try await ref.setData(["groupId": group.id])
                }
            } catch {
                // Non-fatal — join still works once indexed.
            }
        }
    }

    /// Commissioner appoints, replaces, or clears one coordinator seat.
    func setCoordinator(groupId: String, role: LeagueCoordinatorRole, userId: String?) async throws {
        guard let group = groups.first(where: { $0.id == groupId }) ?? selectedGroup,
              group.id == groupId else {
            throw GroupError.groupNotFound
        }
        guard group.commissionerId == Auth.auth().currentUser?.uid else {
            throw GroupError.notCommissioner
        }
        let next = try LeagueRolePolicy.assign(role, userId: userId, group: group)
        let fields = Self.coordinatorFields(from: group.coordinators, to: next)
        guard !fields.isEmpty else { return }
        try await db.collection("groups").document(groupId).updateData(fields)
        applyCoordinatorsLocally(groupId: groupId, coordinators: next.isEmpty ? nil : next)
    }

    private func requireWeekOperator(_ group: PickemGroup) throws {
        guard let uid = Auth.auth().currentUser?.uid else { throw GroupError.signInRequired }
        guard LeagueRolePolicy.role(of: uid, in: group).canOperateWeek else {
            throw GroupError.notWeekOperator
        }
    }

    private func applyCoordinatorsLocally(groupId: String, coordinators: LeagueCoordinators?) {
        if var group = selectedGroup, group.id == groupId {
            group.coordinators = coordinators
            selectedGroup = group
        }
        if let idx = groups.firstIndex(where: { $0.id == groupId }) {
            groups[idx].coordinators = coordinators
        }
    }

    private static func coordinatorFields(
        from current: LeagueCoordinators?,
        to next: LeagueCoordinators
    ) -> [String: Any] {
        switch LeagueRolePolicy.mapWrite(from: current, to: next) {
        case .unchanged:
            return [:]
        case .deleteField:
            return ["coordinators": FieldValue.delete()]
        case .replace(let oc, let dc):
            var map: [String: Any] = [:]
            if let oc { map["oc"] = oc }
            if let dc { map["dc"] = dc }
            return ["coordinators": map]
        }
    }

    private func generateInviteCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var result = ""
        var remaining = 6
        while remaining > 0 {
            let randoms: [UInt8] = (0..<16).map { _ in
                var random: UInt8 = 0
                _ = SecRandomCopyBytes(kSecRandomDefault, 1, &random)
                return random
            }
            randoms.forEach { random in
                if remaining == 0 { return }
                if random < chars.count {
                    result.append(chars[Int(random)])
                    remaining -= 1
                }
            }
        }
        return result
    }

    enum GroupError: LocalizedError {
        case invalidInviteCode
        case invalidInviteCodeFormat
        case inviteCodeTaken
        case invalidGroupName
        case cannotRemoveCommissioner
        case groupNotFound
        case notCommissioner
        case notWeekOperator
        case cannotLeaveAsSoleCommissioner
        case seasonAlreadyClosed
        case noMembersToArchive
        case signInRequired
        case weekPickModeLocked

        var errorDescription: String? {
            switch self {
            case .invalidInviteCode: return "Invalid invite code. Check with your commissioner."
            case .invalidInviteCodeFormat: return "Invite codes are 4–8 letters or numbers."
            case .inviteCodeTaken: return "That code is already in use. Try another."
            case .invalidGroupName: return "League names must be 2–40 characters."
            case .cannotRemoveCommissioner: return "You can't remove yourself as commissioner. Transfer the role or delete the league."
            case .groupNotFound: return "Group not found."
            case .notCommissioner: return "Only the commissioner can do that."
            case .notWeekOperator: return "Only the commissioner or a coordinator can do that."
            case .cannotLeaveAsSoleCommissioner: return "Transfer commissioner to someone else before leaving, or delete the league if you're the only member."
            case .seasonAlreadyClosed: return "That season is already archived."
            case .noMembersToArchive: return "No members to archive for this season."
            case .signInRequired: return "Sign in to continue."
            case .weekPickModeLocked: return "This week's scoring is locked. Switch a future week, or this week before any Pickem locks."
            }
        }
    }
}
