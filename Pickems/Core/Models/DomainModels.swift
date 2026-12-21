import Foundation

struct UserProfile: Codable, Identifiable, Equatable {
    var id: String
    /// Unique public username / handle shown in leagues.
    var displayName: String
    var firstName: String? = nil
    var lastName: String? = nil
    /// Normalized uniqueness key for `handles/{handleKey}` (lowercase username).
    var handleKey: String? = nil
    var avatarColorHex: String
    var avatarImageURL: String?
    var favoriteTeamId: String? = nil
    var favoriteTeamName: String? = nil
    var favoriteTeamAbbreviation: String? = nil
    var favoriteTeamLogoURL: String? = nil
    var createdAt: Date
    /// Opt-in alerts. Nil (legacy docs) means on so existing users keep receiving them.
    var notifySelectionDeadlines: Bool? = true
    var notifyPickemsDeadlines: Bool? = true
    var notifyGameFinals: Bool? = true
    var notifyTookTheLead: Bool? = true
    var notifyWeekScored: Bool? = true
    var notifySeasonClosed: Bool? = true
    var notifyChatMessages: Bool? = true
    /// Nil until the user sets it so legacy Selection-deadline opt-outs still suppress commissioner nudges.
    var notifyCommissionerDeadlines: Bool? = nil
    /// Roast-style game-final copy. Nil matches the server default (on).
    var spicyAlerts: Bool? = nil

    var wantsSpicyAlerts: Bool { spicyAlerts ?? true }

    var wantsSelectionDeadlineAlerts: Bool { wants(.selectionDeadlines) }
    var wantsPickemsDeadlineAlerts: Bool { wants(.pickemsDeadlines) }

    func storedPref(_ category: NotificationPrefCategory) -> Bool? {
        switch category {
        case .selectionDeadlines: return notifySelectionDeadlines
        case .pickemsDeadlines: return notifyPickemsDeadlines
        case .gameFinals: return notifyGameFinals
        case .tookTheLead: return notifyTookTheLead
        case .weekScored: return notifyWeekScored
        case .seasonClosed: return notifySeasonClosed
        case .chatMessages: return notifyChatMessages
        case .commissionerDeadlines: return notifyCommissionerDeadlines
        }
    }

    func wants(_ category: NotificationPrefCategory) -> Bool {
        NotificationPrefCategory.isEnabled(category, stored: { storedPref($0) })
    }

    mutating func set(_ category: NotificationPrefCategory, enabled: Bool) {
        switch category {
        case .selectionDeadlines: notifySelectionDeadlines = enabled
        case .pickemsDeadlines: notifyPickemsDeadlines = enabled
        case .gameFinals: notifyGameFinals = enabled
        case .tookTheLead: notifyTookTheLead = enabled
        case .weekScored: notifyWeekScored = enabled
        case .seasonClosed: notifySeasonClosed = enabled
        case .chatMessages: notifyChatMessages = enabled
        case .commissionerDeadlines: notifyCommissionerDeadlines = enabled
        }
    }

    var enabledNotificationPrefCount: Int {
        NotificationPrefCategory.memberFacing.filter { wants($0) }.count
    }

    var fullName: String? {
        let first = firstName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let last = lastName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let joined = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
        return joined.isEmpty ? nil : joined
    }

    var initials: String {
        if let first = firstName?.first, let last = lastName?.first {
            return "\(first)\(last)".uppercased()
        }
        if let first = firstName?.prefix(2), !first.isEmpty {
            return String(first).uppercased()
        }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(2)).uppercased()
    }

    var favoriteTeam: FavoriteTeam? {
        TeamThemeCatalog.team(id: favoriteTeamId)
    }
}

