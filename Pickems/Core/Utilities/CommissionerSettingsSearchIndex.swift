import Foundation

/// Pure synonym / keyword index for Commissioner Settings search (PR 2).
enum CommissionerSettingsSearchIndex {
    enum RowID: String, Hashable, CaseIterable {
        case thisWeekSelectionDeadline
        case thisWeekPickemsDeadline
        case thisWeekLockRemaining
        case thisWeekReopenSelections
        case thisWeekReopenPickems
        case thisWeekSkipSelections
        case thisWeekManagePickems
        case thisWeekSelections
        case thisWeekSlate
        case thisWeekResolveTies

        case weeklyWhoSelects
        case weeklySelectionsPerMember
        case weeklySlateSize
        case weeklyDefaultSelectionDeadline
        case weeklyLockMode
        case weeklyVeto
        case weeklyLatePicks

        case scoringLeagueType
        case scoringConfidence
        case scoringTieBreaker

        case leagueName
        case leagueInviteCode
        case leagueVisibility
        case leagueSeasonFormat

        case membersRoster
        case membersCoordinators

        case bowlSeason
        case bowlPoolScope
        case bowlPlayoff
        case bowlPoolBowls

        case dangerCloseSeason
    }

    enum Destination: Equatable, Hashable {
        case category(CommissionerSettingsHubCopy.Category)
        case thisWeek
        case dangerZone
    }

    struct Result: Equatable, Hashable, Identifiable {
        var id: String { rowID.rawValue }
        let title: String
        let breadcrumb: String
        let rowID: RowID
        let destination: Destination
        /// When false, coordinators must not see this hit.
        let visibleToCoordinator: Bool
    }

    private struct CatalogEntry {
        let title: String
        let breadcrumb: String
        let rowID: RowID
        let destination: Destination
        let visibleToCoordinator: Bool
        let terms: [String]
    }

