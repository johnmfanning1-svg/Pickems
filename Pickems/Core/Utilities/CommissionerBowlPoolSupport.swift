import Foundation

/// Commissioner Bowl Bonanza pool configuration — pure helpers for UI, save, and search.
enum CommissionerBowlPoolSupport {
    static let allBowlsScopeLabel = "All bowls"
    static let chooseBowlsScopeLabel = "Choose bowls"
    static let teamsFilledLaterHint = "Teams filled in later."
    static let bowlExplainerPreviewButtonTitle = "Preview bowl explainer"
    /// Commissioner settings preview — must stay false so auto-present / reopen persistence is unchanged.
    static let bowlExplainerPreviewMarksSeenOnDismiss = false

    enum EditGate: Equatable {
        case editable
        case lockedNoBowlWeekYet
        case lockedBowlWeekNotObserved
        case lockedMemberPicksExist
        case lockedAfterFirstKickoff
        case lockedWeekNotOpen
    }

    struct CatalogRow: Equatable, Identifiable {
        var id: String { espnEventId }
        let espnEventId: String
        let title: String
        let matchup: String
        let kickoff: Date
        let teamsPending: Bool
    }

    /// Pool UI appears for Mode B bowl weeks (including bowl-season-only leagues).
    static func showsPoolConfiguration(settings: CFBBowlSeason.Settings, isBowlSeasonOnly: Bool) -> Bool {
        guard settings.isEnabled else { return false }
        if isBowlSeasonOnly { return true }
        return settings.mode == .modeB
    }

    static func catalogRows(
        games: [ESPNGame],
        playoffEventIds: Set<String>
    ) -> [CatalogRow] {
        games.compactMap { game in
            let info = CFBBowlPlayoff.playoffInfo(
                eventNote: game.competitionEventNote,
                espnEventId: game.espnEventId,
                playoffEventIds: playoffEventIds
            )
            guard !info.isPlayoff else { return nil }
            let title = info.eventNote ?? SelectionKickoffGate.matchupLabel(game)
            let pending = ShortSlateCap.teamsPendingFromSides(
                homeTeamId: game.homeTeamId,
                homeTeamName: game.homeTeamName,
                awayTeamId: game.awayTeamId,
                awayTeamName: game.awayTeamName
            )
            return CatalogRow(
                espnEventId: game.espnEventId,
                title: title,
                matchup: SelectionKickoffGate.matchupLabel(game),
                kickoff: game.kickoff,
                teamsPending: pending
            )
        }
        .sorted { $0.kickoff < $1.kickoff }
    }

    static func selectedEventIds(in pool: CFBBowlPlayoff.PoolRules?) -> Set<String> {
        Set(pool?.nonPlayoffEventIds ?? [])
    }

    static func toggleSelection(
        eventId: String,
        selected: Bool,
        pool: CFBBowlPlayoff.PoolRules?
    ) -> CFBBowlPlayoff.PoolRules {
        var rules = pool ?? CFBBowlPlayoff.PoolRules()
        var ids = rules.nonPlayoffEventIds
        if selected {
            if !ids.contains(eventId) { ids.append(eventId) }
        } else {
            ids.removeAll { $0 == eventId }
        }
        rules.nonPlayoffEventIds = CFBBowlPlayoff.normalizedNonPlayoffEventIds(ids)
        return rules
    }

    static func enablingCustomPool(from settings: CFBBowlSeason.Settings) -> CFBBowlSeason.Settings {
        var next = settings
        next.bowlPoolEnabled = true
        if next.pool == nil {
            next.pool = CFBBowlPlayoff.PoolRules(nonPlayoffEventIds: [], playoffInclusion: .all)
        }
        return next
    }

    static func disablingCustomPool(from settings: CFBBowlSeason.Settings) -> CFBBowlSeason.Settings {
        var next = settings
        next.bowlPoolEnabled = false
        next.pool = nil
        return next
    }

    /// Full `rules.bowlSeason` payload for Firestore — never use dotted partial writes for pool fields.
    static func bowlSeasonForRulesWrite(_ settings: CFBBowlSeason.Settings) -> CFBBowlSeason.Settings {
        var bowl = settings
        if bowl.bowlPoolEnabled {
            var pool = bowl.pool ?? CFBBowlPlayoff.PoolRules()
            pool.nonPlayoffEventIds = CFBBowlPlayoff.normalizedNonPlayoffEventIds(pool.nonPlayoffEventIds)
            bowl.pool = pool
        } else {
            bowl.pool = nil
        }
        return bowl
    }