struct PickemGroup: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var inviteCode: String
    var commissionerId: String
    var memberIds: [String]
    var rules: GroupRules
    var createdAt: Date
    /// When true, the league is listed in Browse and anyone signed in can join.
    var isPublic: Bool = false
    /// Private-league lock so only the commissioner can share the invite. Nil/missing means off.
    var commissionerOnlyInvites: Bool? = nil
    /// Appointed OC / DC. Nil or missing means this league has no coordinators.
    var coordinators: LeagueCoordinators? = nil

    var memberCount: Int { memberIds.count }

    /// Private league whose commissioner turned on commissioner-only invites.
    var restrictsMemberInvites: Bool {
        !isPublic && commissionerOnlyInvites == true
    }

    func canShareInvite(asCommissioner isCommissioner: Bool) -> Bool {
        isCommissioner || !restrictsMemberInvites
    }
}

struct GroupMember: Codable, Identifiable, Equatable {
    var id: String
    var displayName: String
    var avatarColorHex: String
    var role: MemberRole
    var joinedAt: Date
    var seasonWins: Int
    var seasonLosses: Int
    var bowlWins: Int? = nil
    var bowlLosses: Int? = nil
    /// Profile photo URL mirrored from `users/{uid}.avatarImageURL` when set.
    var avatarImageURL: String? = nil
    /// Per-league chat mute. When true, this league's chat pushes are suppressed.
    var chatMuted: Bool? = nil
    var notifySelectionDeadlines: Bool? = nil
    var notifyPickemsDeadlines: Bool? = nil
    var notifyGameFinals: Bool? = nil
    var notifyTookTheLead: Bool? = nil
    var notifyWeekScored: Bool? = nil
    var notifySeasonClosed: Bool? = nil
    var notifyChatMessages: Bool? = nil
    var notifyCommissionerDeadlines: Bool? = nil

    enum MemberRole: String, Codable {
        case commissioner
        case member
    }

    func storedPref(_ category: NotificationPrefCategory) -> Bool? {
        switch category {
        case .selectionDeadlines: return notifySelectionDeadlines
        case .pickemsDeadlines: return notifyPickemsDeadlines
        case .gameFinals: return notifyGameFinals
        case .tookTheLead: return notifyTookTheLead
        case .weekScored: return notifyWeekScored
        case .seasonClosed: return notifySeasonClosed
        case .chatMessages: return notifyChatMessages
        case .commissionerDeadlines: return notifyCommissionerDeadlines
        }
    }

    func wants(_ category: NotificationPrefCategory, defaults: UserProfile?) -> Bool {
        let inherited: ((NotificationPrefCategory) -> Bool)?
        if let defaults {
            inherited = { defaults.wants($0) }
        } else {
            inherited = nil
        }
        return NotificationPrefCategory.isEnabled(
            category,
            stored: { storedPref($0) },
            inherited: inherited,
            chatMuted: chatMuted
        )
    }

    mutating func set(_ category: NotificationPrefCategory, enabled: Bool) {
        switch category {
        case .selectionDeadlines: notifySelectionDeadlines = enabled
        case .pickemsDeadlines: notifyPickemsDeadlines = enabled
        case .gameFinals: notifyGameFinals = enabled
        case .tookTheLead: notifyTookTheLead = enabled
        case .weekScored: notifyWeekScored = enabled
        case .seasonClosed: notifySeasonClosed = enabled
        case .chatMessages: notifyChatMessages = enabled
        case .commissionerDeadlines: notifyCommissionerDeadlines = enabled
        }
        if category == .chatMessages {
            chatMuted = !enabled
        }
    }

    var battingAverage: Double {
        BattingAverage.rate(wins: seasonWins, losses: seasonLosses)
    }

    var initials: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(2)).uppercased()
    }
}

