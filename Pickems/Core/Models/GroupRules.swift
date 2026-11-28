import Foundation

enum SelectionMode: String, Codable, CaseIterable, Identifiable {
    case commissioner
    case member

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .commissioner: return "Commissioner Selects"
        case .member: return "Members Select"
        }
    }
}

enum WeekStatus: String, Codable {
    case selection
    case picking
    case locked
    case scored
}

enum DeadlinePolicy: String, Codable, CaseIterable, Identifiable {
    case firstKickoff
    case rolling
    /// Legacy unused policy. Kept for decode; treated as first-kickoff.
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .firstKickoff: return "First Game Kickoff"
        case .rolling: return "Rolling — each game at kickoff"
        case .custom: return "Custom Time"
        }
    }

    /// Commissioner picker — `custom` stays out of the UI.
    static var lockModeCases: [DeadlinePolicy] { [.firstKickoff, .rolling] }

    var lockModeDisplayName: String {
        switch self {
        case .firstKickoff: return "Entire slate at first kickoff"
        case .rolling: return "Rolling — each game at kickoff"
        case .custom: return "Custom Time"
        }
    }

    var isRolling: Bool { self == .rolling }
}

enum TieBreakerPolicy: String, Codable, CaseIterable, Identifiable {
    case commissionerOverride
    case headToHead

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .commissionerOverride: return "Commissioner Override"
        case .headToHead: return "Head-to-Head"
        }
    }
}

/// How Pickems are graded. Stored on `groups/{id}.rules.pickMode`.
/// Missing on existing leagues → `.ats` so ATS scoring stays unchanged.
/// `weeks/{id}.pickMode`, when set, wins for that week (see `WeekSummary.resolvedPickMode`).
/// Whether the league runs the full regular season or bowl games only.
enum SeasonScope: String, Codable, CaseIterable, Identifiable {
    case fullSeason
    case bowlSeasonOnly

    var id: String { rawValue }
}

enum PickMode: String, Codable, CaseIterable, Identifiable {
    case ats
    case straightUp

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ats: return "Against the Spread"
        case .straightUp: return "Straight Up"
        }
    }

    /// Spreads stay off every Straight Up surface — including live ESPN lines on slate games.
    var showsSpreads: Bool { self == .ats }

    var pickemsSectionTitle: String {
        switch self {
        case .ats: return "Spread Pickems"
        case .straightUp: return "Straight Up Pickems"
        }
    }

    var recordPhrase: String {
        switch self {
        case .ats: return "against the spread"
        case .straightUp: return "straight up"
        }
    }

    var leagueChartSubtitle: String {
        switch self {
        case .ats: return "Everyone's picks against the spread"
        case .straightUp: return "Everyone's outright winner picks"
        }
    }

    var createFooter: String {
        switch self {
        case .ats:
            return "Pick which team covers the point spread. You can change league type later in Commissioner Settings → Scoring."
        case .straightUp:
            return "Pick the outright winner. Spreads are hidden, and a game tie is a push. You can change league type later in Commissioner Settings → Scoring."
        }
    }

    var coverMomentWinTitle: String {
        switch self {
        case .ats: return "Covered"
        case .straightUp: return "Won"
        }
    }

    var gameFinalWinTitle: String {
        switch self {
        case .ats: return "You covered"
        case .straightUp: return "You won"
        }
    }
}

