import Foundation

nonisolated enum PickBoardStatus: Equatable, Sendable {
    case none
    case pending
    case covering
    case trailing
    case won
    case lost
    case push

    var label: String {
        label(for: .ats)
    }

    func label(for pickMode: PickMode) -> String {
        switch self {
        case .none: return "No pick"
        case .pending: return "Pending"
        case .covering: return pickMode == .straightUp ? "Winning" : "Covering"
        case .trailing: return pickMode == .straightUp ? "Losing" : "Trailing"
        case .won: return "Won"
        case .lost: return "Lost"
        case .push: return "Push"
        }
    }
}

enum ScoringEngine {
    static func isPickCorrect(
        pickedTeamId: String,
        game: SlateGame,
        pickMode: PickMode = .ats
    ) -> Bool? {
        guard game.status == .final,
              let homeScore = game.homeScore,
              let awayScore = game.awayScore else {
            return nil
        }
        guard let coveredTeamId = game.coveredTeamId(
            homeScore: homeScore,
            awayScore: awayScore,
            pickMode: pickMode
        ) else {
            return nil
        }
        return pickedTeamId == coveredTeamId
    }

    /// Mid-week board cell: live covering/trailing vs final won/lost.
    static func pickBoardStatus(
        pickedTeamId: String?,
        game: SlateGame,
        homeScore: Int? = nil,
        awayScore: Int? = nil,
        status: SlateGame.GameStatus? = nil,
        pickMode: PickMode = .ats
    ) -> PickBoardStatus {
        guard let pickedTeamId, !pickedTeamId.isEmpty else { return .none }
        let resolvedStatus = status ?? game.status
        let home = homeScore ?? game.homeScore
        let away = awayScore ?? game.awayScore
        guard let home, let away else { return .pending }
        if resolvedStatus == .voided { return .none }
        guard resolvedStatus != .scheduled else { return .pending }
        let covered = game.coveredTeamId(homeScore: home, awayScore: away, pickMode: pickMode)
        if covered == nil {
            return resolvedStatus == .final ? .push : .pending
        }
        let isCovering = covered == pickedTeamId
        switch resolvedStatus {
        case .final:
            return isCovering ? .won : .lost
        case .inProgress:
            return isCovering ? .covering : .trailing
        case .scheduled:
            return .pending
        case .voided:
            return .none
        }
    }

    /// Score a member against the slate. Keep in sync with `firebase/functions/src/scoring.ts` `scorePicks`.
    /// A final slate game with no Pickem is an automatic loss (weight 1, even on a push
    /// or if it was marked as the confidence game).
    static func scorePicks(
        picks: [String: String],
        games: [SlateGame],
        confidenceGameId: String? = nil,
        submittedAt: Date? = nil,
        deadline: Date? = nil,
        latePenaltyWins: Int = 0,
        pickMode: PickMode = .ats
    ) -> (wins: Int, losses: Int, pushes: Int) {
        var wins = 0
        var losses = 0
        var pushes = 0

        for game in games {
            guard game.status != .voided else { continue }
            guard game.status == .final, game.homeScore != nil, game.awayScore != nil else { continue }
            guard let picked = pickedTeamId(picks: picks, gameId: game.id) else {
                losses += 1
                continue
            }
            let weight = (confidenceGameId == game.id) ? 2 : 1
            switch isPickCorrect(pickedTeamId: picked, game: game, pickMode: pickMode) {
            case .some(true): wins += weight
            case .some(false): losses += weight
            case .none: pushes += 1
            }
        }
        if latePenaltyWins > 0,
           let submittedAt,
           let deadline,
           submittedAt > deadline {
            wins = max(0, wins - latePenaltyWins)
        }
        return (wins, losses, pushes)
    }

