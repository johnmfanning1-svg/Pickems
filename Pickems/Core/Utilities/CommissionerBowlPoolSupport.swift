import Foundation

/// Commissioner Bowl Bonanza pool configuration — pure helpers for UI, save, and search.
enum CommissionerBowlPoolSupport {
    enum EditGate: Equatable {
        case editable
        case lockedNoBowlWeekYet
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
        guard settings.bowlPoolEnabled, settings.pool != nil else { return nil }
        let count = CFBBowlPlayoff.resolveBowlPool(settings: settings)?.nonPlayoffEventIds.count ?? 0
        let playoff = settings.pool?.playoffInclusion == .none ? "No CFP" : "CFP"
        return "\(count) bowls · \(playoff)"
    }

    static func resolveBowlAllWeek(in weeks: [WeekSummary], seasonYear: Int = 2026) -> WeekSummary? {
        let targetId = CFBBowlSeason.weekId(seasonYear: seasonYear, slot: .bowlAll)
        if let week = weeks.first(where: { $0.id == targetId }) { return week }
        return weeks.first { CFBBowlSeason.slot(for: $0) == .bowlAll }
    }

    static func editGate(
        weeks: [WeekSummary],
        slateGames: [SlateGame],
        anyMemberPickOnBowlWeek: Bool,
        now: Date = Date()
    ) -> EditGate {
        guard let bowlWeek = resolveBowlAllWeek(in: weeks) else { return .lockedNoBowlWeekYet }
        switch bowlWeek.status {
        case .locked, .scored:
            return .lockedWeekNotOpen
        case .selection, .picking:
            break
        }
        if anyMemberPickOnBowlWeek { return .lockedMemberPicksExist }
        if slateGames.contains(where: { SelectionKickoffGate.hasKickedOff($0, now: now) }) {
            return .lockedAfterFirstKickoff
        }
        return .editable
    }

    static func editLockFooter(_ gate: EditGate) -> String? {
        switch gate {
        case .editable, .lockedNoBowlWeekYet:
            return nil
        case .lockedMemberPicksExist:
            return "Someone has already picked in Bowl Bonanza — the pool can't change."
        case .lockedAfterFirstKickoff:
            return "The first kickoff has passed — the pool can't change."
        case .lockedWeekNotOpen:
            return "Bowl Bonanza has locked or scored — the pool can't change."
        }
    }
}