struct WeekSummary: Codable, Identifiable, Equatable {
    var id: String
    var seasonYear: Int
    var weekNumber: Int
    var status: WeekStatus
    /// Expected/max unique games for this week (derived in member mode at mint).
    var slateSize: Int
    var selectionMode: SelectionMode
    var selectionsPerMember: Int
    var lockedAt: Date?
    /// Spread-pick lock — earliest slate kickoff once picking opens (first lock / reminders).
    var pickDeadline: Date?
    /// Snapshot of league lock policy when this week entered picking. Nil on older weeks = first kickoff.
    var pickLockMode: DeadlinePolicy? = nil
    /// When the week becomes fully locked (last kickoff in rolling mode).
    var weekLockAt: Date? = nil
    /// Commissioner freeze of remaining open games. Already-kicked-off games stay locked.
    var remainingLockAt: Date? = nil
    /// Slate game ids (max 20) denormalized for security rules.
    var gameIds: [String]? = nil
    /// Per-game kickoff timestamps denormalized for security rules.
    var gameKickoffs: [String: Date]? = nil
    var nominationCount: Int
    /// Commissioner-set deadline for member nominations (member mode).
    var selectionDeadline: Date? = nil
    var selectionDeadlineSetAt: Date? = nil
    var selectionDeadlineSetBy: String? = nil
    var awards: WeekAwards? = nil
    /// `"fixedBoard"` for auto-slated weeks (Week 0). `"bowlCatalog"` for Mode B bowl weeks.
    var slateSource: String? = nil
    /// Full postseason catalog slate (Mode B). Members save picks via `writeMemberBowlPick`.
    var bowlFullSlate: Bool? = nil
    /// Commissioner Override: user ids ranked above others who share this week's win total.
    /// Earlier in the list ranks higher. Only consulted when win totals match.
    var tieBreakOrder: [String]? = nil
    /// Per-week scoring mode. Nil inherits `groups/{id}.rules.pickMode`.
    /// Set when a commissioner changes league type (`setLeaguePickMode`): the
    /// current week takes the new mode or keeps the old one, and locked/scored
    /// weeks are pinned to the mode they were graded with.
    var pickMode: PickMode? = nil
  /// ESPN season type for scoreboard fetches. Bowls use `3` (postseason).
    var seasonType: Int? = nil
  /// `"BOWL1"` / `"BOWL2"` for non-`W{n}` week ids.
    var bowlSlot: String? = nil
    /// Commissioner opted into pick-all eligible games (conference / Army–Navy weeks).
    var pickAllEligibleSlate: Bool? = nil

    var displayLabel: String {
        CFBBowlSeason.displayLabel(for: self)
    }

    var skipsSelection: Bool {
        CFBBowlSeason.isBowlFullSlateWeek(self)
            || CFBWeekCalendar.isFixedSlate(weekNumber: weekNumber, slateSource: slateSource)
            || (pickAllEligibleSlate == true && status != .selection)
    }

    var espnScoreboardWeek: Int {
        CFBBowlSeason.espnScoreboardWeek(for: self)
    }

    var resolvedSeasonType: Int {
        seasonType ?? (CFBBowlSeason.isBowlWeek(self) ? CFBBowlSeason.postseasonSeasonType : 2)
    }

    /// True when a selection deadline is set and has passed.
    var isSelectionDeadlinePassed: Bool {
        guard let selectionDeadline else { return false }
        return Date() >= selectionDeadline
    }

    var resolvedPickLockMode: DeadlinePolicy {
        pickLockMode == .rolling ? .rolling : .firstKickoff
    }

    /// The week's own mode wins; a week without one follows the league.
    /// Same rule as `resolveWeekPickMode` in Cloud Functions.
    func resolvedPickMode(leagueMode: PickMode) -> PickMode {
        pickMode ?? leagueMode
    }

    var isRollingLock: Bool { resolvedPickLockMode == .rolling }

    /// Instant the last remaining pick locks. `remainingLockAt` can pull this forward.
    var effectiveWeekLockAt: Date? {
        switch (weekLockAt, remainingLockAt) {
        case let (week?, remaining?):
            return min(week, remaining)
        case let (week?, nil):
            return week
        case let (nil, remaining?):
            return remaining
        case (nil, nil):
            return pickDeadline
        }
    }
}