    /// True when the user actually chose a team for this slate game.
    private static func pickedTeamId(picks: [String: String], gameId: String) -> String? {
        guard let picked = picks[gameId] else { return nil }
        let trimmed = picked.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func headToHeadPoints(
        userA: String,
        userB: String,
        picksByUser: [String: [String: String]],
        games: [SlateGame],
        pickMode: PickMode = .ats
    ) -> (a: Int, b: Int) {
        var aPoints = 0
        var bPoints = 0

        for game in games {
            guard let pickA = picksByUser[userA]?[game.id],
                  let pickB = picksByUser[userB]?[game.id],
                  pickA != pickB else { continue }

            switch isPickCorrect(pickedTeamId: pickA, game: game, pickMode: pickMode) {
            case .some(true): aPoints += 1
            case .some(false): break
            case .none: break
            }
            switch isPickCorrect(pickedTeamId: pickB, game: game, pickMode: pickMode) {
            case .some(true): bPoints += 1
            case .some(false): break
            case .none: break
            }
        }

        return (aPoints, bPoints)
    }

    static func headToHeadRecord(
        userId: String,
        opponents: [String],
        picksByUser: [String: [String: String]],
        games: [SlateGame],
        pickMode: PickMode = .ats
    ) -> Int {
        var wins = 0
        for opponent in opponents where opponent != userId {
            let h2h = headToHeadPoints(
                userA: userId,
                userB: opponent,
                picksByUser: picksByUser,
                games: games,
                pickMode: pickMode
            )
            if h2h.a > h2h.b { wins += 1 }
        }
        return wins
    }

    /// Weekly standings use this week's picks and slate. Season standings do not.
    /// Those games are one week. Feeding them in as head-to-head reorders a season
    /// tie that the January champion job breaks by join date, then name.
    static func rankingPicksAndGames(
        weekly: Bool,
        picks: [UserPick],
        games: [SlateGame]
    ) -> (picks: [UserPick], games: [SlateGame]) {
        guard weekly else { return ([], []) }
        return (picks, games)
    }

    /// The standings board `AppState.rankedStandings(weekly:)` shows. Season boards
    /// drop this week's picks and slate before ranking (see `rankingPicksAndGames`).
    static func boardStandings(
        entries: [StandingEntry],
        weekly: Bool,
        tieBreaker: TieBreakerPolicy,
        allPicks: [UserPick],
        games: [SlateGame],
        tieBreakOrder: [String] = [],
        pickMode: PickMode = .ats
    ) -> [StandingEntry] {
        let context = rankingPicksAndGames(weekly: weekly, picks: allPicks, games: games)
        return rankedStandings(
            entries: entries,
            weekly: weekly,
            tieBreaker: tieBreaker,
            allPicks: context.picks,
            games: context.games,
            tieBreakOrder: tieBreakOrder,
            pickMode: pickMode
        )
    }

    /// Rank by most wins outright, then the league's tie-breaker, then join date / name.
    /// Keep in sync with `firebase/functions/src/scoring.ts` `rankEntries`.
    /// Batting average is a display stat only — it must not change order.
    static func rankedStandings(
        entries: [StandingEntry],
        weekly: Bool,
        tieBreaker: TieBreakerPolicy,
        allPicks: [UserPick] = [],
        games: [SlateGame] = [],
        tieBreakOrder: [String] = [],
        pickMode: PickMode = .ats
    ) -> [StandingEntry] {
        let picksByUser = Dictionary(uniqueKeysWithValues: allPicks.map { ($0.userId, $0.picks) })
        let hasAnyWins = entries.contains { (weekly ? $0.weeklyWins : $0.seasonWins) > 0 }
        let order = weekly && tieBreaker == .commissionerOverride ? tieBreakOrder : []

        var sorted: [StandingEntry]
        if hasAnyWins {
            sorted = entries.sorted { lhs, rhs in
                compareEntries(
                    lhs,
                    rhs,
                    weekly: weekly,
                    tieBreaker: tieBreaker,
                    picksByUser: picksByUser,
                    games: games,
                    tieBreakOrder: order,
                    pickMode: pickMode
                )
            }

            if tieBreaker == .headToHead, !allPicks.isEmpty, !games.isEmpty {
                sorted = resolveHeadToHeadTieGroups(
                    sorted,
                    weekly: weekly,
                    picksByUser: picksByUser,
                    games: games,
                    pickMode: pickMode
                )
            }
        } else {
            // Interim ranking: no wins yet → join order, then display name.
            sorted = entries.sorted(by: compareJoinDateThenName)
        }

        var ranked: [StandingEntry] = []
        for (index, var entry) in sorted.enumerated() {
            entry.rank = index + 1
            if index > 0 {
                let prev = ranked[index - 1]
                if hasAnyWins {
                    entry.isTied = entriesAreTied(
                        entry,
                        prev,
                        weekly: weekly,
                        tieBreaker: tieBreaker,
                        picksByUser: picksByUser,
                        games: games,
                        tieBreakOrder: order,
                        pickMode: pickMode
                    )
                    if entry.isTied && tieBreaker == .commissionerOverride {
                        entry.rank = prev.rank
                    }
                } else {
                    // Distinct join dates produce distinct ranks; same join instant can tie.
                    entry.isTied = sameJoinInstant(entry, prev)
                    if entry.isTied {
                        entry.rank = prev.rank
                    }
                }
            } else {
                entry.isTied = false
            }
            ranked.append(entry)
        }
        return ranked
    }

    /// True when Commissioner Override can rank this week's remaining ties.
    static func canShowCommissionerTieBreak(
        week: WeekSummary?,
        games: [SlateGame],
        tieBreaker: TieBreakerPolicy
    ) -> Bool {
        guard tieBreaker == .commissionerOverride, let week else { return false }
        switch week.status {
        case .scored:
            return true
        case .selection:
            return false
        case .picking, .locked:
            guard !games.isEmpty else { return false }
            let active = games.filter { $0.status != .voided }
            return !active.isEmpty && active.allSatisfy { $0.status == .final }
        }
    }

    /// Remaining weekly groups that still share a rank (equal win total, unresolved).
    static func unresolvedWeeklyTieGroups(from ranked: [StandingEntry]) -> [[StandingEntry]] {
        let eligible = ranked.filter { $0.weeklyWins + $0.weeklyLosses > 0 }
        let grouped = Dictionary(grouping: eligible, by: \.rank)
        return grouped.keys.sorted().compactMap { rank -> [StandingEntry]? in
            let group = grouped[rank] ?? []
            guard group.count >= 2 else { return nil }
            return group
        }
    }

    /// Place `orderedUserIds` as a complete ranking among themselves, after any
    /// other groups already in `existing`. Earlier in the result ranks higher.
    static func rankTieBreakGroup(
        _ orderedUserIds: [String],
        in existing: [String]
    ) -> [String] {
        var ordered: [String] = []
        for id in orderedUserIds where !ordered.contains(id) {
            ordered.append(id)
        }
        guard ordered.count >= 2 else { return existing }
        let group = Set(ordered)
        var next = existing.filter { !group.contains($0) }
        next.append(contentsOf: ordered)
        return next
    }

    private static func compareEntries(
        _ lhs: StandingEntry,
        _ rhs: StandingEntry,
        weekly: Bool,
        tieBreaker: TieBreakerPolicy,
        picksByUser: [String: [String: String]],
        games: [SlateGame],
        tieBreakOrder: [String],
        pickMode: PickMode
    ) -> Bool {
        let lhsWins = weekly ? lhs.weeklyWins : lhs.seasonWins
        let rhsWins = weekly ? rhs.weeklyWins : rhs.seasonWins
        if lhsWins != rhsWins { return lhsWins > rhsWins }

        if tieBreaker == .commissionerOverride,
           let ordered = compareTieBreakOrder(lhs.id, rhs.id, order: tieBreakOrder) {
            return ordered
        }

        if tieBreaker == .headToHead, !picksByUser.isEmpty, !games.isEmpty {
            let h2h = headToHeadPoints(
                userA: lhs.id,
                userB: rhs.id,
                picksByUser: picksByUser,
                games: games,
                pickMode: pickMode
            )
            if h2h.a != h2h.b { return h2h.a > h2h.b }
        }

        return compareJoinDateThenName(lhs, rhs)
    }

    /// `true` if lhs ranks above rhs via override; `nil` if the list does not distinguish them.
    private static func compareTieBreakOrder(_ lhsId: String, _ rhsId: String, order: [String]) -> Bool? {
        let lhsIndex = order.firstIndex(of: lhsId)
        let rhsIndex = order.firstIndex(of: rhsId)
        switch (lhsIndex, rhsIndex) {
        case let (left?, right?) where left != right:
            return left < right
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        default:
            return nil
        }
    }

    /// Earlier join ranks higher; display name is the final stabilizer.
    private static func compareJoinDateThenName(_ lhs: StandingEntry, _ rhs: StandingEntry) -> Bool {
        let lhsDate = lhs.joinedAt ?? .distantFuture
        let rhsDate = rhs.joinedAt ?? .distantFuture
        if lhsDate != rhsDate { return lhsDate < rhsDate }
        return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
    }

    private static func sameJoinInstant(_ lhs: StandingEntry, _ rhs: StandingEntry) -> Bool {
        switch (lhs.joinedAt, rhs.joinedAt) {
        case let (l?, r?): return l == r
        case (nil, nil): return true
        default: return false
        }
    }

    private static func resolveHeadToHeadTieGroups(
        _ entries: [StandingEntry],
        weekly: Bool,
        picksByUser: [String: [String: String]],
        games: [SlateGame],
        pickMode: PickMode
    ) -> [StandingEntry] {
        var result: [StandingEntry] = []
        var index = 0

        while index < entries.count {
            var groupEnd = index + 1
            while groupEnd < entries.count,
                  samePrimaryRecord(entries[index], entries[groupEnd], weekly: weekly) {
                groupEnd += 1
            }

            let group = Array(entries[index..<groupEnd])
            if group.count > 1 {
                let opponentIds = group.map(\.id)
                let resolved = group.sorted { lhs, rhs in
                    let lhsRecord = headToHeadRecord(
                        userId: lhs.id,
                        opponents: opponentIds,
                        picksByUser: picksByUser,
                        games: games,
                        pickMode: pickMode
                    )
                    let rhsRecord = headToHeadRecord(
                        userId: rhs.id,
                        opponents: opponentIds,
                        picksByUser: picksByUser,
                        games: games,
                        pickMode: pickMode
                    )
                    if lhsRecord != rhsRecord { return lhsRecord > rhsRecord }
                    return compareJoinDateThenName(lhs, rhs)
                }
                result.append(contentsOf: resolved)
            } else {
                result.append(group[0])
            }

            index = groupEnd
        }

        return result
    }

    /// Rank is by most wins outright. Same win total is a tie, regardless of batting average.
    private static func samePrimaryRecord(_ lhs: StandingEntry, _ rhs: StandingEntry, weekly: Bool) -> Bool {
        if weekly {
            return lhs.weeklyWins == rhs.weeklyWins
        }
        return lhs.seasonWins == rhs.seasonWins
    }

    private static func entriesAreTied(
        _ lhs: StandingEntry,
        _ rhs: StandingEntry,
        weekly: Bool,
        tieBreaker: TieBreakerPolicy,
        picksByUser: [String: [String: String]],
        games: [SlateGame],
        tieBreakOrder: [String],
        pickMode: PickMode
    ) -> Bool {
        guard samePrimaryRecord(lhs, rhs, weekly: weekly) else { return false }

        if tieBreaker == .commissionerOverride {
            return compareTieBreakOrder(lhs.id, rhs.id, order: tieBreakOrder) == nil
        }

        if tieBreaker == .headToHead, !picksByUser.isEmpty, !games.isEmpty {
            let opponentIds = [lhs.id, rhs.id]
            let lhsRecord = headToHeadRecord(
                userId: lhs.id,
                opponents: opponentIds,
                picksByUser: picksByUser,
                games: games,
                pickMode: pickMode
            )
            let rhsRecord = headToHeadRecord(
                userId: rhs.id,
                opponents: opponentIds,
                picksByUser: picksByUser,
                games: games,
                pickMode: pickMode
            )
            return lhsRecord == rhsRecord
        }

        return true
    }

    /// True when unique nominations have hit the week's expected slate size.
    static func isSlateComplete(nominationCount: Int, slateSize: Int) -> Bool {
        nominationCount >= slateSize
    }

    /// Member-mode completion: every active member hit their quota, or unique noms filled the week target.
    static func isMemberNominationRoundComplete(
        nominationsByUser: [String: Int],
        memberIds: [String],
        selectionsPerMember: Int,
        uniqueNominationCount: Int,
        slateSize: Int,
        eligibleGameCount: Int? = nil,
        shortSlateCapEnabled: Bool = false
    ) -> Bool {
        if !shortSlateCapEnabled {
            if isSlateComplete(nominationCount: uniqueNominationCount, slateSize: slateSize) {
                return true
            }
            guard !memberIds.isEmpty, selectionsPerMember > 0 else { return false }
            return memberIds.allSatisfy { (nominationsByUser[$0] ?? 0) >= selectionsPerMember }
        }
        let capped = SelectionSlateReconcile.effectiveSlateSize(
            weekSlateSize: slateSize,
            expected: slateSize,
            eligibleGameCount: eligibleGameCount
        )
        let shortCap = ShortSlateCap.isShortSlateCapActive(
            configured: slateSize,
            eligibleGameCount: eligibleGameCount
        )
        if shortCap, isSlateComplete(nominationCount: uniqueNominationCount, slateSize: capped) {
            return true
        }
        guard !memberIds.isEmpty, selectionsPerMember > 0 else { return false }
        let scaled = ShortSlateCap.scaledSelectionsPerMember(
            selectionsPerMember: selectionsPerMember,
            cappedSlate: capped,
            memberCount: memberIds.count
        )
        return memberIds.allSatisfy { (nominationsByUser[$0] ?? 0) >= scaled }
    }

    static func canSubmitNomination(
        userNominationCount: Int,
        selectionsPerMember: Int,
        uniqueNominationCount: Int,
        slateSize: Int,
        selectionDeadline: Date?,
        now: Date = Date()
    ) -> Bool {
        if let selectionDeadline, now >= selectionDeadline { return false }
        return userNominationCount < selectionsPerMember && uniqueNominationCount < slateSize
    }

    static func isPastDeadline(deadline: Date?) -> Bool {
        PickDeadlineCalculator.isPast(deadline)
    }
}
