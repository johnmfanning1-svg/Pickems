import Foundation

struct HelpTopic: Identifiable, Equatable {
    let id: String
    let title: String
    let message: String
    let tips: [String]

    init(id: String, title: String, message: String, tips: [String] = []) {
        self.id = id
        self.title = title
        self.message = message
        self.tips = tips
    }
}

enum PickemsHelp {
    // MARK: - Home

    static let homeOverview = HelpTopic(
        id: "home.overview",
        title: "Home",
        message: "Your command center for the current CFB week. Scores refresh automatically on game days.",
        tips: [
            "The board opens on Top 25. Swipe the chips for My Picks, Group, All, Power 4, or a conference.",
            "Pull down to refresh scores and week data.",
            "Tap Make Selections or Make Pickems to jump to this week's action.",
            "Your slate games show Pickem results once games finish."
        ]
    )

    static let liveScores = HelpTopic(
        id: "home.liveScores",
        title: "Live Scores",
        message: "Game data comes from ESPN. Spreads are locked when your commissioner builds the slate.",
        tips: [
            "Your Slate highlights games on your slate this week.",
            "Green checkmarks mean your Pickem won.",
            "A Locked pill marks the Pickems line used for scoring. Current / Closing line is Vegas for reference only — tap the info button for details.",
            "Straight Up leagues hide the line on slate games — scoring is the outright winner."
        ]
    )

    static let weekStatus = HelpTopic(
        id: "home.weekStatus",
        title: "Week Status",
        message: "Each week moves through phases from building the slate to scoring Pickems.",
        tips: [
            "Selection — members or commissioner choose games.",
            "Pickems — everyone submits Pickems.",
            "Locked — games are in progress; Pickems are final.",
            "Scored — all games finished; standings updated."
        ]
    )

    static let standingsPreview = HelpTopic(
        id: "home.standings",
        title: "Standings Preview",
        message: "Shows the top three players for the current week. Full rankings live on the Leagues tab.",
        tips: ["Batting average is wins ÷ (wins + losses)."]
    )

    // MARK: - Picks

    static let picksOverview = HelpTopic(
        id: "picks.overview",
        title: "Pickems",
        message: "Make your weekly Pickems against the slate your league selected.",
        tips: [
            "Tap a team to select them.",
            "Submit before the deadline shown at the top.",
            "Draft Pickems save automatically as you tap.",
            "Pickems stay locked until Selections are done or the Selection deadline passes.",
            "See who's in shows how many Pickems each member has made — not who they picked.",
            "After Pickems lock, this tab shows the league chart. Expand Your Pickems to review your own picks."
        ]
    )

    static func picksOverview(for pickMode: PickMode) -> HelpTopic {
        guard pickMode == .straightUp else { return picksOverview }
        return HelpTopic(
            id: "picks.overview.straightUp",
            title: "Pickems",
            message: "Make your weekly Straight Up Pickems against the slate your league selected.",
            tips: [
                "Tap the team you think will win the game.",
                "Spreads are hidden in this league — a tied game is a push.",
                "Submit before the deadline shown at the top.",
                "Draft Pickems save automatically as you tap.",
                "After Pickems lock, this tab shows the league chart. Expand Your Pickems to review your own picks."
            ]
        )
    }

    static let leaguePickems = HelpTopic(
        id: "picks.leagueBoard",
        title: "League Pickems",
        message: "Once Pickems lock, everyone can see the chart: games as rows, members as columns. Colors update as games go.",
        tips: [
            "Before lock, this screen shows a countdown — picks stay hidden.",
            "On a rolling-lock league, each game's row unlocks on the chart at that game's kickoff.",
            "An asterisk next to a team means that team is favored — the spread applies to them.",
            "A Locked pill is the Pickems line used for scoring. Current / Closing line is Vegas for reference only.",
            "Tap the expand arrows to view the chart fullscreen in landscape.",
            "Comfortable and Dense control how much of the chart fits on screen.",
            "Your column stays pinned next to Game while you scroll other members.",
            "Gray cells are pushes — the spread landed exactly. They are neither a win nor a loss.",
            "Tap a member on the league leaderboard to compare your picks with theirs. If this week isn’t public yet, browse previous weeks from the top of that screen.",
            "After lock, open Season History to browse a week's chart, or Season Ledger for the full season record."
        ]
    )

