import Foundation

actor ESPNService {
    static let shared = ESPNService()

    private var scoreboardCache: [String: CachedScoreboard] = [:]
    private var weekCache: CFBWeekInfo?
    private var weekCacheTime: Date?
    private var seasonWeeksCache: (year: Int, weeks: [CFBSeasonWeek], fetchedAt: Date)?
    private var browseCacheTTL: TimeInterval { ScoreboardCachePolicy.browseTTL }

    private struct CachedScoreboard {
        let games: [ESPNGame]
        let fetchedAt: Date
    }

    /// Drops in-memory scoreboard and current-week caches so the next fetch hits the network.
    func invalidateScoreboardCache() {
        scoreboardCache.removeAll()
        weekCache = nil
        weekCacheTime = nil
    }

    func currentWeek(forceRefresh: Bool = false) async throws -> CFBWeekInfo {
        if ScoreboardCachePolicy.shouldReturnCached(
            forceRefresh: forceRefresh,
            fetchedAt: weekCacheTime,
            ttl: ScoreboardCachePolicy.browseTTL
        ), let weekCache {
            return weekCache
        }

        guard let url = Self.currentWeekURL() else {
            throw ESPNError.invalidURL
        }
        let data = try await fetchData(from: url, ignoreCache: forceRefresh)

        let decoded = try JSONDecoder().decode(ESPNScoreboardMetaResponse.self, from: data)
        let season = decoded.season?.year
            ?? CFBSeasonCalendar.seasonYear(containing: Date())
        let week = decoded.week?.number ?? 1
        let info = CFBWeekInfo(
            seasonYear: season,
            weekNumber: week,
            seasonType: decoded.season?.type ?? 2,
            label: "Season \(String(season)) | Week \(week)"
        )
        weekCache = info
        weekCacheTime = Date()
        CFBWeekSync.persistLastKnownWeek(info)
        cacheSeasonWeeks(year: season, from: decoded)
        return info
    }

    func seasonWeeks(year: Int) async -> [CFBSeasonWeek] {
        if let cached = seasonWeeksCache,
           cached.year == year,
           Date().timeIntervalSince(cached.fetchedAt) < browseCacheTTL {
            return cached.weeks
        }
        if weekCache == nil || weekCache?.seasonYear != year {
            _ = try? await currentWeek(forceRefresh: true)
        }
        if let cached = seasonWeeksCache, cached.year == year {
            return cached.weeks
        }
        return CFBWeekCalendar.fallbackSeasonWeeks(seasonYear: year)
    }

    private func cacheSeasonWeeks(year: Int, from decoded: ESPNScoreboardMetaResponse) {
        let calendarBlocks = decoded.leagues?.flatMap { $0.calendar ?? [] } ?? []
        let regular = calendarBlocks.first(where: {
            $0.value == "2" || ($0.label ?? "").localizedCaseInsensitiveContains("regular")
        })
        let espnWeeks = (regular?.entries ?? []).compactMap { entry -> ESPNCalendarWeek? in
            guard let number = Int(entry.value ?? "") else { return nil }
            return ESPNCalendarWeek(espnWeekNumber: number, detail: entry.detail ?? "Week \(number)")
        }
        let weeks: [CFBSeasonWeek]
        if espnWeeks.isEmpty {
            weeks = CFBWeekCalendar.fallbackSeasonWeeks(seasonYear: year)
        } else {
            weeks = CFBWeekCalendar.appSeasonWeeks(seasonYear: year, espnWeeks: espnWeeks)
        }
        seasonWeeksCache = (year, weeks, Date())
    }

    func fetchScoreboard(
        week: Int,
        seasonType: Int = 2,
        live: Bool = false,
        forceRefresh: Bool = false
    ) async throws -> [ESPNGame] {
        let cacheKey = ScoreboardCachePolicy.key(week: week, seasonType: seasonType, live: live)
        let ttl = live ? ScoreboardCachePolicy.liveTTL : ScoreboardCachePolicy.browseTTL

        if let cached = scoreboardCache[cacheKey],
           ScoreboardCachePolicy.shouldReturnCached(
            forceRefresh: forceRefresh,
            fetchedAt: cached.fetchedAt,
            ttl: ttl
           ) {
            return cached.games
        }

        guard let url = Self.scoreboardURL(week: week, seasonType: seasonType) else {
            throw ESPNError.invalidURL
        }
        let data = try await fetchData(from: url, ignoreCache: forceRefresh)

        let decoded = try JSONDecoder().decode(ESPNScoreboardResponse.self, from: data)
        let games = (decoded.events ?? []).compactMap { parseEvent($0) }
        scoreboardCache[cacheKey] = CachedScoreboard(games: games, fetchedAt: Date())
        return games
    }

    func fetchScoreboard(
        for week: WeekSummary,
        seasonType: Int? = nil,
        live: Bool = false,
        forceRefresh: Bool = false
    ) async throws -> [ESPNGame] {
        let resolvedType = seasonType ?? week.resolvedSeasonType
        let games = try await fetchScoreboard(
            week: week.espnScoreboardWeek,
            seasonType: resolvedType,
            live: live,
            forceRefresh: forceRefresh
        )
        if CFBBowlSeason.isBowlWeek(week), let slot = CFBBowlSeason.slot(for: week) {
            let now = Date()
            switch slot {
            case .bowlAll:
                let fromWeekOne = try await fetchScoreboard(
                    week: CFBBowlSeason.Slot.bowl1.espnWeekNumber,
                    seasonType: resolvedType,
                    live: live,
                    forceRefresh: forceRefresh
                )
                let from999 = try await fetchScoreboard(
                    week: CFBBowlSeason.Slot.bowl2.espnWeekNumber,
                    seasonType: resolvedType,
                    live: live,
                    forceRefresh: forceRefresh
                )
                let combined = (fromWeekOne + from999).filter {
                    CFBBowlSeason.catalogEligible(
                        game: $0,
                        week: week,
                        fromEspnPostseasonWeek: CFBBowlSeason.Slot.bowl1.espnWeekNumber,
                        now: now
                    ) || CFBBowlSeason.catalogEligible(
                        game: $0,
                        week: week,
                        fromEspnPostseasonWeek: CFBBowlSeason.Slot.bowl2.espnWeekNumber,
                        now: now
                    )
                }
                var seen = Set<String>()
                return combined.filter { seen.insert($0.espnEventId).inserted }
            case .bowl1:
                return games.filter {
                    CFBBowlSeason.catalogEligible(
                        game: $0,
                        week: week,
                        fromEspnPostseasonWeek: slot.espnWeekNumber,
                        now: now
                    )
                }
            case .bowl2:
                let fromLateWeekOne = try await fetchScoreboard(
                    week: CFBBowlSeason.Slot.bowl1.espnWeekNumber,
                    seasonType: resolvedType,
                    live: live,
                    forceRefresh: forceRefresh
                )
                let lateWeekOne = fromLateWeekOne.filter {
                    CFBBowlSeason.catalogEligible(
                        game: $0,
                        week: week,
                        fromEspnPostseasonWeek: CFBBowlSeason.Slot.bowl1.espnWeekNumber,
                        now: now
                    )
                }
                let from999 = games.filter {
                    CFBBowlSeason.catalogEligible(
                        game: $0,
                        week: week,
                        fromEspnPostseasonWeek: slot.espnWeekNumber,
                        now: now
                    )
                }
                var seen = Set<String>()
                return (lateWeekOne + from999).filter { seen.insert($0.espnEventId).inserted }
            }
        }
        return games.matching(seasonYear: week.seasonYear, appWeekNumber: week.weekNumber)
    }

    func fetchGame(eventId: String) async throws -> ESPNGame? {
        let weekInfo = try? await currentWeek()
        let games = try await fetchScoreboard(
            week: weekInfo?.weekNumber ?? 1,
            seasonType: weekInfo?.seasonType ?? 2,
            live: true
        )
        if let match = games.first(where: { $0.espnEventId == eventId }) {
            return match
        }

        var components = URLComponents(string: Self.scoreboardBaseURL)!
        components.queryItems = [URLQueryItem(name: "event", value: eventId)]
        guard let url = components.url else { throw ESPNError.invalidURL }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw ESPNError.requestFailed
        }
        let decoded = try JSONDecoder().decode(ESPNScoreboardResponse.self, from: data)
        return decoded.events?.first.flatMap { parseEvent($0) }
    }

    func liveGameCards(
        week: Int,
        seasonType: Int = 2,
        slateEventIds: Set<String> = [],
        userPicks: [String: String] = [:],
        slateGames: [SlateGame] = [],
        forceRefresh: Bool = false,
        pickMode: PickMode = .ats
    ) async throws -> [ESPNLiveGameCard] {
        let espnGames = try await fetchScoreboard(
            week: week,
            seasonType: seasonType,
            live: true,
            forceRefresh: forceRefresh
        )
        return try await liveGameCards(
            espnGames: espnGames,
            week: nil,
            slateEventIds: slateEventIds,
            userPicks: userPicks,
            slateGames: slateGames,
            pickMode: pickMode
        )
    }

    private func liveGameCards(
        espnGames: [ESPNGame],
        week: WeekSummary?,
        slateEventIds: Set<String>,
        userPicks: [String: String],
        slateGames: [SlateGame],
        pickMode: PickMode
    ) async throws -> [ESPNLiveGameCard] {
        let slateByEventId = Dictionary(slateGames.map { ($0.espnEventId, $0) }, uniquingKeysWith: { _, last in last })
        let slateIds = slateEventIds.union(Set(slateGames.map(\.espnEventId)))

        var cards = espnGames.map { game in
            let slateGame = slateByEventId[game.espnEventId]
            let isSlate = slateIds.contains(game.espnEventId) || slateGame != nil
            let slateScores: (home: Int?, away: Int?) = {
                guard let slateGame else { return (game.homeScore, game.awayScore) }
                return Self.scoresForSlateTeams(
                    teamScoreById: game.teamScoreById,
                    slateHomeTeamId: slateGame.homeTeamId,
                    slateAwayTeamId: slateGame.awayTeamId,
                    fallbackHome: game.homeScore,
                    fallbackAway: game.awayScore
                )
            }()
            let pickedTeamId = Self.resolvedPickedTeamId(
                espnEventId: game.espnEventId,
                espnGameId: game.id,
                slateGame: slateGame,
                userPicks: userPicks
            )
            let pickAbbr: String? = {
                guard let pickedTeamId else { return nil }
                if pickedTeamId == game.homeTeamId { return game.homeTeamAbbreviation }
                if pickedTeamId == game.awayTeamId { return game.awayTeamAbbreviation }
                if let slateGame {
                    if pickedTeamId == slateGame.homeTeamId { return slateGame.homeTeamAbbreviation }
                    if pickedTeamId == slateGame.awayTeamId { return slateGame.awayTeamAbbreviation }
                }
                return nil
            }()
            let result = pickOutcome(
                game: game,
                slateGame: slateGame,
                pickedTeamId: pickedTeamId,
                pickMode: pickMode
            )
            let hideSpread = isSlate && !pickMode.showsSpreads

            let displayAwayTeamId = slateGame?.awayTeamId ?? game.awayTeamId
            let displayAwayTeamName = slateGame?.awayTeamName ?? game.awayTeamName
            let displayAwayTeamAbbreviation = slateGame?.awayTeamAbbreviation ?? game.awayTeamAbbreviation
            let displayAwayTeamLogoURL = slateGame?.awayTeamLogoURL ?? game.awayTeamLogoURL
            let displayHomeTeamId = slateGame?.homeTeamId ?? game.homeTeamId
            let displayHomeTeamName = slateGame?.homeTeamName ?? game.homeTeamName
            let displayHomeTeamAbbreviation = slateGame?.homeTeamAbbreviation ?? game.homeTeamAbbreviation
            let displayHomeTeamLogoURL = slateGame?.homeTeamLogoURL ?? game.homeTeamLogoURL

            return ESPNLiveGameCard(
                id: game.espnEventId,
                espnEventId: game.espnEventId,
                awayTeamId: displayAwayTeamId,
                awayTeamName: displayAwayTeamName,
                awayTeamAbbreviation: displayAwayTeamAbbreviation,
                awayTeamLogoURL: displayAwayTeamLogoURL,
                homeTeamId: displayHomeTeamId,
                homeTeamName: displayHomeTeamName,
                homeTeamAbbreviation: displayHomeTeamAbbreviation,
                homeTeamLogoURL: displayHomeTeamLogoURL,
                awayScore: slateScores.away,
                homeScore: slateScores.home,
                spreadLabel: hideSpread ? nil : Self.resolvedSpreadLabel(espnGame: game, slateGame: slateGame),
                status: game.status,
                statusDetail: statusDetail(
                    for: game,
                    homeScore: slateScores.home,
                    awayScore: slateScores.away
                ),
                kickoff: game.kickoff,
                isSlateGame: isSlate,
                homeCuratedRank: TeamRankLookup.rankIfEligible(
                    teamId: displayHomeTeamId,
                    teamName: displayHomeTeamName,
                    curatedRank: game.homeCuratedRank
                ),
                awayCuratedRank: TeamRankLookup.rankIfEligible(
                    teamId: displayAwayTeamId,
                    teamName: displayAwayTeamName,
                    curatedRank: game.awayCuratedRank
                ),
                homeConferenceId: game.homeConferenceId,
                awayConferenceId: game.awayConferenceId,
                broadcastLabel: game.broadcastLabel,
                isNeutralSite: game.isNeutralSite,
                userPickTeamAbbreviation: pickAbbr,
                pickResult: result,
                liveSpreadLabel: hideSpread ? nil : Self.liveSpreadLabel(espnGame: game, isSlateGame: isSlate),
                awayRecord: game.awayRecord,
                homeRecord: game.homeRecord,
                statusLabel: game.statusLabel,
                competitionEventNote: game.competitionEventNote
                    ?? slateGame?.eventNote
            )
        }

        let ranks = TeamRankLookup(games: espnGames)

        // Slate games missing from this ESPN week still belong on Group / My Picks.
        let presentIds = Set(cards.map(\.espnEventId))
        for slate in slateGames where !presentIds.contains(slate.espnEventId) {
            cards.append(Self.card(from: slate, userPicks: userPicks, ranks: ranks, pickMode: pickMode))
        }

        let filtered: [ESPNLiveGameCard]
        if let week, !CFBBowlSeason.isBowlWeek(week) {
            filtered = cards.matching(seasonYear: week.seasonYear, appWeekNumber: week.weekNumber)
        } else {
            filtered = cards
        }
        return filtered.sorted { $0.kickoff < $1.kickoff }
    }

    func liveGameCards(
        for week: WeekSummary,
        slateEventIds: Set<String> = [],
        userPicks: [String: String] = [:],
        slateGames: [SlateGame] = [],
        forceRefresh: Bool = false,
        pickMode: PickMode = .ats
    ) async throws -> [ESPNLiveGameCard] {
        let espnGames = try await fetchScoreboard(for: week, live: true, forceRefresh: forceRefresh)
        return try await liveGameCards(
            espnGames: espnGames,
            week: week,
            slateEventIds: slateEventIds,
            userPicks: userPicks,
            slateGames: slateGames,
            pickMode: pickMode
        )
    }

    /// Picks are stored under `SlateGame.id`, which is usually the ESPN event id but
    /// may be a Firestore document id on older weeks.
    nonisolated static func resolvedPickedTeamId(
        espnEventId: String,
        espnGameId: String,
        slateGame: SlateGame?,
        userPicks: [String: String]
    ) -> String? {
        if let team = userPicks[espnEventId], !team.isEmpty { return team }
        if espnGameId != espnEventId, let team = userPicks[espnGameId], !team.isEmpty { return team }
        if let slateId = slateGame?.id, let team = userPicks[slateId], !team.isEmpty { return team }
        return nil
    }

    nonisolated static func card(
        from slate: SlateGame,
        userPicks: [String: String],
        ranks: TeamRankLookup = .empty,
        pickMode: PickMode = .ats
    ) -> ESPNLiveGameCard {
        let pickedTeamId = resolvedPickedTeamId(
            espnEventId: slate.espnEventId,
            espnGameId: slate.id,
            slateGame: slate,
            userPicks: userPicks
        )
        let pickAbbr: String? = {
            guard let pickedTeamId else { return nil }
            if pickedTeamId == slate.homeTeamId { return slate.homeTeamAbbreviation }
            if pickedTeamId == slate.awayTeamId { return slate.awayTeamAbbreviation }
            return nil
        }()
        let statusDetail: String = {
            switch slate.status {
            case .scheduled:
                return slate.kickoff.formatted(date: .abbreviated, time: .shortened)
            case .inProgress:
                if let home = slate.homeScore, let away = slate.awayScore {
                    return "Live · \(away)-\(home)"
                }
                return "In Progress"
            case .final:
                if let home = slate.homeScore, let away = slate.awayScore {
                    return "Final · \(away)-\(home)"
                }
                return "Final"
            case .voided:
                return SlateGame.GameStatus.voidedDisplayTitle
            }
        }()
        let pickResult: ESPNLiveGameCard.PickResult? = {
            guard pickedTeamId != nil else { return nil }
            if slate.status == .voided { return .voided }
            switch ScoringEngine.isPickCorrect(pickedTeamId: pickedTeamId!, game: slate, pickMode: pickMode) {
            case .some(true): return .win
            case .some(false): return .loss
            case .none: return slate.status == .final ? .push : .pending
            }
        }()
        return ESPNLiveGameCard(
            id: slate.espnEventId,
            espnEventId: slate.espnEventId,
            awayTeamId: slate.awayTeamId,
            awayTeamName: slate.awayTeamName,
            awayTeamAbbreviation: slate.awayTeamAbbreviation,
            awayTeamLogoURL: slate.awayTeamLogoURL,
            homeTeamId: slate.homeTeamId,
            homeTeamName: slate.homeTeamName,
            homeTeamAbbreviation: slate.homeTeamAbbreviation,
            homeTeamLogoURL: slate.homeTeamLogoURL,
            awayScore: slate.awayScore,
            homeScore: slate.homeScore,
            spreadLabel: pickMode.showsSpreads ? slate.favoriteSpreadDisplay : nil,
            status: slate.status,
            statusDetail: statusDetail,
            kickoff: slate.kickoff,
            isSlateGame: true,
            homeCuratedRank: TeamRankLookup.rankIfEligible(
                teamId: slate.homeTeamId,
                teamName: slate.homeTeamName,
                curatedRank: ranks.rank(for: slate.homeTeamId)
            ),
            awayCuratedRank: TeamRankLookup.rankIfEligible(
                teamId: slate.awayTeamId,
                teamName: slate.awayTeamName,
                curatedRank: ranks.rank(for: slate.awayTeamId)
            ),
            homeConferenceId: nil,
            awayConferenceId: nil,
            broadcastLabel: slate.broadcastLabel,
            isNeutralSite: slate.isNeutralSite,
            userPickTeamAbbreviation: pickAbbr,
            pickResult: pickResult,
            competitionEventNote: slate.eventNote
        )
    }

    private func pickOutcome(
        game: ESPNGame,
        slateGame: SlateGame?,
        pickedTeamId: String?,
        pickMode: PickMode
    ) -> ESPNLiveGameCard.PickResult? {
        guard pickedTeamId != nil else { return nil }
        let scoringGame = slateGame ?? game.toSlateGame()
        if scoringGame.status == .voided { return .voided }
        switch ScoringEngine.isPickCorrect(pickedTeamId: pickedTeamId!, game: scoringGame, pickMode: pickMode) {
        case .some(true): return .win
        case .some(false): return .loss
        case .none:
            return game.status == .final ? .push : .pending
        }
    }

    private func statusDetail(
        for game: ESPNGame,
        homeScore: Int? = nil,
        awayScore: Int? = nil
    ) -> String {
        let home = homeScore ?? game.homeScore
        let away = awayScore ?? game.awayScore
        switch game.status {
        case .scheduled:
            if let label = game.statusLabel, !label.isEmpty { return label }
            return game.kickoff.formatted(date: .abbreviated, time: .shortened)
        case .inProgress:
            return Self.inProgressStatusDetail(
                awayScore: away,
                homeScore: home,
                liveClockLabel: game.liveClockLabel
            )
        case .final:
            if let home, let away {
                return "Final · \(away)-\(home)"
            }
            return "Final"
        case .voided:
            return SlateGame.GameStatus.voidedDisplayTitle
        }
    }

    /// ESPN's `shortDetail` is already "2nd 7:12" / "Halftime" / "OT". Fall back to period + clock.
    nonisolated static func liveClockLabel(
        shortDetail: String?,
        detail: String?,
        period: Int?,
        displayClock: String?,
        isInProgress: Bool
    ) -> String? {
        guard isInProgress else { return nil }
        if let short = cleanedStatusText(shortDetail) { return short }
        if let detail = cleanedStatusText(detail), !detail.localizedCaseInsensitiveContains("in progress") {
            return detail
        }
        let clock = cleanedStatusText(displayClock)
        if let period {
            let quarter = periodLabel(period)
            if let clock { return "\(quarter) \(clock)" }
            return quarter
        }
        return clock
    }

    nonisolated static func inProgressStatusDetail(
        awayScore: Int?,
        homeScore: Int?,
        liveClockLabel: String?
    ) -> String {
        if let homeScore, let awayScore {
            if let liveClockLabel {
                return "\(liveClockLabel) · \(awayScore)-\(homeScore)"
            }
            return "Live · \(awayScore)-\(homeScore)"
        }
        return liveClockLabel ?? "In Progress"
    }

    private nonisolated static func cleanedStatusText(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    nonisolated static func scoresForSlateTeams(
        teamScoreById: [String: Int]?,
        slateHomeTeamId: String,
        slateAwayTeamId: String,
        fallbackHome: Int?,
        fallbackAway: Int?
    ) -> (home: Int?, away: Int?) {
        guard let teamScoreById, !teamScoreById.isEmpty else {
            return (fallbackHome, fallbackAway)
        }
        return (teamScoreById[slateHomeTeamId], teamScoreById[slateAwayTeamId])
    }

    private nonisolated static func periodLabel(_ period: Int) -> String {
        switch period {
        case 1: return "1st"
        case 2: return "2nd"
        case 3: return "3rd"
        case 4: return "4th"
        default: return "OT"
        }
    }

    func parseEvent(_ event: ESPNScoreboardResponse.ESPNEvent) -> ESPNGame? {
        guard let competition = event.competitions?.first,
              let competitors = competition.competitors,
              competitors.count == 2 else { return nil }

        guard let home = competitors.first(where: { $0.homeAway == "home" }),
              let away = competitors.first(where: { $0.homeAway == "away" }) else { return nil }

        var teamScoreById: [String: Int] = [:]
        for competitor in competitors {
            if let points = Int(competitor.score ?? "") {
                teamScoreById[competitor.team.id] = points
            }
        }
        let homeScore = teamScoreById[home.team.id]
        let awayScore = teamScoreById[away.team.id]

        let odds = competition.odds?.first
        let spread = parseSpread(from: odds, homeId: home.team.id, awayId: away.team.id)
        let spreadTeamId = Self.parseSpreadTeamId(
            from: odds,
            homeId: home.team.id,
            awayId: away.team.id,
            homeAbbreviation: home.team.abbreviation,
            awayAbbreviation: away.team.abbreviation
        )

        // ESPN often sends fractional seconds (`…T19:30:00.000Z`). Default ISO8601
        // parsing fails on those and previously fell back to `Date()` ("now"), which
        // stamped `pickDeadline` in the past while game rows still showed future kickoffs.
        guard let kickoff = Self.parseKickoffDate(event.date) else { return nil }
        let resolved = Self.resolvedSlateStatus(
            name: competition.status?.type.name,
            state: competition.status?.type.state,
            completed: competition.status?.type.completed ?? false,
            shortDetail: competition.status?.type.shortDetail,
            detail: competition.status?.type.detail
        )
        let status = resolved.status

        let eventNote = Self.competitionEventNote(from: competition.notes)

        var parsedGame = ESPNGame(
            id: event.id,
            espnEventId: event.id,
            competitionId: competition.id,
            homeTeamId: home.team.id,
            homeTeamName: home.team.displayName,
            homeTeamAbbreviation: home.team.abbreviation,
            homeTeamLogoURL: home.team.logo ?? home.team.logos?.first?.href,
            awayTeamId: away.team.id,
            awayTeamName: away.team.displayName,
            awayTeamAbbreviation: away.team.abbreviation,
            awayTeamLogoURL: away.team.logo ?? away.team.logos?.first?.href,
            kickoff: kickoff,
            spread: spread,
            spreadTeamId: spreadTeamId,
            status: status,
            homeScore: homeScore,
            awayScore: awayScore,
            homeCuratedRank: Self.normalizedCuratedRank(home.curatedRank),
            awayCuratedRank: Self.normalizedCuratedRank(away.curatedRank),
            homeConferenceId: home.team.conferenceId,
            awayConferenceId: away.team.conferenceId,
            broadcastLabel: Self.parseBroadcastLabel(
                broadcasts: competition.broadcasts,
                geoBroadcasts: competition.geoBroadcasts
            ),
            isNeutralSite: competition.neutralSite == true,
            liveClockLabel: Self.liveClockLabel(
                shortDetail: competition.status?.type.shortDetail,
                detail: competition.status?.type.detail,
                period: competition.status?.period,
                displayClock: competition.status?.displayClock,
                isInProgress: status == .inProgress
            ),
            homeRecord: Self.overallRecordSummary(home.records),
            awayRecord: Self.overallRecordSummary(away.records),
            statusLabel: resolved.label,
            competitionEventNote: eventNote
        )
        if !teamScoreById.isEmpty {
            parsedGame.teamScoreById = teamScoreById
        }
        return parsedGame
    }

    /// Primary postseason headline (bowl title or CFP round) — keep in sync with `espn.ts` `competitionEventNote`.
    nonisolated static func competitionEventNote(from notes: [ESPNScoreboardResponse.ESPNCompetitionNote]?) -> String? {
        guard let notes else { return nil }
        for note in notes {
            if let headline = CFBBowlPlayoff.competitionEventNote(headline: note.headline) {
                return headline
            }
        }
        return nil
    }

    /// Week-999 ids define the postseason playoff set for week-1 row detection.
    func playoffEventIds(seasonType: Int = CFBBowlSeason.postseasonSeasonType) async throws -> Set<String> {
        let games = try await fetchScoreboard(
            week: CFBBowlSeason.Slot.bowl2.espnWeekNumber,
            seasonType: seasonType
        )
        return BowlCatalogClientSeed.playoffEventIds(fromWeek999: games)
    }

    /// ESPN sends `STATUS_CANCELED` / `POSTPONED` / `SUSPENDED` / `DELAYED` as
    /// `state: "post"` with `completed: true`, often at 0-0. Those are not finals.
    nonisolated static func resolvedSlateStatus(
        name: String?,
        state: String?,
        completed: Bool,
        shortDetail: String?,
        detail: String?
    ) -> (status: SlateGame.GameStatus, label: String?) {
        if let label = disruptionLabel(name: name, shortDetail: shortDetail, detail: detail) {
            return (.scheduled, label)
        }
        guard state != nil || completed else { return (.scheduled, nil) }
        if completed { return (.final, nil) }
        if state == "in" { return (.inProgress, nil) }
        return (.scheduled, nil)
    }

    /// Compact card label from `type.name` or `shortDetail`. Nil for a normal game.
    nonisolated static func disruptionLabel(name: String?, shortDetail: String?, detail: String?) -> String? {
        for raw in [shortDetail, name, detail] {
            if let label = canonicalDisruptionLabel(raw) { return label }
        }
        return nil
    }

    nonisolated static func canonicalDisruptionLabel(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !token.isEmpty else { return nil }
        if token.contains("POSTPON") { return "Postponed" }
        if token.contains("CANCEL") { return "Canceled" }
        if token.contains("SUSPEND") { return "Suspended" }
        if token.contains("DELAY") { return "Delayed" }
        return nil
    }

    /// ESPN overall line (`type == total`). Home/away splits are not the season record.
    nonisolated static func overallRecordSummary(
        _ records: [ESPNScoreboardResponse.ESPNRecord]?
    ) -> String? {
        guard let records else { return nil }
        let overall = records.first { record in
            let type = record.type?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let name = record.name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            return type == "total" || name == "overall" || name == "total"
        }
        guard let summary = overall?.summary?.trimmingCharacters(in: .whitespacesAndNewlines),
              !summary.isEmpty else { return nil }
        return summary
    }

    private func parseSpread(from odds: ESPNScoreboardResponse.ESPNOdds?, homeId: String, awayId: String) -> Double? {
        if let spread = odds?.spread { return spread }
        guard let details = odds?.details else { return nil }
        let pattern = /([A-Z]{2,4})\s*([-+]\d+\.?\d*)/
        guard let match = details.firstMatch(of: pattern) else { return nil }
        return Double(match.2)
    }

    /// Maps ESPN's unranked sentinel (99) to nil; otherwise returns the rank.
    static func normalizedCuratedRank(_ curatedRank: ESPNScoreboardResponse.ESPNCuratedRank?) -> Int? {
        guard let current = curatedRank?.current, current != 99 else { return nil }
        return current
    }

    /// Favorite from odds flags when present; otherwise derive from details (e.g. "BAMA -7.5"),
    /// then ESPN's home-centric spread (positive = away favored). Never invert a named favorite.
    static func parseSpreadTeamId(
        from odds: ESPNScoreboardResponse.ESPNOdds?,
        homeId: String,
        awayId: String,
        homeAbbreviation: String,
        awayAbbreviation: String
    ) -> String? {
        if odds?.homeTeamOdds?.favorite == true { return homeId }
        if odds?.awayTeamOdds?.favorite == true { return awayId }

        if let details = odds?.details {
            let pattern = /([A-Z]{2,4})\s*([-+]\d+\.?\d*)/
            if let match = details.firstMatch(of: pattern) {
                let abbr = String(match.1)
                if abbr.caseInsensitiveCompare(homeAbbreviation) == .orderedSame { return homeId }
                if abbr.caseInsensitiveCompare(awayAbbreviation) == .orderedSame { return awayId }
            }
        }

        if let spread = odds?.spread, spread > 0 { return awayId }
        return homeId
    }

    /// Slate line is what Pickems scores against — Home must show the same number.
    nonisolated static func resolvedSpreadLabel(espnGame: ESPNGame, slateGame: SlateGame?) -> String? {
        if let slateGame { return slateGame.favoriteSpreadDisplay }
        return espnGame.spreadDisplayLabel
    }

    /// ESPN's current line, shown as Current / Closing line next to a locked Pickems line.
    nonisolated static func liveSpreadLabel(espnGame: ESPNGame, isSlateGame: Bool) -> String? {
        guard isSlateGame else { return nil }
        return espnGame.spreadDisplayLabel
    }

    /// National `broadcasts.names[0]`, else first geo short name. Hides empty / TBD.
    static func parseBroadcastLabel(
        broadcasts: [ESPNScoreboardResponse.ESPNBroadcast]?,
        geoBroadcasts: [ESPNScoreboardResponse.ESPNGeoBroadcast]?
    ) -> String? {
        let national = broadcasts?.first(where: { ($0.market ?? "").caseInsensitiveCompare("national") == .orderedSame })
        let named = national?.names?.first ?? broadcasts?.first?.names?.first
        if let cleaned = cleanedBroadcast(named) { return cleaned }
        let geo = geoBroadcasts?.first?.media?.shortName ?? geoBroadcasts?.first?.media?.name
        return cleanedBroadcast(geo)
    }

    private static func cleanedBroadcast(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.uppercased() != "TBD" else { return nil }
        return trimmed
    }

    static let scoreboardBaseURL = "https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard"

    static func currentWeekURL() -> URL? {
        var components = URLComponents(string: scoreboardBaseURL)!
        components.queryItems = [
            URLQueryItem(name: "groups", value: "80"),
            URLQueryItem(name: "limit", value: "300")
        ]
        return components.url
    }

    static func scoreboardURL(week: Int, seasonType: Int) -> URL? {
        var components = URLComponents(string: scoreboardBaseURL)!
        components.queryItems = [
            URLQueryItem(name: "week", value: String(week)),
            URLQueryItem(name: "seasontype", value: String(seasonType)),
            URLQueryItem(name: "groups", value: "80"),
            URLQueryItem(name: "limit", value: "300")
        ]
        return components.url
    }

    /// Parses ESPN ISO8601 kickoff strings with fractional seconds, full seconds,
    /// or minute precision (`2026-08-29T16:00Z` — common on scoreboard payloads).
    /// Returns nil instead of inventing "now" — callers must skip unparseable events.
    nonisolated static func parseKickoffDate(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }

        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: raw) { return date }

        // ESPN often omits seconds (`…T16:00Z`). Normalize to full ISO8601.
        if let normalized = normalizeMinutePrecisionISO8601(raw) {
            if let date = fractional.date(from: normalized) { return date }
            if let date = plain.date(from: normalized) { return date }
        }
        return nil
    }

    /// Turns `2026-08-29T16:00Z` / `2026-08-29T16:00+00:00` into a seconds-bearing form.
    nonisolated static func normalizeMinutePrecisionISO8601(_ raw: String) -> String? {
        // Match …THH:mm immediately before a timezone designator (Z or ±HH:MM).
        guard let regex = try? NSRegularExpression(
            pattern: #"^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2})(Z|[+-]\d{2}:?\d{2})$"#
        ) else { return nil }
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        guard let match = regex.firstMatch(in: raw, range: range),
              match.numberOfRanges == 3,
              let head = Range(match.range(at: 1), in: raw),
              let zone = Range(match.range(at: 2), in: raw) else { return nil }
        return "\(raw[head]):00\(raw[zone])"
    }

    private func fetchData(from url: URL, ignoreCache: Bool) async throws -> Data {
        let (data, response): (Data, URLResponse)
        if ignoreCache {
            let request = URLRequest(
                url: url,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: 30
            )
            (data, response) = try await URLSession.shared.data(for: request)
        } else {
            (data, response) = try await URLSession.shared.data(from: url)
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw ESPNError.requestFailed
        }
        return data
    }

    enum ScoreboardCachePolicy {
        static let browseTTL: TimeInterval = 15 * 60
        static let liveTTL: TimeInterval = 60

        static func key(week: Int, seasonType: Int, live: Bool) -> String {
            "\(seasonType)-\(week)-fbs-\(live ? "live" : "browse")"
        }

        static func isFresh(fetchedAt: Date, ttl: TimeInterval, now: Date = Date()) -> Bool {
            now.timeIntervalSince(fetchedAt) < ttl
        }

        /// In-memory cache is skipped when `forceRefresh` is true or the entry is missing/stale.
        static func shouldReturnCached(
            forceRefresh: Bool,
            fetchedAt: Date?,
            ttl: TimeInterval,
            now: Date = Date()
        ) -> Bool {
            guard !forceRefresh, let fetchedAt else { return false }
            return isFresh(fetchedAt: fetchedAt, ttl: ttl, now: now)
        }
    }

    enum ESPNError: LocalizedError {
        case invalidURL
        case requestFailed

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Invalid ESPN URL."
            case .requestFailed: return "Failed to fetch games from ESPN."
            }
        }
    }
}

private struct ESPNScoreboardMetaResponse: Decodable {
    let season: ESPNSeason?
    let week: ESPNWeek?
    let leagues: [ESPNLeague]?

    struct ESPNSeason: Decodable {
        let year: Int
        let type: Int
    }

    struct ESPNWeek: Decodable {
        let number: Int
    }

    struct ESPNLeague: Decodable {
        let calendar: [ESPNCalendarBlock]?
    }

    struct ESPNCalendarBlock: Decodable {
        let label: String?
        let value: String?
        let entries: [ESPNCalendarEntry]?
    }

    struct ESPNCalendarEntry: Decodable {
        let detail: String?
        let value: String?
    }
}
