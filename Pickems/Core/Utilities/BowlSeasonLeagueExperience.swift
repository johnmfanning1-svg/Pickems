import Foundation

/// Member-facing UX for bowl-season-only leagues (and shared copy helpers).
enum BowlSeasonLeagueExperience {
    enum PicksSurface {
        case selections
        case pickems
    }
    static let seasonStandingsPickerTitle = "Bowl season"
    static let seasonColumnTitle = "Bowl season"
    static let joinDisclaimer =
        "Bowl-season-only leagues run Bowl Bonanza. If you join after games have started, you may start behind members who joined earlier."

    static func lateJoinBannerDismissedKey(userId: String, groupId: String) -> String {
        "pickems.bowlLateJoinBannerDismissed.\(userId).\(groupId)"
    }

    static func isLateJoinBannerDismissed(userId: String, groupId: String) -> Bool {
        UserDefaults.standard.bool(
            forKey: lateJoinBannerDismissedKey(userId: userId, groupId: groupId)
        )
    }

    static func dismissLateJoinBanner(userId: String, groupId: String) {
        UserDefaults.standard.set(
            true,
            forKey: lateJoinBannerDismissedKey(userId: userId, groupId: groupId)
        )
    }

    /// Full-season leagues with a separate bowl segment; bowl-only uses one contest.
    static func showsBowlLeaderboardSegment(rules: GroupRules) -> Bool {
        guard !rules.isBowlSeasonOnly else { return false }
        return CFBBowlSeason.Settings.resolved(from: rules).isConfigured
    }

    /// Week chips for Picks and Commissioner Settings: postseason weeks match league bowl config;
    /// regular-season weeks are kept in full-season leagues.
    static func filteredWeekChipsForBowlConfiguration(_ weeks: [WeekSummary], rules: GroupRules) -> [WeekSummary] {
        weeks.filter { keepsWeekChip($0, rules: rules) }
    }

    private static func keepsWeekChip(_ week: WeekSummary, rules: GroupRules) -> Bool {
        if rules.isBowlSeasonOnly {
            if CFBBowlSeason.slot(for: week) == .bowlAll { return true }
            if !CFBBowlSeason.isBowlWeek(week) { return false }
            return week.status != .selection
        }
        guard let slot = CFBBowlSeason.slot(for: week), CFBBowlSeason.isBowlWeek(week) else {
            return true
        }
        if bowlWeekMatchesChipConfiguration(slot: slot, rules: rules) {
            return true
        }
        return week.status != .selection
    }

    private static func bowlWeekMatchesChipConfiguration(slot: CFBBowlSeason.Slot, rules: GroupRules) -> Bool {
        let settings = rules.effectiveBowlSeason
        guard settings.isConfigured else { return false }
        if settings.isModeB { return slot == .bowlAll }
        if settings.includesSecondWeek { return slot == .bowl1 || slot == .bowl2 }
        return slot == .bowl1
    }

    static func weekChipSectionTitle(rules: GroupRules) -> String {
        rules.isBowlSeasonOnly ? "Contest" : "Week"
    }

    static func seasonStandingsSubtitle(rules: GroupRules, showBowlSegment: Bool) -> String {
        if rules.isBowlSeasonOnly {
            return "Bowl Bonanza standings"
        }
        if showBowlSegment {
            return "Bowl season standings"
        }
        return "Season standings"
    }

    /// Late-join disclaimer for members who joined after the contest began — not commissioners or on-time joiners.
    static func showsLateJoinBanner(
        rules: GroupRules,
        week: WeekSummary?,
        isCommissioner: Bool,
        memberJoinedAt: Date?,
        now: Date = Date()
    ) -> Bool {
        guard rules.isBowlSeasonOnly else { return false }
        guard now >= CFBBowlSeason.catalogOpens() else { return false }
        guard !isCommissioner else { return false }
        guard let joinedAt = memberJoinedAt else { return false }
        return isLateJoinMember(joinedAt: joinedAt, week: week)
    }

    static func firstBowlKickoff(in week: WeekSummary?) -> Date? {
        guard let kickoffs = week?.gameKickoffs, !kickoffs.isEmpty else { return nil }
        return kickoffs.values.min()
    }