    static func leaguePickems(for pickMode: PickMode) -> HelpTopic {
        guard pickMode == .straightUp else { return leaguePickems }
        return HelpTopic(
            id: "picks.leagueBoard.straightUp",
            title: "League Pickems",
            message: "Once Pickems lock, everyone can see the chart: games as rows, members as columns. Colors update as games go.",
            tips: [
                "Before lock, this screen shows a countdown — picks stay hidden.",
                "On a rolling-lock league, each game's row unlocks on the chart at that game's kickoff.",
                "This league is Straight Up — spreads are hidden and a tied game is a push.",
                "Tap the expand arrows to view the chart fullscreen in landscape.",
                "Your column stays pinned next to Game while you scroll other members.",
                "Tap a member on the league leaderboard to compare your picks with theirs.",
                "After lock, open Season History for a week's chart or Season Ledger for the full season record."
            ]
        )
    }

    static let seasonHistory = HelpTopic(
        id: "picks.seasonHistory",
        title: "Season History",
        message: "Browse locked and scored weeks as league Pickems charts. Choose a week to see how everyone picked.",
        tips: [
            "Your record for that week sits above the chart.",
            "Weeks that have not locked yet show a countdown instead of an empty chart.",
            "Tap expand to view the chart fullscreen in landscape.",
        ]
    )

    static let seasonLedger = HelpTopic(
        id: "picks.seasonLedger",
        title: "Season Ledger",
        message: "League-wide season record: Summary shows each member's wins and losses by week; Detailed shows every game and pick.",
        tips: [
            "Summary highlights the best week in green and a tied best week in gold.",
            "Games Back is based on season wins, not win–loss differential.",
            "Detailed uses colored pick chips — blue cells are pushes. Gray pushes on the live league chart are unchanged.",
            "Other members' picks stay hidden until each game locks.",
            "An asterisk marks the favored team — the spread applies to that team."
        ]
    )

    static let submissionStatus = HelpTopic(
        id: "picks.submissionStatus",
        title: "Who's in",
        message: "A count of how many Pickems each member has made this week, and whether they have submitted.",
        tips: [
            "Other members' actual picks stay hidden until lock — first kickoff, or each game's kickoff on a rolling league.",
            "Submitted means they locked in a full slate.",
            "In progress means they have started but have not submitted yet."
        ]
    )

    static let nominations = HelpTopic(
        id: "picks.nominations",
        title: "Selections",
        message: "Pick this week's games for your league. Already-selected games are greyed out with the member who chose them.",
        tips: [
            "Each member selects up to the league’s per-member limit.",
            "Pick every game you still owe, then Save. We’ll check that nobody claimed one while you were choosing.",
            "Clear a Selection before the deadline, then pick a replacement.",
            "Pickems do not open just because the slate is full — wait for the deadline or a commissioner lock-early."
        ]
    )

    static let commissionerSlate = HelpTopic(
        id: "picks.commissionerSlate",
        title: "Make Selections",
        message: "As commissioner, you choose every game for the league this week.",
        tips: [
            "Browse ESPN games, pick as many as you still need, then Save.",
            "Add games until you reach your games-per-week setting.",
            "Pickems lock at the earliest kickoff on the slate."
        ]
    )

    static let selectionDeadline = HelpTopic(
        id: "picks.selectionDeadline",
        title: "Selection Deadline",
        message: "Set when members must finish making Selections so there’s still time to make Pickems before kickoff.",
        tips: [
            "With a league default on, new weeks start with that deadline; change it here any time.",
            "After it passes, you can fill remaining games or open the week with fewer.",
            "Pickems still lock at the earliest slate kickoff, unless the commissioner turned on rolling lock."
        ]
    )

