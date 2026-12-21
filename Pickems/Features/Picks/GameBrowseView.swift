import SwiftUI

enum GameBrowseFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case scheduled = "Upcoming"
    case live = "Live"
    case final = "Final"

    var id: String { rawValue }
}

struct GameBrowseView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themePalette) private var theme
    var replacingEventId: String? = nil
    var selectionLimitOverride: Int? = nil
    let onSave: ([ESPNGame]) async throws -> SelectionBrowseSaveResult

    @State private var searchText = ""
    @State private var filter: GameBrowseFilter = .all
    @State private var slateFilter: GameSlateFilter = .all
    @State private var loadedGames: [ESPNGame]
    @State private var loading: Bool
    @State private var loadError: String?
    @State private var selected: [ESPNGame] = []
    @State private var isSaving = false
    @State private var saveError: String?
    /// Refreshed on a short timer so a game that kicks off while this sheet is open greys out.
    @State private var now = Date()

    init(
        seedGames: [ESPNGame] = [],
        replacingEventId: String? = nil,
        selectionLimitOverride: Int? = nil,
        onSave: @escaping ([ESPNGame]) async throws -> SelectionBrowseSaveResult
    ) {
        self.replacingEventId = replacingEventId
        self.selectionLimitOverride = selectionLimitOverride
        self.onSave = onSave
        _loadedGames = State(initialValue: seedGames)
        _loading = State(initialValue: seedGames.isEmpty)
    }

    private var favoriteTeamId: String? {
        appState.authService.currentUser?.favoriteTeamId
    }

    private var board: [ESPNGame] { loadedGames }

    private var resolvedReplacingEventId: String? {
        if let replacingEventId { return replacingEventId }
        if case .replace(let nom) = appState.picksViewModel.selectionBrowseIntent {
            return nom.espnEventId
        }
        return nil
    }

    /// Remaining slots the caller may save. May be 0 when the league slate is full
    /// (do not floor to 1 — that offered a dead-end pick flow).
    private var selectionLimit: Int {
        max(selectionLimitOverride ?? appState.picksViewModel.gameBrowseSelectionLimit(appState: appState), 0)
    }

    private var hasSelectableSlots: Bool { selectionLimit > 0 }

    private var selectedEventIds: Set<String> {
        Set(selected.map(\.espnEventId))
    }

    private var nominatedEventIds: Set<String> {
        GameBrowseTakenIds.make(
            nominationEventIds: appState.pickService.nominations.map(\.espnEventId),
            slateEventIds: appState.pickService.slateGames.map(\.espnEventId),
            replacingEventId: resolvedReplacingEventId
        )
    }

    private var nominatorNamesByEventId: [String: String] {
        var names = Dictionary(
            appState.pickService.nominations.map { ($0.espnEventId, $0.submitterName) },
            uniquingKeysWith: { first, _ in first }
        )
        for game in appState.pickService.slateGames where names[game.espnEventId] == nil {
            names[game.espnEventId] = "the slate"
        }
        return names
    }

    private var filteredGames: [ESPNGame] {
        let base = board
            .filter { ShortSlateCap.isEligibleSelectionGame($0, now: now) }
            .filter { matchesSearch($0) }
            .filter { matchesFilter($0) }
            .filter { matchesSlateFilter($0) }
        return base.sorted { lhs, rhs in
            let lFav = isFavoriteGame(lhs)
            let rFav = isFavoriteGame(rhs)
            if lFav != rFav { return lFav && !rFav }
            if lhs.isTop25 != rhs.isTop25 { return lhs.isTop25 && !rhs.isTop25 }
            return lhs.kickoff < rhs.kickoff
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 14) {
                    filterBar
                    slateFilterBar
                    PickemsSearchField(text: $searchText, prompt: "Search teams")
                }
                .padding(.horizontal)
                .padding(.top, 12)
                .padding(.bottom, 8)

                if let fav = filteredGames.first(where: isFavoriteGame) {
                    HStack {
                        Image(systemName: "star.fill")
                            .foregroundStyle(theme.accent)
                        Text("Your team is on the board — \(fav.awayTeamAbbreviation) \(fav.matchupSeparator) \(fav.homeTeamAbbreviation)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PickemsColors.textSecondary)
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }

                List(filteredGames) { game in
                    browseRow(game)
                }
                .scrollContentBackground(.hidden)
                .contentMargins(.bottom, 88, for: .scrollContent)
                .overlay {
                    if loading, board.isEmpty {
                        ProgressView("Loading games…")
                            .tint(theme.accent)
                    } else if !hasSelectableSlots, resolvedReplacingEventId == nil {
                        ContentUnavailableView(
                            "Slate Full",
                            systemImage: "checkmark.circle",
                            description: Text("The league slate is full — no Selection slots left this week.")
                        )
                    } else if filteredGames.isEmpty {
                        ContentUnavailableView(
                            "No Games Found",
                            systemImage: "magnifyingglass",
                            description: Text(loadError ?? emptyMessage)
                        )
                    }
                }
            }
            .background(PickemsColors.background)
            .navigationTitle(navigationTitleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.accent)
                        .disabled(isSaving || selected.isEmpty || !hasSelectableSlots)
                }
            }
            .safeAreaInset(edge: .bottom) {
                saveFooter
            }
            .task { await refreshBoard() }
            .task { await trackKickoffClock() }
            .onChange(of: nominatedEventIds) { _, taken in
                selected.removeAll { taken.contains($0.espnEventId) }
            }
            .onChange(of: now) { _, instant in
                rejectDraftsThatKickedOff(at: instant)
            }
        }
        .interactiveDismissDisabled(loading || isSaving)
    }

    private func refreshBoard() async {
        loading = loadedGames.isEmpty
        do {
            let fetched: [ESPNGame]
            if let week = appState.groupService.currentWeek {
                fetched = try await ESPNService.shared.fetchScoreboard(for: week)
            } else {
                let weekInfo = try await ESPNService.shared.currentWeek()
                let app = CFBWeekCalendar.resolve(espn: weekInfo)
                fetched = try await ESPNService.shared.fetchScoreboard(
                    week: app.espnWeekNumber,
                    seasonType: weekInfo.seasonType
                ).matching(seasonYear: app.seasonYear, appWeekNumber: app.weekNumber)
            }
            loadedGames = fetched
            rejectDisruptedSelections(using: fetched)
            loadError = nil
        } catch is CancellationError {
            return
        } catch {
            if board.isEmpty {
                loadError = "Couldn't load this week's games. Close and try again."
            }
        }
        loading = false
    }

    private var saveFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let saveError {
                Text(saveError)
                    .font(.caption)
                    .foregroundStyle(PickemsColors.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(selectionCaption)
                .font(.caption.weight(.semibold))
                .foregroundStyle(PickemsColors.textSecondary)
            if loading && board.isEmpty {
                Text("Loading")
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
            } else {
                Text("\(filteredGames.count) of \(board.count) games")
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(PickemsColors.background)
    }

    private var navigationTitleText: String {
        if !hasSelectableSlots { return "Select Games" }
        return selectionLimit == 1 ? "Select Game" : "Select Games"
    }

    private var selectionCaption: String {
        if !hasSelectableSlots {
            return "The league slate is full — no Selection slots left this week."
        }
        if selectionLimit == 1 {
            return selected.isEmpty
                ? "Pick a game, then Save."
                : "1 game selected. Save to confirm."
        }
        return "\(selected.count) of \(selectionLimit) selected. Save when you're done."
    }

    private func browseRow(_ game: ESPNGame) -> some View {
        let nominated = nominatedEventIds.contains(game.espnEventId)
        return GameBrowsePickRow(
            game: game,
            isFavoriteHighlight: isFavoriteGame(game),
            isNominated: nominated,
            isDraftSelected: selectedEventIds.contains(game.espnEventId),
            isKickedOff: SelectionKickoffGate.hasKickedOff(game, now: now),
            isDisrupted: ScheduledGameEligibility.hasDisruptionLabel(game.statusLabel),
            nominatorName: nominatorNamesByEventId[game.espnEventId],
            hasSelectableSlots: hasSelectableSlots,
            isSaving: isSaving,
            onTap: { toggle(game, isNominated: nominated) }
        )
    }

    private func trackKickoffClock() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(nanoseconds: 5_000_000_000)
            } catch {
                return
            }
            now = Date()
        }
    }

    /// Drops draft picks ESPN has postponed, canceled, suspended, or delayed.
    @discardableResult
    private func rejectDisruptedSelections(using board: [ESPNGame]? = nil) -> Bool {
        let fresh = Dictionary(
            (board ?? loadedGames).map { ($0.espnEventId, $0) },
            uniquingKeysWith: { _, last in last }
        )
        let blocked = selected.filter { game in
            let label = fresh[game.espnEventId]?.statusLabel ?? game.statusLabel
            return ScheduledGameEligibility.hasDisruptionLabel(label)
        }
        guard !blocked.isEmpty else { return false }
        let ids = Set(blocked.map(\.espnEventId))
        selected.removeAll { ids.contains($0.espnEventId) }
        saveError = ScheduledGameEligibility.rejectionMessage(for: blocked)
        PickemsHaptics.warning()
        return true
    }

    /// Drops draft picks that kicked off while the sheet was open and explains why.
    private func rejectDraftsThatKickedOff(at instant: Date) {
        let kicked = selected.filter { SelectionKickoffGate.hasKickedOff($0, now: instant) }
        guard !kicked.isEmpty else { return }
        let ids = Set(kicked.map(\.espnEventId))
        selected.removeAll { ids.contains($0.espnEventId) }
        saveError = SelectionKickoffGate.rejectionMessage(
            matchups: kicked.map { SelectionKickoffGate.matchupLabel($0) }
        )
        PickemsHaptics.warning()
    }

    private func toggle(_ game: ESPNGame, isNominated: Bool) {
        guard hasSelectableSlots, !isNominated, !isSaving else { return }
        if let idx = selected.firstIndex(where: { $0.espnEventId == game.espnEventId }) {
            selected.remove(at: idx)
            PickemsHaptics.selection()
            return
        }
        if ScheduledGameEligibility.hasDisruptionLabel(game.statusLabel) {
            saveError = ScheduledGameEligibility.rejectionMessage(for: [game])
            PickemsHaptics.warning()
            return
        }
        let tappedAt = Date()
        if SelectionKickoffGate.hasKickedOff(game, now: tappedAt) {
            now = tappedAt
            saveError = SelectionKickoffGate.rejectionMessage(
                matchups: [SelectionKickoffGate.matchupLabel(game)]
            )
            PickemsHaptics.warning()
            return
        }
        if selected.count >= selectionLimit {
            PickemsHaptics.warning()
            saveError = selectionLimit == 1
                ? "You can only pick 1 game. Tap your selected game to change it."
                : "You can pick \(selectionLimit) games. Tap one to remove it, or Save."
            return
        }
        saveError = nil
        selected.append(game)
        PickemsHaptics.selection()
    }

    private func save() {
        guard !selected.isEmpty, !isSaving else { return }
        if rejectDisruptedSelections() { return }
        let savedAt = Date()
        if selected.contains(where: { SelectionKickoffGate.hasKickedOff($0, now: savedAt) }) {
            rejectDraftsThatKickedOff(at: savedAt)
            if now != savedAt { now = savedAt }
            return
        }
        saveError = nil
        isSaving = true
        let games = selected
        Task {
            defer { isSaving = false }
            do {
                let result = try await onSave(games)
                if result.collidedEventIds.isEmpty, result.savedCount > 0 {
                    PickemsHaptics.success()
                    dismiss()
                    return
                }
                let finishedIds = Set(result.savedEventIds + result.collidedEventIds)
                selected.removeAll { finishedIds.contains($0.espnEventId) }
                saveError = result.collisionMessage
                    ?? "Couldn't save those Selections. Try again."
                PickemsHaptics.warning()
            } catch {
                saveError = UserFacingError.message(for: error, context: .write)
                    ?? error.localizedDescription
                PickemsHaptics.warning()
            }
        }
    }

    private func isFavoriteGame(_ game: ESPNGame) -> Bool {
        guard let favoriteTeamId else { return false }
        return game.homeTeamId == favoriteTeamId || game.awayTeamId == favoriteTeamId
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(GameBrowseFilter.allCases) { option in
                    Button {
                        filter = option
                    } label: {
                        Text(option.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(filter == option ? theme.accent : PickemsColors.cardBackground)
                            .foregroundStyle(filter == option ? theme.onAccent : PickemsColors.textPrimary)
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var slateFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                slateChip("All", selected: slateFilter == .all) {
                    slateFilter = .all
                }
                slateChip("Top 25", selected: slateFilter == .top25) {
                    slateFilter = .top25
                }
                ForEach(ESPNConferenceCatalog.fbs) { conference in
                    slateChip(
                        conference.shortName,
                        selected: slateFilter == .conference(id: conference.id)
                    ) {
                        slateFilter = .conference(id: conference.id)
                    }
                }
            }
        }
    }

    private func slateChip(
        _ title: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(selected ? theme.accent : PickemsColors.cardBackground)
                .foregroundStyle(selected ? theme.onAccent : PickemsColors.textPrimary)
                .clipShape(Capsule())
        }
    }

    private var emptyMessage: String {
        if !searchText.isEmpty {
            return "No games match \"\(searchText)\"."
        }
        switch slateFilter {
        case .top25:
            return "No Top 25 games this week."
        case .conference(let id):
            let name = ESPNConferenceCatalog.conference(id: id)?.shortName ?? "conference"
            return "No \(name) games this week."
        case .all:
            break
        }
        switch filter {
        case .all: return "No games available this week."
        case .scheduled: return "No upcoming games."
        case .live: return "No games in progress right now."
        case .final: return "No completed games yet."
        }
    }

    private func matchesSearch(_ game: ESPNGame) -> Bool {
        guard !searchText.isEmpty else { return true }
        let query = searchText.lowercased()
        return game.homeTeamName.lowercased().contains(query)
            || game.awayTeamName.lowercased().contains(query)
            || game.homeTeamAbbreviation.lowercased().contains(query)
            || game.awayTeamAbbreviation.lowercased().contains(query)
    }

    private func matchesFilter(_ game: ESPNGame) -> Bool {
        switch filter {
        case .all: return true
        case .scheduled:
            return ScheduledGameEligibility.isUpcoming(status: game.status, statusLabel: game.statusLabel)
        case .live: return game.status == .inProgress
        case .final: return game.status == .final
        }
    }

    private func matchesSlateFilter(_ game: ESPNGame) -> Bool {
        switch slateFilter {
        case .all: return true
        case .top25: return game.isTop25
        case .conference(let id):
            return game.homeConferenceId == id || game.awayConferenceId == id
        }
    }
}