struct GroupRules: Codable, Equatable {
    /// Who builds the weekly slate. Either/or with the numeric knobs below:
    /// - `.member`: only `selectionsPerMember` is active; expected slate size is derived at week mint.
    /// - `.commissioner`: only `slateSize` is active; `selectionsPerMember` is ignored.
    var selectionMode: SelectionMode
    /// Member mode only — nominations each member may submit.
    var selectionsPerMember: Int
    /// Commissioner mode only — target games per week. In member mode this value on
    /// `GroupRules` is ignored; the week snapshot stores the derived allowance.
    var slateSize: Int
    /// Pickems lock policy. Product default is earliest slate kickoff (`firstKickoff`).
    /// `rolling` locks each game at its own kickoff. `custom` is legacy unused.
    var pickDeadline: DeadlinePolicy
    var tieBreaker: TieBreakerPolicy
    var customDeadlineHour: Int
    var customDeadlineMinute: Int
    /// Each member may mark one slate game as double-weight.
    var allowConfidencePick: Bool
    /// Allow submissions after deadline with a win penalty.
    var allowLatePicks: Bool
    var latePickPenaltyWins: Int
    /// ATS (default) vs Straight Up. Existing docs without this field decode as `.ats`.
    var pickMode: PickMode
    /// Member Selections can be voted off the slate. Missing on existing leagues means off.
    var vetoEnabled: Bool
    /// Votes required to remove one Selection. Clamped to 1…(league size − 1) when used.
    var vetoVotesNeeded: Int
    /// Optional league default for member Selection deadlines. Missing = off.
    var defaultSelectionLock: DefaultSelectionLock? = nil
    /// Bowl Season (Mode A) commissioner configuration. Missing = disabled defaults.
    var bowlSeason: CFBBowlSeason.Settings? = nil
    /// Full regular season (default) vs postseason bowl slate only. Missing → `.fullSeason`.
    var seasonScope: SeasonScope = .fullSeason

    var isBowlSeasonOnly: Bool { seasonScope == .bowlSeasonOnly }

    /// Bowl-season rules for league creation — v1 is Mode B (`2026-BOWL`) only.
    static func bowlSeasonOnly(base: GroupRules = .default) -> GroupRules {
        var rules = base
        rules.seasonScope = .bowlSeasonOnly
        rules.bowlSeason = CFBBowlSeason.Settings(
            mode: .modeB,
            isEnabled: true,
            pickCount: nil,
            countsTowardSeasonStandings: false,
            includesSecondWeek: false,
            suggestedRollingLock: true
        )
        return rules
    }

    /// Commissioner `bowlSeason` with bowl-only leagues forced to Mode B.
    var effectiveBowlSeason: CFBBowlSeason.Settings {
        if isBowlSeasonOnly {
            return CFBBowlSeason.Settings(
                mode: .modeB,
                isEnabled: true,
                pickCount: nil,
                countsTowardSeasonStandings: false,
                includesSecondWeek: false,
                suggestedRollingLock: true
            )
        }
        return bowlSeason ?? .default
    }

    /// True when postseason bowl weeks should resolve to `2026-BOWL` (Mode B or bowl-only).
    var resolvesPostseasonToFullBowlWeek: Bool {
        isBowlSeasonOnly || effectiveBowlSeason.isModeB
    }

    /// Expected unique games for a week under the active mode.
    /// Member mode is always `members × Selections per person`, never the unused
    /// `slateSize` default (12) left over from commissioner-mode config.
    func expectedSlateSize(memberCount: Int) -> Int {
        switch selectionMode {
        case .member:
            return max(1, max(memberCount, 1) * max(selectionsPerMember, 1))
        case .commissioner:
            return max(1, slateSize)
        }
    }

    var showsSpreads: Bool { pickMode.showsSpreads }

    enum CodingKeys: String, CodingKey {
        case selectionMode, selectionsPerMember, slateSize, pickDeadline, tieBreaker
        case customDeadlineHour, customDeadlineMinute
        case allowConfidencePick, allowLatePicks, latePickPenaltyWins
        case pickMode
        case vetoEnabled, vetoVotesNeeded
        case defaultSelectionLock
        case bowlSeason
        case seasonScope
    }