    static let spreadPicks = HelpTopic(
        id: "picks.spread",
        title: "Pickems",
        message: "Pick the team you think will cover the point spread — not necessarily who wins outright.",
        tips: [
            "Example: Ohio State -7 means OSU must win by more than 7.",
            "A Locked pill marks the Pickems line used for scoring. Current / Closing line is Vegas for reference only — tap the info button for details.",
            "Tap a selected team to clear that Pickem. The Selection (the game) stays on the slate.",
            "A push (exact spread) is neither a win nor a loss.",
            "You must make a Pickem on every open slate game before submitting.",
            "Comfortable and Dense control how many game cards fit on this screen.",
        ]
    )

    static func pickems(for pickMode: PickMode) -> HelpTopic {
        guard pickMode == .straightUp else { return spreadPicks }
        return HelpTopic(
            id: "picks.straightUp",
            title: "Straight Up Pickems",
            message: "Pick the team you think will win the game. Spreads are hidden in this league.",
            tips: [
                "Home or away — whoever scores more points wins the Pickem.",
                "A tied game is a push. Missed Pickems still count as a loss.",
                "Tap a selected team to clear that Pickem. The Selection (the game) stays on the slate.",
                "You must make a Pickem on every open slate game before submitting.",
                "Comfortable and Dense control how many game cards fit on this screen.",
            ]
        )
    }

    static let pickDeadline = HelpTopic(
        id: "picks.deadline",
        title: "Pickems Lock",
        message: "By default, Pickems lock at the start time of the earliest game on this week’s slate. Commissioners can switch the league to rolling lock so each game locks at its own kickoff.",
        tips: [
            "Entire slate at first kickoff freezes every pick when the first game starts.",
            "Rolling lock lets members keep picking later games after Thursday night starts. Those later picks stay hidden until that game kicks off.",
            "Commissioners set the lock mode in Commissioner Settings. It applies when the next week opens.",
            "Commissioners can lock remaining open games early, or reopen games that have not kicked off yet."
        ]
    )

    // MARK: - Groups

    static let groupsOverview = HelpTopic(
        id: "groups.overview",
        title: "Leagues",
        message: "Your private pick'em league. Switch leagues using the chips at the top. Selections and Pickems live on their own tabs.",
        tips: [
            "Share your invite code so friends can join — unless the commissioner locked invites to themselves.",
            "The summary card shows This Week and Season on their own rows, each with a record and a rank. A dash means no decided games yet.",
            "Toggle between weekly and season standings.",
            "View League Pickems opens the chart after lock, or a countdown until then.",
            "Week Recap has the recap, awards, and share for any week. Commissioners get a league recap they can tone, edit, and send to League chat.",
            "Rivalry compares your weekly record with another member.",
            "Dynasty opens champions and career records."
        ]
    )

    static let weekRecap = HelpTopic(
        id: "groups.weekRecap",
        title: "Week Recap",
        message: "The story of a week. Members see their own recap and Share Results. Commissioners see a league recap they can tone, edit, and send to League chat.",
        tips: [
            "The wheel is the same one on Selections and Pickems — Current marks this week.",
            "Awards fill in once games are final.",
            "Commissioners pick Moderate or Extremely edgy, then can edit the text. Send to League chat posts it for everyone; Text Message and Share to… still work outside the app."
        ]
    )

    static let inviteFriends = HelpTopic(
        id: "groups.invite",
        title: "Invite Friends",
        message: "Send your league's 4–8 character invite code. Friends join from onboarding or when they sign in.",
        tips: [
            "Only people with the code can join your private league.",
            "On a private league, the commissioner can turn on Only commissioner can invite so members ask them to share the code."
        ]
    )