struct WeekAwards: Codable, Equatable {
    var sharpshooterUserId: String?
    var heartbreakerUserId: String?
    var contrarianUserId: String?
}

struct SlateGame: Codable, Identifiable, Equatable {
    var id: String
    var espnEventId: String
    var homeTeamId: String
    var homeTeamName: String
    var homeTeamAbbreviation: String
    var homeTeamLogoURL: String?
    var awayTeamId: String
    var awayTeamName: String
    var awayTeamAbbreviation: String
    var awayTeamLogoURL: String?
    var spread: Double
    var spreadTeamId: String
    /// Graded copy captured when this game locks. Nil on games locked before the field existed.
    var lockedSpread: Double? = nil
    var lockedSpreadTeamId: String? = nil
    /// ESPN market line shown as Current / Closing line. Never used for grading.
    var liveSpread: Double? = nil
    var liveSpreadTeamId: String? = nil
    var kickoff: Date
    var status: GameStatus
    var homeScore: Int?
    var awayScore: Int?
    var winnerTeamId: String?
    var broadcastLabel: String? = nil
    var isNeutralSite: Bool = false
    /// ESPN placeholder opponents until pairing day — keep in sync with bowl catalog sync.
    var teamsPending: Bool? = nil
    var isPlayoff: Bool? = nil
    var playoffRound: String? = nil
    var eventNote: String? = nil

    enum GameStatus: String, Codable {
        case scheduled
        case inProgress
        case final
        /// Callable / ESPN cancel — excluded from grading. Keep raw value in sync with Firestore.
        case voided

        static let voidedDisplayTitle = "Voided"
        static let voidedSpokenDetail = "No contest"
    }

    /// Line used for scoring and the Locked pill. `lockedSpread` wins once the game has frozen.
    var gradingLine: (spread: Double, teamId: String) {
        // Same test as the server's hasLockedSpread: a non-finite locked line is
        // ignored and grading falls back to the live line.
        if let lockedSpread, lockedSpread.isFinite,
           let lockedSpreadTeamId, !lockedSpreadTeamId.isEmpty {
            return (abs(lockedSpread), lockedSpreadTeamId)
        }
        // Match the server's gradingLine (spreadLock.ts): a NaN or infinite spread
        // counts as 0, so the outright winner covers.
        return (spread.isFinite ? abs(spread) : 0, spreadTeamId)
    }

    func spreadLabel(for teamId: String) -> String {
        let line = gradingLine
        let isFavorite = teamId == line.teamId
        let value = abs(line.spread)
        let sign = isFavorite ? "-" : "+"
        return "\(sign)\(value.formatted(.number.precision(.fractionLength(1))))"
    }

    /// Home scoreboard format: `UVA -4.0`.
    var favoriteSpreadDisplay: String {
        let line = gradingLine
        let abbr = line.teamId == homeTeamId ? homeTeamAbbreviation : awayTeamAbbreviation
        return "\(abbr) \(spreadLabel(for: line.teamId))"
    }

    /// Which side the Pickems spread applies to. `nil` when there is no favorite.
    var favoredSide: TeamDisplay.FavoredSide? {
        let line = gradingLine
        guard abs(line.spread) > 0 else { return nil }
        if line.teamId == homeTeamId { return .home }
        if line.teamId == awayTeamId { return .away }
        return nil
    }

