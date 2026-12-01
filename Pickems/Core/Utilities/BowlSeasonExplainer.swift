import Foundation

/// One-time Bowl Season education sheet: copy, persistence, and auto-present policy.
enum BowlSeasonExplainer {
    static let sheetNavigationTitle = "How Bowl Season works"
    static let reopenControlTitle = "How Bowl Season works"
    static let ctaTitle = "Got it"

    struct ContestCard: Equatable, Identifiable {
        let id: String
        let title: String
        let body: String
    }

    struct Content: Equatable {
        let title: String
        let intro: String
        let contestCards: [ContestCard]
        let picksCardTitle: String
        let picksCardBody: String
        let standingsLine: String
        let optionalArmyNavyLine: String?
        let ctaTitle: String
    }

    struct AutoPresentContext: Equatable {
        var userId: String?
        var needsOnboarding: Bool
        var groupsLoaded: Bool
        var rules: GroupRules?
        var referenceWeek: WeekSummary?
        var currentWeek: WeekSummary?
        var now: Date
    }

    // MARK: - Persistence

    static func seenKey(userId: String, seasonYear: Int) -> String {
        "pickems.bowlExplainerSeen.\(userId).\(seasonYear)"
    }

    static func isSeen(userId: String, seasonYear: Int, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: seenKey(userId: userId, seasonYear: seasonYear))
    }

    static func markSeen(userId: String, seasonYear: Int, defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: seenKey(userId: userId, seasonYear: seasonYear))
    }

    // MARK: - Presentation policy

    static func isBowlContextRelevant(
        rules: GroupRules,
        referenceWeek: WeekSummary?,
        currentWeek: WeekSummary?,
        now: Date = Date()
    ) -> Bool {
        let settings = rules.effectiveBowlSeason
        guard settings.isConfigured else { return false }
        if rules.isBowlSeasonOnly { return true }
        let week = referenceWeek ?? currentWeek
        if let week, CFBBowlSeason.isBowlWeek(week) { return true }
        return now >= CFBBowlSeason.catalogOpens()
    }

    static func showsReopenControl(
        rules: GroupRules,
        referenceWeek: WeekSummary?,
        currentWeek: WeekSummary?,
        now: Date = Date()
    ) -> Bool {
        isBowlContextRelevant(
            rules: rules,
            referenceWeek: referenceWeek,
            currentWeek: currentWeek,
            now: now
        )
    }

    static func shouldAutoPresent(_ context: AutoPresentContext, defaults: UserDefaults = .standard) -> Bool {
        guard let userId = context.userId else { return false }
        guard !context.needsOnboarding else { return false }
        guard context.groupsLoaded else { return false }
        guard let rules = context.rules else { return false }

        let settings = rules.effectiveBowlSeason
        guard settings.isConfigured else { return false }

        let seasonYear = CFBBowlSeason.canonicalSeasonYear(containing: context.now)
        guard !isSeen(userId: userId, seasonYear: seasonYear, defaults: defaults) else { return false }

        guard isBowlContextRelevant(
            rules: rules,
            referenceWeek: context.referenceWeek,
            currentWeek: context.currentWeek,
            now: context.now
        ) else { return false }

        if !rules.isBowlSeasonOnly {
            let week = context.referenceWeek ?? context.currentWeek
            let catalogOpen = context.now >= CFBBowlSeason.catalogOpens()
            let onBowlWeek = week.map { CFBBowlSeason.isBowlWeek($0) } ?? false
            if !catalogOpen, !onBowlWeek { return false }
        }

        return true
    }

    // MARK: - Copy

    static func makeContent(rules: GroupRules, pickMode: PickMode, now: Date = Date()) -> Content {
        let settings = rules.effectiveBowlSeason
        let intro = introText(rules: rules, settings: settings)
        let contestCards = contestCards(rules: rules, settings: settings)
        let picksBody = picksCardBody(rules: rules, pickMode: pickMode)
        let standings = standingsLine(rules: rules, settings: settings)
        let armyNavy = rules.isBowlSeasonOnly ? nil : armyNavyLine

        return Content(
            title: sheetNavigationTitle,
            intro: intro,
            contestCards: contestCards,
            picksCardTitle: "How picks work",
            picksCardBody: picksBody,
            standingsLine: standings,
            optionalArmyNavyLine: armyNavy,
            ctaTitle: ctaTitle
        )
    }

    private static func introText(rules: GroupRules, settings: CFBBowlSeason.Settings) -> String {
        if rules.isBowlSeasonOnly || settings.isModeB {
            if hasResolvedPool(settings) {
                return "This league's postseason is one contest: Bowl Bonanza. You pick the bowl games on the slate, including the College Football Playoff as those games are added."
            }
            return "This league's postseason is one contest: Bowl Bonanza. You pick the bowl games on the slate, including the College Football Playoff as those games are added."
        }
        if settings.includesSecondWeek {
            return "This league splits the postseason into two contests."
        }
        return "This league's postseason is Bowl Bonanza — a commissioner-built slate of bowl games."
    }

    private static func contestCards(rules: GroupRules, settings: CFBBowlSeason.Settings) -> [ContestCard] {
        if rules.isBowlSeasonOnly || settings.isModeB {
            let body = modeBContestBody(settings: settings)
            return [
                ContestCard(
                    id: "bowl-bonanza",
                    title: CFBBowlSeason.userFacingBowlWeekName,
                    body: body
                ),
            ]
        }

        let bonanzaBody =
            "Bowl Bonanza covers the earlier bowl games (December into New Year's Day). Your commissioner sets that slate."
        if settings.includesSecondWeek {
            return [
                ContestCard(id: "bowl-bonanza", title: CFBBowlSeason.userFacingBowlWeekName, body: bonanzaBody),
                ContestCard(
                    id: "ny6-cfp",
                    title: CFBBowlSeason.userFacingBowl2WeekName,
                    body:
                        "New Year's Six & CFP is the second contest (January 2 onward): the New Year's Six bowls and the College Football Playoff games on the slate."
                ),
            ]
        }

        return [
            ContestCard(
                id: "bowl-bonanza",
                title: CFBBowlSeason.userFacingBowlWeekName,
                body:
                    "After the December 6 selection show, your commissioner sets the Bowl Bonanza slate. You make Pickems on those games. Each Pickem locks at kickoff."
            ),
        ]
    }

    private static func modeBContestBody(settings: CFBBowlSeason.Settings) -> String {
        if hasResolvedPool(settings), let pool = settings.pool {
            var lines = ["Your commissioner chose which bowls appear on Bowl Bonanza."]
            switch pool.playoffInclusion {
            case .all:
                lines.append("CFP games are included as they are scheduled.")
            case .none:
                lines.append("CFP games are not part of this league's slate.")
            }
            lines.append(
                "The slate opens after the CFP selection show (December 6). Later CFP matchups show up as they are scheduled — you don't wait for a new week."
            )
            return lines.joined(separator: " ")
        }
        return """
            Every FBS bowl and the full CFP bracket live in Bowl Bonanza. The slate opens after the CFP selection show (December 6). Later CFP matchups show up as they are scheduled — you don't wait for a new week.
            """
    }

    private static func hasResolvedPool(_ settings: CFBBowlSeason.Settings) -> Bool {
        settings.bowlPoolEnabled && settings.pool != nil
    }

    private static func picksCardBody(rules: GroupRules, pickMode: PickMode) -> String {
        let lockLead =
            "Each Pickem locks at that game's kickoff, so you can keep picking later games after earlier ones start. Later picks stay hidden until that game kicks off."
        let tbd =
            "If a matchup still says 'Teams not set yet,' wait until both teams are official."
        let modeTail: String
        switch pickMode {
        case .ats:
            modeTail =
                "Pick the side you think covers the posted line. A push is neither a win nor a loss."
        case .straightUp:
            modeTail = "Pick the outright winner. Spreads stay hidden. A tied game is a push."
        }
        let splitNote: String
        let settings = rules.effectiveBowlSeason
        if !rules.isBowlSeasonOnly, !settings.isModeB, settings.includesSecondWeek {
            splitNote = " Each contest has its own week chip and locks per game at kickoff."
        } else {
            splitNote = ""
        }
        return [lockLead, modeTail, tbd].joined(separator: " ") + splitNote
    }

    private static func standingsLine(rules: GroupRules, settings: CFBBowlSeason.Settings) -> String {
        if rules.isBowlSeasonOnly {
            return "Standings are your full Bowl Bonanza record, ranked by most wins."
        }
        if settings.countsTowardSeasonStandings {
            return "Bowl Bonanza results count toward season standings."
        }
        return "Bowl Bonanza has its own standings segment and does not count toward the regular-season total."
    }

    private static let armyNavyLine = "Army–Navy stays on Week 15, not on Bowl Bonanza."

    /// Collects user-visible strings from every representative rules variant (for tests).
    static func allSampleCopyStrings() -> [String] {
        var samples: [Content] = []

        samples.append(makeContent(rules: .bowlSeasonOnly(), pickMode: .ats))
        samples.append(makeContent(rules: .bowlSeasonOnly(), pickMode: .straightUp))

        var modeB = GroupRules.default
        modeB.bowlSeason = .modeBEveryBowlGame
        samples.append(makeContent(rules: modeB, pickMode: .ats))
        modeB.bowlSeason?.countsTowardSeasonStandings = true
        samples.append(makeContent(rules: modeB, pickMode: .ats))

        var modeBPool = modeB
        modeBPool.bowlSeason?.bowlPoolEnabled = true
        modeBPool.bowlSeason?.pool = CFBBowlPlayoff.PoolRules(
            nonPlayoffEventIds: ["e1"],
            playoffInclusion: .all
        )
        samples.append(makeContent(rules: modeBPool, pickMode: .ats))
        modeBPool.bowlSeason?.pool?.playoffInclusion = .none
        samples.append(makeContent(rules: modeBPool, pickMode: .ats))

        var modeA = GroupRules.default
        modeA.bowlSeason = CFBBowlSeason.Settings(
            mode: .modeA,
            isEnabled: true,
            pickCount: 10,
            countsTowardSeasonStandings: false,
            includesSecondWeek: false,
            suggestedRollingLock: true
        )
        samples.append(makeContent(rules: modeA, pickMode: .ats))

        modeA.bowlSeason?.includesSecondWeek = true
        samples.append(makeContent(rules: modeA, pickMode: .straightUp))

        return samples.flatMap { contentStrings($0) }
    }

    private static func contentStrings(_ content: Content) -> [String] {
        var strings = [content.title, content.intro, content.picksCardTitle, content.picksCardBody, content.standingsLine, content.ctaTitle]
        strings.append(contentsOf: content.contestCards.flatMap { [$0.title, $0.body] })
        if let army = content.optionalArmyNavyLine { strings.append(army) }
        return strings
    }
}