    static let leaderboard = HelpTopic(
        id: "groups.leaderboard",
        title: "Leaderboard",
        message: "Rankings based on Pickem record. This Week resets each slate; Season is cumulative.",
        tips: [
            "W-L is wins and losses. No Pickem on a final slate game is a loss.",
            "Rank is by most wins, not batting average — a late joiner with a hot percentage does not jump people who have more wins.",
            "First place shows batting average. Everyone else shows games back of the leader.",
            "Tied This Week records wait for Rank in Commissioner Settings → Resolve Ties (Commissioner Override leagues).",
            "Leagues with more than 10 members show Full ranking under the This Week / Season picker, then the top 10.",
            "Tap another member to compare your Pickems with theirs. If this week isn’t public yet, you can still browse previous weeks."
        ]
    )

    static func leaderboard(for pickMode: PickMode) -> HelpTopic {
        guard pickMode == .straightUp else { return leaderboard }
        return HelpTopic(
            id: "groups.leaderboard.straightUp",
            title: "Leaderboard",
            message: "Rankings based on Straight Up Pickem record. This Week resets each slate; Season is cumulative.",
            tips: [
                "W-L is outright wins and losses. A tied game is a push. No Pickem on a final slate game is a loss.",
                "Rank is by most wins, not batting average — a late joiner with a hot percentage does not jump people who have more wins.",
                "First place shows batting average. Everyone else shows games back of the leader.",
                "Tied This Week records wait for a commissioner tap in Commissioner Settings → Resolve Ties (Commissioner Override leagues).",
                "Tap another member to compare your Pickems with theirs."
            ]
        )
    }

    static let commissionerSettings = HelpTopic(
        id: "groups.commissioner",
        title: "Commissioner Settings",
        message: "Choose either Selections-per-member or games-per-week — not both.",
        tips: [
            "League type (ATS or Straight Up) lives in Scoring. Before Selections start it applies to this week. Once Selections start you choose this week or next week. Once Pickems open it starts next week.",
            "Commissioner Selects: set total games per week and build the slate yourself.",
            "In member mode, set a default Selection deadline here or override individual weeks in This Week.",
            "Pickems Lock chooses entire-slate lock at first kickoff, or rolling lock at each game.",
            "On a private league, Only commissioner can invite hides Invite Friends for members.",
            "List in Browse puts the league on the Browse screen. Anyone signed in can join. You can choose that when you create the league, or here.",
            "This Week’s chip bar picks which week you admin. It also switches Selections and Pickems.",
            "Resolve Ties appears after this week is scored when two or more people have the same number of wins. Head-to-Head leagues skip that — the slate breaks ties."
        ]
    )

    static let commissionerCloseSeason = HelpTopic(
        id: "groups.commissioner.closeSeason",
        title: "Close Season",
        message: "Archives final standings for the season year and resets everyone’s season W–L. This cannot be undone.",
        tips: [
            "Auto-close also runs mid-January via Cloud Functions.",
            "Delete League stays in the Members sheet."
        ]
    )

    static let commissionerWeeklyDefaults = HelpTopic(
        id: "groups.commissioner.weeklyDefaults",
        title: "Weekly defaults",
        message: "Defaults for new weeks: who selects games, Selection counts, veto, default Selection deadline, and Pickems lock mode.",
        tips: [
            "Rolling lock applies immediately when you switch — you choose this week or next.",
            "Late Pickems and penalties apply only when lock mode is not rolling."
        ]
    )

    static let tieBreaker = HelpTopic(
        id: "groups.tieBreaker",
        title: "Ties",
        message: "Choose how equal records rank. Commissioner Override waits for Rank after the week is scored. Head-to-Head uses this week’s slate automatically.",
        tips: [
            "Resolve Ties shows each deadlock — tap Rank, then drag to set This Week order.",
            "Use This Week’s chips to open a scored week if you need to break a past tie.",
            "That ranking is for this week only. Next week starts clean.",
            "Head-to-Head leagues never see Resolve Ties.",
            "Confidence pick (2x one game) is a separate scoring rule, not a tie-break."
        ]
    )

    // MARK: - Profile