    /// Winning side for scoring. Keep in sync with `firebase/functions/src/scoring.ts` `coveredTeamId`.
    /// ATS: cover vs the locked line. Straight Up: outright winner; a score tie is a push (`nil`).
    func coveredTeamId(homeScore: Int, awayScore: Int, pickMode: PickMode = .ats) -> String? {
        if pickMode == .straightUp {
            if homeScore == awayScore { return nil }
            return homeScore > awayScore ? homeTeamId : awayTeamId
        }
        let line = gradingLine
        let spreadMagnitude = abs(line.spread)
        let margin = Double(homeScore - awayScore)
        let adjusted = margin + (line.teamId == homeTeamId ? -spreadMagnitude : spreadMagnitude)
        if adjusted == 0 { return nil }
        return adjusted > 0 ? homeTeamId : awayTeamId
    }

    /// Heartbreaker near-miss margin. ATS uses cover margin vs the line; Straight Up uses raw score.
    func nearMissMargin(homeScore: Int, awayScore: Int, pickMode: PickMode = .ats) -> Double {
        if pickMode == .straightUp {
            return Double(abs(homeScore - awayScore))
        }
        let line = gradingLine
        return abs(
            Double(homeScore - awayScore)
                + (line.teamId == homeTeamId ? -abs(line.spread) : abs(line.spread))
        )
    }

    var matchupSeparator: String { isNeutralSite ? "vs" : "@" }

    var kickoffMetaLine: String {
        GameKickoffLine.make(kickoff: kickoff, broadcastLabel: broadcastLabel, includeDate: true)
    }
}

enum GameKickoffLine {
    enum DateStyle {
        case omitted
        case abbreviated
        case compactMonthDay
    }

    static func make(kickoff: Date, broadcastLabel: String?, includeDate: Bool) -> String {
        make(
            kickoff: kickoff,
            broadcastLabel: broadcastLabel,
            dateStyle: includeDate ? .abbreviated : .omitted
        )
    }

    static func make(
        kickoff: Date,
        broadcastLabel: String?,
        dateStyle: DateStyle,
        calendar: Calendar = .autoupdatingCurrent,
        includeBroadcast: Bool = true
    ) -> String {
        let time: String
        switch dateStyle {
        case .omitted:
            time = kickoff.formatted(date: .omitted, time: .shortened)
        case .abbreviated:
            time = kickoff.formatted(date: .abbreviated, time: .shortened)
        case .compactMonthDay:
            let clock = kickoff.formatted(date: .omitted, time: .shortened)
            time = "\(compactMonthDay(kickoff, calendar: calendar)) · \(clock)"
        }
        guard includeBroadcast else { return time }
        if let broadcastLabel {
            let trimmed = broadcastLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, trimmed.uppercased() != "TBD" {
                return "\(time) · \(trimmed)"
            }
        }
        return time
    }

    /// `08/29` — month then day, for tight Home and chart cells.
    static func compactMonthDay(_ kickoff: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let parts = calendar.dateComponents([.day, .month], from: kickoff)
        return String(format: "%02d/%02d", parts.month ?? 0, parts.day ?? 0)
    }

    /// Network for Home tiles. Missing or ESPN `TBD` still shows `TBD`.
    static func networkLabel(_ broadcastLabel: String?) -> String {
        guard let broadcastLabel else { return "TBD" }
        let trimmed = broadcastLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "TBD" }
        return trimmed
    }
}

struct Nomination: Codable, Identifiable, Equatable {
    var id: String
    var submittedBy: String
    var submitterName: String
    var espnEventId: String
    var spread: Double
    var spreadTeamId: String
    var homeTeamId: String?
    var homeTeamName: String
    var homeTeamAbbreviation: String?
    var homeTeamLogoURL: String?
    var awayTeamId: String?
    var awayTeamName: String
    var awayTeamAbbreviation: String?
    var awayTeamLogoURL: String?
    var kickoff: Date
    var createdAt: Date