    static func hubPoolFragment(settings: CFBBowlSeason.Settings) -> String? {
        guard let pool = CFBBowlPlayoff.resolveBowlPool(settings: settings) else { return nil }
        let playoff = pool.playoffInclusion == .none ? "No CFP" : "CFP"
        return "\(pool.nonPlayoffEventIds.count) bowls · \(playoff)"
    }

    static func inferredSeasonYear(
        in weeks: [WeekSummary],
        fallback: Int = CFBBowlSeason.canonicalSeasonYear()
    ) -> Int {
        resolveBowlAllWeek(in: weeks, seasonYear: fallback)?.seasonYear ?? fallback
    }

    static func resolveBowlAllWeek(
        in weeks: [WeekSummary],
        seasonYear: Int = CFBBowlSeason.canonicalSeasonYear()
    ) -> WeekSummary? {
        let targetId = CFBBowlSeason.weekId(seasonYear: seasonYear, slot: .bowlAll)
        if let week = weeks.first(where: { $0.id == targetId }) { return week }
        return weeks.first { CFBBowlSeason.slot(for: $0) == .bowlAll }
    }

    static func editGate(
        weeks: [WeekSummary],
        slateGames: [SlateGame],
        anyMemberPickOnBowlWeek: Bool,
        bowlWeekDataObserved: Bool,
        now: Date = Date(),
        seasonYear: Int = CFBBowlSeason.canonicalSeasonYear()
    ) -> EditGate {
        guard let bowlWeek = resolveBowlAllWeek(in: weeks, seasonYear: seasonYear) else {
            return .lockedNoBowlWeekYet
        }
        switch bowlWeek.status {
        case .locked, .scored:
            return .lockedWeekNotOpen
        case .selection, .picking:
            break
        }
        if !bowlWeekDataObserved {
            return .lockedBowlWeekNotObserved
        }
        if anyMemberPickOnBowlWeek { return .lockedMemberPicksExist }
        if slateGames.contains(where: { SelectionKickoffGate.hasKickedOff($0, now: now) }) {
            return .lockedAfterFirstKickoff
        }
        return .editable
    }

    /// Catalog row toggles follow pool editability only — TBD matchups stay selectable for `nonPlayoffEventIds`.
    static func catalogRowToggleDisabled(poolEditable: Bool) -> Bool {
        !poolEditable
    }

    static func catalogRowOpacity(teamsPending: Bool) -> Double {
        teamsPending ? 0.88 : 1
    }

    static func showsBowlExplainerPreviewButton(isCommissioner: Bool) -> Bool {
        isCommissioner
    }

    static var bowlExplainerPreviewRequest: CommissionerSheetRequest {
        .bowlSeasonExplainerPreview
    }

    /// Preview stacks on Commissioner Settings — the root `presentedSheet` must not change.
    static func appSheetAfterExplainerPreviewTap(from presentedSheet: AppSheet?) -> AppSheet? {
        presentedSheet
    }

    static func poolControlsEditable(editGate: EditGate, canEdit: Bool) -> Bool {
        guard canEdit else { return false }
        switch editGate {
        case .editable, .lockedNoBowlWeekYet:
            return true
        case .lockedBowlWeekNotObserved, .lockedMemberPicksExist,
             .lockedAfterFirstKickoff, .lockedWeekNotOpen:
            return false
        }
    }

    /// Reject saving a custom pool that would include no playable games.
    static func customPoolSaveError(settings: CFBBowlSeason.Settings) -> String? {
        guard settings.bowlPoolEnabled,
              let pool = CFBBowlPlayoff.resolveBowlPool(settings: settings) else { return nil }
        if pool.nonPlayoffEventIds.isEmpty, pool.playoffInclusion == .none {
            return "Choose at least one bowl or set Playoff games to All before saving."
        }
        return nil
    }

    static func editLockFooter(_ gate: EditGate) -> String? {
        switch gate {
        case .editable:
            return nil
        case .lockedNoBowlWeekYet:
            return "You can choose bowls and playoff options now. They apply once Bowl Bonanza appears on the schedule."
        case .lockedBowlWeekNotObserved:
            return "Open Bowl Bonanza to edit the pool."
        case .lockedMemberPicksExist:
            return "Someone has already picked in Bowl Bonanza — the pool can't change."
        case .lockedAfterFirstKickoff:
            return "The first kickoff has passed — the pool can't change."
        case .lockedWeekNotOpen:
            return "Bowl Bonanza has locked or scored — the pool can't change."
        }
    }
}