    static func isLateJoinMember(joinedAt: Date, week: WeekSummary?) -> Bool {
        if let firstKick = firstBowlKickoff(in: week), joinedAt > firstKick {
            return true
        }
        guard let week else { return false }
        switch week.status {
        case .locked, .scored:
            guard let lockedAt = week.lockedAt else { return false }
            return joinedAt > lockedAt
        case .picking:
            if let selectionCutoff = week.selectionDeadline, joinedAt > selectionCutoff {
                return true
            }
            return false
        case .selection:
            return false
        }
    }

    static func picksEmptyTitle(rules: GroupRules, now: Date = Date()) -> String {
        if rules.isBowlSeasonOnly, now < CFBBowlSeason.catalogOpens() {
            return "Bowl Bonanza opens soon"
        }
        return "No Active Week"
    }

    static func picksEmptyMessage(
        rules: GroupRules,
        surface: PicksSurface,
        now: Date = Date()
    ) -> String {
        if rules.isBowlSeasonOnly {
            if now < CFBBowlSeason.catalogOpens() {
                return "The bowl catalog unlocks after the CFP selection show. Your commissioner will open the slate when games are pickable."
            }
            if surface == .selections {
                return "Bowl Bonanza uses a commissioner slate. Pickems open once the slate is ready."
            }
            return "Your commissioner will open Bowl Bonanza when the slate is ready."
        }
        return surface == .selections
            ? "Join a league to start making Selections."
            : "Join a league to start making Pickems."
    }

    static func pickModeCreateFooter(pickMode: PickMode, bowlSeasonOnly: Bool) -> String {
        guard bowlSeasonOnly else { return pickMode.createFooter }
        switch pickMode {
        case .ats:
            return "Pick which team covers the posted line when a line is on the slate. Lines can appear as bowl matchups are added."
        case .straightUp:
            return "Pick the outright winner. Spreads stay hidden, and a tied game is a push."
        }
    }

    static func homeOverview(rules: GroupRules) -> HelpTopic {
        guard rules.isBowlSeasonOnly else { return PickemsHelp.homeOverview }
        return HelpTopic(
            id: "home.overview.bowlSeasonOnly",
            title: PickemsHelp.homeOverview.title,
            message: "Your command center for Bowl Bonanza. Scores refresh automatically through the postseason.",
            tips: [
                "Pull down to refresh scores and slate data.",
                "Tap Make Pickems to jump into Bowl Bonanza.",
                "Your slate games show Pickem results once games finish.",
            ]
        )
    }

    static func groupsOverview(rules: GroupRules) -> HelpTopic {
        guard rules.isBowlSeasonOnly else { return PickemsHelp.groupsOverview }
        return HelpTopic(
            id: "groups.overview.bowlSeasonOnly",
            title: PickemsHelp.groupsOverview.title,
            message: "Standings, invites, and chat for your bowl-season league.",
            tips: [
                "This league runs Bowl Bonanza only — there is no regular-season week list.",
                "Season standings are your full bowl postseason record.",
                "Rank is by most wins, not batting average.",
            ]
        )
    }

    static func picksOverview(rules: GroupRules, pickMode: PickMode) -> HelpTopic {
        guard rules.isBowlSeasonOnly else { return PickemsHelp.picksOverview(for: pickMode) }
        if pickMode == .straightUp {
            return HelpTopic(
                id: "picks.overview.bowlSeasonOnly.straightUp",
                title: "Pickems",
                message: "Make Straight Up Pickems on the bowl games your commissioner added to Bowl Bonanza.",
                tips: [
                    "Tap the team you think will win.",
                    "Games roll open with rolling lock — each Pickem locks at kickoff.",
                    "Spreads are hidden in this league.",
                ]
            )
        }
        return HelpTopic(
            id: "picks.overview.bowlSeasonOnly.ats",
            title: "Pickems",
            message: "Make spread Pickems on the bowl games your commissioner added. Lines appear on the slate as games are posted.",
            tips: [
                "Tap a team to pick the side you think covers when a line is shown.",
                "Games roll open with rolling lock — each Pickem locks at kickoff.",
                "A push is neither a win nor a loss.",
            ]
        )
    }

    static func heroSubtitleWeekFragment(week: WeekSummary, rules: GroupRules) -> String {
        if rules.isBowlSeasonOnly || CFBBowlSeason.isBowlWeek(week) {
            return CFBBowlSeason.userFacingWeekName(for: week)
        }
        return "Week \(week.weekNumber)"
    }
}