    static let profileOverview = HelpTopic(
        id: "profile.overview",
        title: "Profile",
        message: "Manage your name, unique username, team theme, leagues, and notification preferences.",
        tips: [
            "First and last name identify your account; username is what friends see in leagues.",
            "Usernames must be unique (letters, numbers, underscore).",
            "Push alerts cover Selection and Pickems deadlines — toggle each in Profile, or change iOS permission in Settings.",
            "Home Screen widget and Live Activities follow the league you're viewing. Pin one under Home Screen & Live Activity to keep them on that league."
        ]
    )

    static let widgetAndLiveActivity = HelpTopic(
        id: "profile.widgetLiveActivity",
        title: "Home Screen & Live Activity",
        message: "Follow current league keeps the Home Screen widget and lock-screen Live Activity on the league you're viewing. Pick a league to pin them while you browse other leagues. The Live Activity lists your picks, the score, and whether each one is covering.",
        tips: [
            "Follow current league is the default. The widget and Live Activity update as soon as you switch leagues.",
            "Pin a league when the widget should stay there while you look at another league.",
            "The lock screen shows your teams only — never anyone else's picks.",
            "If you leave the pinned league, Pickems follows the league you're viewing, or another league you're in."
        ]
    )

    static let notifications = HelpTopic(
        id: "profile.notifications",
        title: "Notifications",
        message: "Open Notification settings to choose which alerts you get. Set account defaults, then override them per league. Commissioner deadline nudges only appear for leagues you run.",
        tips: [
            "All leagues (defaults) applies to every membership until a league override is set.",
            "Open a league in the picker to change alerts for that league only.",
            "Commissioner deadline alerts show only when you are commissioner of the selected league — or as defaults if you run at least one.",
            "Muting chat in a league thread also turns off chat pushes for that league."
        ]
    )

    // MARK: - Onboarding

    static let createGroup = HelpTopic(
        id: "onboarding.create",
        title: "Create a League",
        message: "You'll be the commissioner. Choose Private to keep it invite-only, or Public to list it in Browse so anyone can join.",
        tips: [
            "Choose Full season or Bowl season only under Season format when the postseason window is open.",
            "Bowl season only jumps straight to Bowl Bonanza with every bowl game — great for quick postseason leagues.",
            "Choose Against the Spread or Straight Up when you create the league. You can change it later in Commissioner Settings → Scoring.",
            "You can configure slate size and other rules after creating the league.",
            "List in Browse can also be changed later in Commissioner Settings.",
        ]
    )

    static let joinGroup = HelpTopic(
        id: "onboarding.join",
        title: "Join a League",
        message: "Enter the 4–8 character invite code from your commissioner.",
        tips: [
            "Codes are case-insensitive.",
            "Ask your commissioner to tap Invite Friends on the Leagues tab.",
            "Tap Browse to see public leagues you can join without a code. Private leagues are not listed."
        ]
    )
}

enum SelectionPhaseCopy {
    static let confirmSubmit =
        "You can still remove a Selection and pick a different game until the Selection deadline."

    static let swapHint =
        "Want a different game? Remove one below, then tap Select Games."

    static func submittedCaption(gameCount: Int, week: WeekSummary) -> String {
        let games = "\(gameCount) game\(gameCount == 1 ? "" : "s")"
        if let deadline = week.selectionDeadline {
            return "Your \(games) \(gameCount == 1 ? "is" : "are") in. Tap Edit Selections to swap games until \(PickDeadlineCalculator.lockTimeLabel(for: deadline))."
        }
        return "Your \(games) \(gameCount == 1 ? "is" : "are") in. Tap Edit Selections to swap games until the Selection deadline."
    }

    static func memberDeadlineBanner(hasSelections: Bool, deadline: Date, deadlinePassed: Bool) -> String {
        if deadlinePassed {
            return "Selection deadline passed. Waiting on your commissioner to open the week."
        }
        if hasSelections {
            return "You can swap Selections until \(PickDeadlineCalculator.lockTimeLabel(for: deadline))."
        }
        return "Select by \(PickDeadlineCalculator.lockTimeLabel(for: deadline))."
    }
}