    private static let catalog: [CatalogEntry] = [
        // This Week
        CatalogEntry(
            title: "Selection Deadline",
            breadcrumb: "This Week › Selection Deadline",
            rowID: .thisWeekSelectionDeadline,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["deadline", "selection", "selections", "lock", "time"]
        ),
        CatalogEntry(
            title: "Pickems Deadline",
            breadcrumb: "This Week › Pickems Deadline",
            rowID: .thisWeekPickemsDeadline,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["deadline", "pickems", "picks", "pick", "lock", "time"]
        ),
        CatalogEntry(
            title: "Lock remaining games",
            breadcrumb: "This Week › Lock remaining",
            rowID: .thisWeekLockRemaining,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["lock", "remaining", "rolling", "kickoff", "deadline", "freeze"]
        ),
        CatalogEntry(
            title: "Reopen Selections",
            breadcrumb: "This Week › Reopen Selections",
            rowID: .thisWeekReopenSelections,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["reopen", "selections", "selection", "unlock"]
        ),
        CatalogEntry(
            title: "Reopen Pickems",
            breadcrumb: "This Week › Reopen Pickems",
            rowID: .thisWeekReopenPickems,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["reopen", "pickems", "picks", "unlock"]
        ),
        CatalogEntry(
            title: "Skip Selections",
            breadcrumb: "This Week › Skip Selections",
            rowID: .thisWeekSkipSelections,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["skip", "pick all", "pickall", "conference", "championship", "army", "navy", "selections"]
        ),
        CatalogEntry(
            title: "Manage Pickems",
            breadcrumb: "This Week › Manage Pickems",
            rowID: .thisWeekManagePickems,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["manage", "pickems", "members", "force", "draft", "admin"]
        ),
        CatalogEntry(
            title: "Selections",
            breadcrumb: "This Week › Selections",
            rowID: .thisWeekSelections,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["selections", "selection", "slate", "nominate", "games"]
        ),
        CatalogEntry(
            title: "Slate",
            breadcrumb: "This Week › Slate",
            rowID: .thisWeekSlate,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["slate", "games", "spread", "selections"]
        ),
        CatalogEntry(
            title: "Resolve Ties",
            breadcrumb: "This Week › Resolve Ties",
            rowID: .thisWeekResolveTies,
            destination: .thisWeek,
            visibleToCoordinator: true,
            terms: ["tie", "ties", "rank", "override", "resolve"]
        ),

        // Weekly defaults
        CatalogEntry(
            title: "Who selects games",
            breadcrumb: "Weekly defaults › Who selects games",
            rowID: .weeklyWhoSelects,
            destination: .category(.weeklyDefaults),
            visibleToCoordinator: false,
            terms: ["who", "selects", "selections", "commissioner", "member", "slate"]
        ),
        CatalogEntry(
            title: "Selections per member",
            breadcrumb: "Weekly defaults › Selections per member",
            rowID: .weeklySelectionsPerMember,
            destination: .category(.weeklyDefaults),
            visibleToCoordinator: false,
            terms: ["selections", "per member", "count", "games"]
        ),
        CatalogEntry(
            title: "Games per week",
            breadcrumb: "Weekly defaults › Games per week",
            rowID: .weeklySlateSize,
            destination: .category(.weeklyDefaults),
            visibleToCoordinator: false,
            terms: ["slate", "games", "week", "size"]
        ),
        CatalogEntry(
            title: "Default Selection deadline",
            breadcrumb: "Weekly defaults › Default Selection deadline",
            rowID: .weeklyDefaultSelectionDeadline,
            destination: .category(.weeklyDefaults),
            visibleToCoordinator: false,
            terms: ["deadline", "default", "selection", "lock", "weekday", "time", "timezone"]
        ),
        CatalogEntry(
            title: "Lock mode",
            breadcrumb: "Weekly defaults › Lock mode",
            rowID: .weeklyLockMode,
            destination: .category(.weeklyDefaults),
            visibleToCoordinator: true,
            terms: ["lock", "mode", "rolling", "kickoff", "first", "deadline", "pickems"]
        ),
        CatalogEntry(
            title: "Veto",
            breadcrumb: "Weekly defaults › Veto",
            rowID: .weeklyVeto,
            destination: .category(.weeklyDefaults),
            visibleToCoordinator: false,
            terms: ["veto", "votes", "selections"]
        ),
        CatalogEntry(
            title: "Allow late Pickems",
            breadcrumb: "Weekly defaults › Allow late Pickems",
            rowID: .weeklyLatePicks,
            destination: .category(.weeklyDefaults),
            visibleToCoordinator: false,
            terms: ["late", "pickems", "penalty", "kickoff"]
        ),

        // Scoring
        CatalogEntry(
            title: "League type",
            breadcrumb: "Scoring & Picks › League type",
            rowID: .scoringLeagueType,
            destination: .category(.scoringAndPicks),
            visibleToCoordinator: false,
            terms: ["ats", "straight up", "straight", "spread", "pick mode", "scoring", "su"]
        ),
        CatalogEntry(
            title: "Confidence pick",
            breadcrumb: "Scoring & Picks › Confidence pick",
            rowID: .scoringConfidence,
            destination: .category(.scoringAndPicks),
            visibleToCoordinator: false,
            terms: ["confidence", "2x", "double", "bonus"]
        ),
        CatalogEntry(
            title: "Tie breaker",
            breadcrumb: "Scoring & Picks › Tie breaker",
            rowID: .scoringTieBreaker,
            destination: .category(.scoringAndPicks),
            visibleToCoordinator: false,
            terms: ["tie", "breaker", "head", "commissioner", "override"]
        ),

        // League
        CatalogEntry(
            title: "League name",
            breadcrumb: "League › League name",
            rowID: .leagueName,
            destination: .category(.league),
            visibleToCoordinator: false,
            terms: ["league", "name", "rename"]
        ),
        CatalogEntry(
            title: "Invite code",
            breadcrumb: "League › Invite code",
            rowID: .leagueInviteCode,
            destination: .category(.league),
            visibleToCoordinator: false,
            terms: ["invite", "code", "join", "custom", "regenerate"]
        ),
        CatalogEntry(
            title: "Visibility",
            breadcrumb: "League › Visibility",
            rowID: .leagueVisibility,
            destination: .category(.league),
            visibleToCoordinator: false,
            terms: ["public", "private", "browse", "visibility", "invite", "discover"]
        ),
        CatalogEntry(
            title: "Season format",
            breadcrumb: "League › Season format",
            rowID: .leagueSeasonFormat,
            destination: .category(.league),
            visibleToCoordinator: false,
            terms: ["season", "format", "bowl", "bonanza", "full", "postseason", "only", "scope"]
        ),

        // Members
        CatalogEntry(
            title: "Members",
            breadcrumb: "Members & Roles › Members",
            rowID: .membersRoster,
            destination: .category(.membersAndRoles),
            visibleToCoordinator: false,
            terms: ["member", "members", "remove", "transfer", "delete", "league", "ownership"]
        ),
        CatalogEntry(
            title: "Coordinators",
            breadcrumb: "Members & Roles › Coordinators",
            rowID: .membersCoordinators,
            destination: .category(.membersAndRoles),
            visibleToCoordinator: false,
            terms: ["coordinator", "oc", "dc", "offense", "defense", "appoint"]
        ),

        // Bowl
        CatalogEntry(
            title: "Bowl Season",
            breadcrumb: "Bowl Season › Bowl Season",
            rowID: .bowlSeason,
            destination: .category(.bowlSeason),
            visibleToCoordinator: false,
            terms: ["bowl", "bonanza", "cfp", "new year", "standings", "format", "mode"]
        ),
        CatalogEntry(
            title: "Bowl Bonanza slate",
            breadcrumb: "Bowl Season › Bowl Bonanza slate",
            rowID: .bowlPoolScope,
            destination: .category(.bowlSeason),
            visibleToCoordinator: false,
            terms: ["pool", "slate", "choose", "bowls", "every", "custom", "bonanza"]
        ),
        CatalogEntry(
            title: "Playoff games",
            breadcrumb: "Bowl Season › Playoff games",
            rowID: .bowlPlayoff,
            destination: .category(.bowlSeason),
            visibleToCoordinator: false,
            terms: ["playoff", "cfp", "championship", "semifinal", "quarterfinal", "all", "none"]
        ),
        CatalogEntry(
            title: "Bowls in pool",
            breadcrumb: "Bowl Season › Bowls in pool",
            rowID: .bowlPoolBowls,
            destination: .category(.bowlSeason),
            visibleToCoordinator: false,
            terms: ["bowls", "selected", "catalog", "boca", "frisco", "classic"]
        ),

        // Danger
        CatalogEntry(
            title: "Close Season",
            breadcrumb: "Danger Zone › Close Season",
            rowID: .dangerCloseSeason,
            destination: .dangerZone,
            visibleToCoordinator: false,
            terms: ["close", "season", "dynasty", "archive", "standings"]
        ),
    ]