    init(
        selectionMode: SelectionMode,
        selectionsPerMember: Int,
        slateSize: Int,
        pickDeadline: DeadlinePolicy,
        tieBreaker: TieBreakerPolicy,
        customDeadlineHour: Int = 18,
        customDeadlineMinute: Int = 0,
        allowConfidencePick: Bool = false,
        allowLatePicks: Bool = false,
        latePickPenaltyWins: Int = 1,
        pickMode: PickMode = .ats,
        vetoEnabled: Bool = false,
        vetoVotesNeeded: Int = SelectionVetoPolicy.defaultVotesNeeded,
        defaultSelectionLock: DefaultSelectionLock? = nil,
        bowlSeason: CFBBowlSeason.Settings? = nil,
        seasonScope: SeasonScope = .fullSeason
    ) {
        self.selectionMode = selectionMode
        self.selectionsPerMember = selectionsPerMember
        self.slateSize = slateSize
        self.pickDeadline = pickDeadline
        self.tieBreaker = tieBreaker
        self.customDeadlineHour = customDeadlineHour
        self.customDeadlineMinute = customDeadlineMinute
        self.allowConfidencePick = allowConfidencePick
        self.allowLatePicks = allowLatePicks
        self.latePickPenaltyWins = latePickPenaltyWins
        self.pickMode = pickMode
        self.vetoEnabled = vetoEnabled
        self.vetoVotesNeeded = vetoVotesNeeded
        self.defaultSelectionLock = defaultSelectionLock
        self.bowlSeason = bowlSeason
        self.seasonScope = seasonScope
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(selectionMode, forKey: .selectionMode)
        try container.encode(selectionsPerMember, forKey: .selectionsPerMember)
        try container.encode(slateSize, forKey: .slateSize)
        try container.encode(pickDeadline, forKey: .pickDeadline)
        try container.encode(tieBreaker, forKey: .tieBreaker)
        try container.encode(customDeadlineHour, forKey: .customDeadlineHour)
        try container.encode(customDeadlineMinute, forKey: .customDeadlineMinute)
        try container.encode(allowConfidencePick, forKey: .allowConfidencePick)
        try container.encode(allowLatePicks, forKey: .allowLatePicks)
        try container.encode(latePickPenaltyWins, forKey: .latePickPenaltyWins)
        try container.encode(pickMode, forKey: .pickMode)
        try container.encode(vetoEnabled, forKey: .vetoEnabled)
        try container.encode(vetoVotesNeeded, forKey: .vetoVotesNeeded)
        try container.encodeIfPresent(defaultSelectionLock, forKey: .defaultSelectionLock)
        try container.encodeIfPresent(bowlSeason, forKey: .bowlSeason)
        if seasonScope != .fullSeason {
            try container.encode(seasonScope, forKey: .seasonScope)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        selectionMode = try container.decode(SelectionMode.self, forKey: .selectionMode)
        selectionsPerMember = try container.decode(Int.self, forKey: .selectionsPerMember)
        slateSize = try container.decode(Int.self, forKey: .slateSize)
        pickDeadline = try container.decode(DeadlinePolicy.self, forKey: .pickDeadline)
        tieBreaker = try container.decode(TieBreakerPolicy.self, forKey: .tieBreaker)
        customDeadlineHour = try container.decodeIfPresent(Int.self, forKey: .customDeadlineHour) ?? 18
        customDeadlineMinute = try container.decodeIfPresent(Int.self, forKey: .customDeadlineMinute) ?? 0
        allowConfidencePick = try container.decodeIfPresent(Bool.self, forKey: .allowConfidencePick) ?? false
        allowLatePicks = try container.decodeIfPresent(Bool.self, forKey: .allowLatePicks) ?? false
        latePickPenaltyWins = try container.decodeIfPresent(Int.self, forKey: .latePickPenaltyWins) ?? 1
        pickMode = try container.decodeIfPresent(PickMode.self, forKey: .pickMode) ?? .ats
        vetoEnabled = try container.decodeIfPresent(Bool.self, forKey: .vetoEnabled) ?? false
        vetoVotesNeeded = try container.decodeIfPresent(Int.self, forKey: .vetoVotesNeeded)
            ?? SelectionVetoPolicy.defaultVotesNeeded
        defaultSelectionLock = try container.decodeIfPresent(DefaultSelectionLock.self, forKey: .defaultSelectionLock)
        bowlSeason = try container.decodeIfPresent(CFBBowlSeason.Settings.self, forKey: .bowlSeason)
        seasonScope = try container.decodeIfPresent(SeasonScope.self, forKey: .seasonScope) ?? .fullSeason
    }

    static let `default` = GroupRules(
        selectionMode: .member,
        selectionsPerMember: 3,
        slateSize: 12,
        pickDeadline: .firstKickoff,
        tieBreaker: .commissionerOverride,
        customDeadlineHour: 18,
        customDeadlineMinute: 0,
        allowConfidencePick: false,
        allowLatePicks: false,
        latePickPenaltyWins: 1,
        pickMode: .ats,
        vetoEnabled: false,
        vetoVotesNeeded: SelectionVetoPolicy.defaultVotesNeeded
    )
}