    static func fromESPNGame(
        _ game: ESPNGame,
        id: String = "",
        submittedBy: String,
        submitterName: String,
        createdAt: Date = Date()
    ) -> Nomination {
        Nomination(
            id: id,
            submittedBy: submittedBy,
            submitterName: submitterName,
            espnEventId: game.espnEventId,
            spread: abs(game.spread ?? 0),
            spreadTeamId: game.spreadTeamId ?? game.homeTeamId,
            homeTeamId: game.homeTeamId,
            homeTeamName: game.homeTeamName,
            homeTeamAbbreviation: game.homeTeamAbbreviation,
            homeTeamLogoURL: game.homeTeamLogoURL,
            awayTeamId: game.awayTeamId,
            awayTeamName: game.awayTeamName,
            awayTeamAbbreviation: game.awayTeamAbbreviation,
            awayTeamLogoURL: game.awayTeamLogoURL,
            kickoff: game.kickoff,
            createdAt: createdAt
        )
    }
}

/// A Selection removed by veto. Readable by the league; voter ids are not on it.
struct SelectionVeto: Codable, Identifiable, Equatable {
    var id: String
    var submittedBy: String
    var submitterName: String
    var espnEventId: String
    var awayTeamName: String
    var awayTeamAbbreviation: String?
    var homeTeamName: String
    var homeTeamAbbreviation: String?
    var voteCount: Int
    var votesNeeded: Int

    var matchupLabel: String {
        let away = abbreviation(awayTeamAbbreviation, fallback: awayTeamName)
        let home = abbreviation(homeTeamAbbreviation, fallback: homeTeamName)
        return "\(away) @ \(home)"
    }

    private func abbreviation(_ value: String?, fallback: String) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { return trimmed }
        let name = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "TBD" : String(name.prefix(4)).uppercased()
    }
}

struct UserPick: Codable, Identifiable, Equatable {
    var id: String
    var userId: String
    var displayName: String
    var picks: [String: String]
    var submittedAt: Date?
    var isLocked: Bool
    /// Optional double-weight game when confidence picks are enabled.
    var confidenceGameId: String? = nil
}

/// Public projection of one locked game's picks. Written by Cloud Functions.
struct RevealedGamePicks: Codable, Identifiable, Equatable {
    var id: String
    var picks: [String: String]
    var confidenceUserIds: [String] = []
}

/// Public submission metadata — readable by all group members before the pick deadline.
struct PickSubmission: Codable, Identifiable, Equatable {
    var id: String
    var userId: String
    var displayName: String
    var isLocked: Bool
    var submittedAt: Date?
    /// Number of games picked — public so Group Picks can show 3/3 before week lock
    /// without revealing which teams were chosen.
    var pickCount: Int = 0
}

struct StandingEntry: Codable, Identifiable, Equatable {
    var id: String
    var displayName: String
    var avatarColorHex: String
    var weeklyWins: Int
    var weeklyLosses: Int
    var seasonWins: Int
    var seasonLosses: Int
    var rank: Int
    var isTied: Bool
    /// Used for interim ranking (no wins yet) and as a tiebreaker before display name.
    var joinedAt: Date? = nil
    var avatarImageURL: String? = nil

    var weeklyBattingAverage: Double {
        BattingAverage.rate(wins: weeklyWins, losses: weeklyLosses)
    }

    var seasonBattingAverage: Double {
        BattingAverage.rate(wins: seasonWins, losses: seasonLosses)
    }

    static func placeholder(from member: GroupMember) -> StandingEntry {
        StandingEntry(
            id: member.id,
            displayName: member.displayName,
            avatarColorHex: member.avatarColorHex,
            weeklyWins: 0,
            weeklyLosses: 0,
            seasonWins: member.seasonWins,
            seasonLosses: member.seasonLosses,
            rank: 0,
            isTied: false,
            joinedAt: member.joinedAt,
            avatarImageURL: member.avatarImageURL
        )
    }
}

/// Standings documents can lag new members and keep people who left.
/// Rank the live roster: current members, with standings stats overlaid when present.
enum StandingBoard {
    /// `memberIds` on the group doc is membership. Drop orphan member docs.
    static func roster(members: [GroupMember], memberIds: [String]) -> [GroupMember] {
        guard !memberIds.isEmpty else { return members }
        let allowed = Set(memberIds)
        return members.filter { allowed.contains($0.id) }
    }