private struct GameBrowsePickRow: View {
    let game: ESPNGame
    let isFavoriteHighlight: Bool
    let isNominated: Bool
    let isDraftSelected: Bool
    let isKickedOff: Bool
    let isDisrupted: Bool
    let nominatorName: String?
    let hasSelectableSlots: Bool
    let isSaving: Bool
    let onTap: () -> Void

    private var isBlocked: Bool {
        isNominated || isKickedOff || isDisrupted || !hasSelectableSlots
    }

    var body: some View {
        Button(action: onTap) {
            GameBrowseRow(
                game: game,
                isFavoriteHighlight: isFavoriteHighlight,
                isNominated: isNominated,
                isDraftSelected: isDraftSelected,
                isKickedOff: isKickedOff,
                isDisrupted: isDisrupted,
                nominatorName: nominatorName
            )
        }
        .opacity(isBlocked ? 0.45 : 1)
        .disabled(isBlocked || isSaving)
        .allowsHitTesting(!isBlocked && !isSaving)
        .listRowBackground(PickemsColors.cardBackground)
    }
}

struct GameBrowseRow: View {
    let game: ESPNGame
    var isFavoriteHighlight: Bool = false
    var isNominated: Bool = false
    var isDraftSelected: Bool = false
    var isKickedOff: Bool = false
    var isDisrupted: Bool = false
    var nominatorName: String? = nil
    @Environment(\.themePalette) private var theme
    @Environment(\.colorScheme) private var hostAppearance

