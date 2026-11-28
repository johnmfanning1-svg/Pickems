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
    private static let lateJoinBannerDismissedKey = "pickems.bowlLateJoinBannerDismissed"

    static func isLateJoinBannerDismissed(groupId: String) -> Bool {
        let set = UserDefaults.standard.stringArray(forKey: lateJoinBannerDismissedKey) ?? []
        return set.contains(groupId)
    }

    static func dismissLateJoinBanner(groupId: String) {
        var set = UserDefaults.standard.stringArray(forKey: lateJoinBannerDismissedKey) ?? []
        guard !set.contains(groupId) else { return }
        set.append(groupId)
        UserDefaults.standard.set(set, forKey: lateJoinBannerDismissedKey)
    }

    /// Full-season leagues with a separate bowl segment; bowl-only uses one contest.
    static func showsBowlLeaderboardSegment(rules: GroupRules) -> Bool {
        guard !rules.isBowlSeasonOnly else { return false }
        return CFBBowlSeason.Settings.resolved(from: rules).isConfigured
    }

    /// Bowl-only chip bars show only the single `2026-BOWL` contest (never BOWL1/BOWL2).
    static func memberWeekChips(from weeks: [WeekSummary], rules: GroupRules) -> [WeekSummary] {
        guard rules.isBowlSeasonOnly else { return weeks }
        return weeks.filter { week in
            CFBBowlSeason.slot(for: week) == .bowlAll
        }
    }

    static func weekChipSectionTitle(rules: GroupRules) -> String {
        rules.isBowlSeasonOnly ? "Contest" : "Week"
    }

    static func seasonStandingsSubtitle(rules: GroupRules, showBowlSegment: Bool) -> String {
        if rules.isBowlSeasonOnly {
            return "Bowl Bonanza standings"
        }
        if showBowlSegment {
            return "Bowl season record (separate from regular season unless enabled)"
        }
        return "Season standings"
    }

    static func showsLateJoinBanner(
        rules: GroupRules,
        week: WeekSummary?,
        now: Date = Date()
    ) -> Bool {
        guard rules.isBowlSeasonOnly else { return false }
        guard now >= CFBBowlSeason.catalogOpens() else { return false }
        guard let week else { return true }
        switch week.status {
        case .picking, .locked, .scored:
            return true
        case .selection:
            return now >= CFBBowlSeason.catalogOpens()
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

    static func homeOverview(rules: GroupRules, pickMode: PickMode) -> HelpTopic {
        guard rules.isBowlSeasonOnly else { return PickemsHelp.homeOverview }
        _ = pickMode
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