    /// `standings/current` weekly W–L belongs to `standingsWeekNumber`. When that is not the
    /// week on screen (e.g. last week was scored and the new week has no live refresh yet),
    /// those tallies are last week's — zero them rather than label them "This Week".
    /// Season totals are kept: they only change when a week is scored.
    static func weeklyTalliesMatch(standingsWeekNumber: Int?, displayedWeekNumber: Int?) -> Bool {
        guard let standingsWeekNumber, let displayedWeekNumber else { return true }
        return standingsWeekNumber == displayedWeekNumber
    }

    static func baseEntries(
        standingsEntries: [StandingEntry]?,
        members: [GroupMember],
        memberIds: [String] = [],
        standingsWeekNumber: Int? = nil,
        displayedWeekNumber: Int? = nil
    ) -> [StandingEntry] {
        var standingsEntries = standingsEntries
        if !weeklyTalliesMatch(
            standingsWeekNumber: standingsWeekNumber,
            displayedWeekNumber: displayedWeekNumber
        ) {
            standingsEntries = standingsEntries?.map { entry in
                var copy = entry
                copy.weeklyWins = 0
                copy.weeklyLosses = 0
                return copy
            }
        }
        let roster = Self.roster(members: members, memberIds: memberIds)
        if roster.isEmpty {
            let entries = standingsEntries ?? []
            guard !memberIds.isEmpty else { return entries }
            let allowed = Set(memberIds)
            return entries.filter { allowed.contains($0.id) }
        }

        let joinedAtById = Dictionary(uniqueKeysWithValues: roster.map { ($0.id, $0.joinedAt) })
        let avatarURLById = Dictionary(uniqueKeysWithValues: roster.compactMap { member -> (String, String)? in
            guard let url = member.avatarImageURL, !url.isEmpty else { return nil }
            return (member.id, url)
        })
        let standingsById = Dictionary(
            (standingsEntries ?? []).map { ($0.id, $0) },
            uniquingKeysWith: { _, last in last }
        )

        return roster.map { member in
            guard var entry = standingsById[member.id] else {
                return .placeholder(from: member)
            }
            if entry.joinedAt == nil {
                entry.joinedAt = joinedAtById[member.id]
            }
            if entry.avatarImageURL == nil {
                entry.avatarImageURL = avatarURLById[member.id]
            }
            return entry
        }
    }
}

struct GroupStandings: Codable, Equatable {
    var groupId: String
    var weekNumber: Int
    var entries: [StandingEntry]
    var updatedAt: Date

    /// Stale in-memory standings from another league must not paint a new roster.
    /// Empty `groupId` is treated as matching so older docs still apply.
    func belongs(to groupId: String?) -> Bool {
        guard let groupId, !groupId.isEmpty else { return false }
        if self.groupId.isEmpty { return true }
        return self.groupId == groupId
    }
}

struct WeekHistoryEntry: Identifiable, Equatable {
    let id: String
    let week: WeekSummary
    let userPick: UserPick?
    let slateGames: [SlateGame]
}

struct ESPNNewsItem: Identifiable, Equatable {
    let id: String
    let headline: String
    let description: String?
    let imageURL: String?
    let publishedAt: Date
    let link: URL?
}

struct WeeklyRecord: Equatable, Identifiable {
    var id: Int { week }
    let week: Int
    let wins: Int
    let losses: Int
}

struct PlayerSeasonStats: Identifiable {
    let id: String
    let displayName: String
    let weeklyRecords: [WeeklyRecord]
    let seasonWins: Int
    let seasonLosses: Int
    let currentStreak: Int
    let bestWeekNumber: Int?
    let bestWeekWins: Int?
    let bestWeekLosses: Int?
}