    var body: some View {
        if isNominated || isDisrupted || isKickedOff {
            inaccessibleRow
        } else {
            rowContent
                .accessibilityHint(
                    isDraftSelected
                        ? "Selected. Tap to remove."
                        : "Tap to select. Save when you're done."
                )
        }
    }

    private var inaccessibleRow: some View {
        rowContent
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(inaccessibleLabel)
            .accessibilityRemoveTraits(.isButton)
    }

    private var disruptionBadge: String {
        ESPNService.canonicalDisruptionLabel(game.statusLabel) ?? "Unavailable"
    }

    private var inaccessibleLabel: String {
        let matchup = "\(game.awayTeamAbbreviation) \(game.isNeutralSite ? "versus" : "at") \(game.homeTeamAbbreviation)"
        if isNominated {
            return "\(matchup), already selected by \(nominatorName ?? "another member")"
        }
        if isDisrupted {
            return "\(matchup), \(disruptionBadge)"
        }
        return "\(matchup), kicked off"
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            if isDraftSelected && !isKickedOff && !isDisrupted {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
            } else if isFavoriteHighlight {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(theme.accent)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    teamBadge(
                        abbr: game.awayTeamAbbreviation,
                        logo: game.awayTeamLogoURL,
                        rank: game.awayCuratedRank,
                        caption: "Away"
                    )

                    VStack(spacing: 2) {
                        Text(game.matchupSeparator)
                            .font(.caption)
                            .foregroundStyle(PickemsColors.textSecondary)
                    }

                    teamBadge(
                        abbr: game.homeTeamAbbreviation,
                        logo: game.homeTeamLogoURL,
                        rank: game.homeCuratedRank,
                        caption: "Home"
                    )
                }

                if isNominated, let nominatorName {
                    Text(nominatorName == "the slate"
                          ? "Already on the slate"
                          : "Selected by \(nominatorName)")
                        .font(.caption2)
                        .foregroundStyle(PickemsColors.textSecondary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                if let spread = game.spreadDisplayLabel {
                    Text(spread)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.accent)
                } else {
                    Text("No line")
                        .font(.caption2)
                        .foregroundStyle(PickemsColors.textSecondary)
                }

                if isNominated {
                    StatusBadge(text: "Taken", color: PickemsColors.textSecondary)
                } else if isDisrupted {
                    StatusBadge(text: disruptionBadge, color: PickemsColors.textSecondary)
                } else if isKickedOff {
                    StatusBadge(text: "Kicked off", color: PickemsColors.textSecondary)
                } else if isDraftSelected {
                    StatusBadge(text: "Selected", color: theme.accent)
                } else {
                    statusLabel
                }

                Text(game.kickoffMetaLine)
                    .font(.caption2)
                    .foregroundStyle(PickemsColors.textSecondary)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch game.status {
        case .scheduled:
            if let label = ESPNService.canonicalDisruptionLabel(game.statusLabel) {
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textSecondary)
            } else {
                Text("Scheduled")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textSecondary)
            }
        case .inProgress:
            HStack(spacing: 4) {
                Circle()
                    .fill(PickemsColors.warning)
                    .frame(width: 6, height: 6)
                if let away = game.awayScore, let home = game.homeScore {
                    Text("\(away)-\(home)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(PickemsColors.warning)
                } else {
                    Text("Live")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(PickemsColors.warning)
                }
            }
        case .voided:
            Text(SlateGame.GameStatus.voidedDisplayTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(
                    GamePickRowPresentation.voidedStatusLabelColor(
                        hostAppearance: hostAppearance,
                        onPlayoffGlass: false
                    )
                )
        case .final:
            if let away = game.awayScore, let home = game.homeScore {
                Text("Final \(away)-\(home)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textPrimary)
            } else {
                Text("Final")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textPrimary)
            }
        }
    }

    private func teamBadge(abbr: String, logo: String?, rank: Int?, caption: String) -> some View {
        VStack(spacing: 2) {
            TeamMark(logoURL: logo, abbreviation: abbr, rank: rank, size: 36)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(PickemsColors.textSecondary)
        }
        .frame(minWidth: 44)
    }
}