    /// Group key is the breadcrumb segment before `›` (area name).
    static func groupedResults(
        query: String,
        isCommissioner: Bool,
        availableThisWeekRows: Set<RowID>? = nil
    ) -> [(area: String, results: [Result])] {
        var hits = results(query: query, isCommissioner: isCommissioner)
        if let availableThisWeekRows {
            hits = CommissionerSettingsSearchWeekAvailability.filterResults(
                hits,
                availableThisWeekRows: availableThisWeekRows
            )
        }
        var order: [String] = []
        var buckets: [String: [Result]] = [:]
        for hit in hits {
            let area = hit.breadcrumb.split(separator: "›").first.map(String.init)?.trimmingCharacters(in: .whitespaces)
                ?? hit.breadcrumb
            if buckets[area] == nil {
                order.append(area)
                buckets[area] = []
            }
            buckets[area, default: []].append(hit)
        }
        return order.map { area in
            (area: area, results: buckets[area] ?? [])
        }
    }

    static func results(query: String, isCommissioner: Bool) -> [Result] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let tokens = tokenize(trimmed)
        guard !tokens.isEmpty else { return [] }

        return catalog.compactMap { entry in
            if !isCommissioner, !entry.visibleToCoordinator { return nil }
            guard matches(entry: entry, tokens: tokens) else { return nil }
            return Result(
                title: entry.title,
                breadcrumb: entry.breadcrumb,
                rowID: entry.rowID,
                destination: entry.destination,
                visibleToCoordinator: entry.visibleToCoordinator
            )
        }
    }

    static func highlightRow(for result: Result) -> RowID {
        result.rowID
    }

    /// Destinations commissioners get that coordinators must not see in search.
    static let leagueOnlyRowIDs: Set<RowID> = [
        .bowlSeason, .dangerCloseSeason, .leagueVisibility, .leagueInviteCode,
        .leagueName, .scoringLeagueType, .scoringConfidence, .scoringTieBreaker,
        .weeklyVeto, .weeklyWhoSelects, .weeklyDefaultSelectionDeadline, .weeklyLatePicks,
        .membersRoster, .membersCoordinators, .weeklySelectionsPerMember, .weeklySlateSize,
    ]

    static func coordinatorResults(query: String) -> [Result] {
        results(query: query, isCommissioner: false)
    }

    private static func tokenize(_ query: String) -> [String] {
        query.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    private static func matches(entry: CatalogEntry, tokens: [String]) -> Bool {
        let titleWords = tokenize(entry.title + " " + entry.breadcrumb.replacingOccurrences(of: "›", with: " "))
        let terms = entry.terms.map { $0.lowercased() }
        return tokens.allSatisfy { token in
            if titleWords.contains(token) { return true }
            if terms.contains(token) { return true }
            if token.count >= 3, terms.contains(where: { $0.contains(token) }) { return true }
            if terms.contains(where: { term in
                term.contains(" ") && term.split(separator: " ").map(String.init).contains(token)
            }) {
                return true
            }
            return false
        }
    }
}