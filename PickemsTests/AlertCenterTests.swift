import Foundation
import FirebaseFirestore
import Testing
@testable import Pickems

struct AlertCenterTests {
    private let accountCreated = Date(timeIntervalSince1970: 1_700_000_000)
    private let groupId = "group-1"
    private let weekId = "2026-W6"
    private let gameId = "game-osu"

    private func message(
        id: String = "m1",
        publishedAt: Date = Date(timeIntervalSince1970: 1_800_000_000),
        sortPublishedAt: Date? = nil,
        minBuild: Int? = nil,
        maxBuild: Int? = nil,
        expiresAt: Date? = nil,
        deepLink: String? = nil
    ) -> AppMessage {
        AppMessage(
            id: id,
            title: "What's new",
            body: "Bowl Bonanza is in the app.",
            publishedAt: publishedAt,
            sortPublishedAt: sortPublishedAt ?? publishedAt,
            minBuild: minBuild,
            maxBuild: maxBuild,
            deepLink: deepLink,
            expiresAt: expiresAt
        )
    }

    private func notification(
        type: String,
        deepLink: String? = nil,
        groupId: String? = nil,
        weekId: String? = nil,
        gameId: String? = nil,
        read: Bool = false
    ) -> InboxNotification {
        InboxNotification(
            id: UUID().uuidString,
            type: type,
            prefType: nil,
            title: "Title",
            body: "Body",
            subtitle: nil,
            groupId: groupId,
            weekId: weekId,
            gameId: gameId,
            deepLink: deepLink,
            result: nil,
            createdAt: Date(),
            read: read
        )
    }

    @Test func minBuildHidesOlderBinaries() {
        let msg = message(minBuild: 500)
        #expect(!AlertCenterLogic.isMessageVisible(msg, currentBuild: 499))
        #expect(AlertCenterLogic.isMessageVisible(msg, currentBuild: 500))
    }

    @Test func maxBuildHidesNewerBinaries() {
        let msg = message(maxBuild: 500)
        #expect(!AlertCenterLogic.isMessageVisible(msg, currentBuild: 501))
        #expect(AlertCenterLogic.isMessageVisible(msg, currentBuild: 500))
    }

    @Test func expiresAtHidesPastAnnouncements() {
        let past = Date().addingTimeInterval(-3600)
        let msg = message(expiresAt: past)
        #expect(!AlertCenterLogic.isMessageVisible(msg, currentBuild: 1000, now: Date()))
    }

    @Test func newUserRuleSkipsPreAccountAnnouncementsForUnread() {
        let beforeAccount = accountCreated.addingTimeInterval(-60)
        let msg = message(publishedAt: beforeAccount)
        #expect(
            !AlertCenterLogic.isAppMessageUnread(
                msg,
                userCreatedAt: accountCreated,
                readMessageIds: []
            )
        )
    }

    @Test func messagesAfterAccountCreationCanBeUnread() {
        let afterAccount = accountCreated.addingTimeInterval(60)
        let msg = message(publishedAt: afterAccount)
        #expect(
            AlertCenterLogic.isAppMessageUnread(
                msg,
                userCreatedAt: accountCreated,
                readMessageIds: []
            )
        )
    }

    @Test func chatMessageTypeIsDeniedFromHistory() {
        #expect(!AlertCenterLogic.isNotificationVisible("chat_message"))
        #expect(AlertCenterLogic.isNotificationVisible("game_final"))
    }

    @Test func gameFinalHistoryRoutesToGame() {
        let row = notification(
            type: "game_final",
            deepLink: "pickems://league/\(groupId)/week/\(weekId)/game/\(gameId)",
            groupId: groupId,
            weekId: weekId,
            gameId: gameId
        )
        #expect(
            AlertCenterLogic.deepLinkAction(for: row)
                == .openGame(groupId: groupId, weekId: weekId, gameId: gameId)
        )
    }

    @Test func noPickHistoryRoutesToGameOrWeek() {
        let single = notification(
            type: "no_pick",
            groupId: groupId,
            weekId: weekId,
            gameId: gameId
        )
        #expect(
            AlertCenterLogic.deepLinkAction(for: single)
                == .openGame(groupId: groupId, weekId: weekId, gameId: gameId)
        )

        let combined = notification(type: "no_pick", groupId: groupId, weekId: weekId)
        #expect(
            AlertCenterLogic.deepLinkAction(for: combined)
                == .openWeekPickems(groupId: groupId, weekId: weekId)
        )
    }

    @Test func leadHistoryOpensLeaderboard() {
        let row = notification(
            type: "lead",
            deepLink: "pickems://league/\(groupId)/week/\(weekId)/leaderboard",
            groupId: groupId,
            weekId: weekId
        )
        #expect(
            AlertCenterLogic.deepLinkAction(for: row)
                == .openLeaderboard(groupId: groupId, weekId: weekId)
        )
    }

    @Test func deadlineReminderOpensPickems() {
        let row = notification(type: "deadline_reminder", groupId: groupId)
        #expect(AlertCenterLogic.deepLinkAction(for: row) == .openPickems(groupId: groupId))
    }

    @Test func coordinatorRoleOpensLeague() {
        let row = notification(type: "coordinator_role", groupId: groupId)
        #expect(AlertCenterLogic.deepLinkAction(for: row) == .openLeagues(groupId: groupId))
    }

    @Test func appMessageDeepLinkParsesURL() {
        let action = AlertCenterLogic.deepLinkAction(
            deepLinkString: "pickems://league/\(groupId)/week/\(weekId)/game/\(gameId)"
        )
        #expect(action == .openGame(groupId: groupId, weekId: weekId, gameId: gameId))
    }

    @Test func appMessageDeepLinkButtonTitleForGameRoute() {
        let action = DeepLinkAction.openGame(groupId: groupId, weekId: weekId, gameId: gameId)
        #expect(AlertCenterLogic.appMessageDeepLinkButtonTitle(for: action) == "Open game")
    }

    @Test func appMessageDeepLinkButtonTitleForLeaderboardRoute() {
        let action = DeepLinkAction.openLeaderboard(groupId: groupId, weekId: weekId)
        #expect(AlertCenterLogic.appMessageDeepLinkButtonTitle(for: action) == "Open leaderboard")
    }

    @Test func appMessageDetailDateTextUsesAbbreviatedDateAndShortTime() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(
            year: 2026,
            month: 3,
            day: 15,
            hour: 14,
            minute: 30
        ))!
        let formatted = AlertCenterLogic.appMessageDetailDateText(date)
        #expect(formatted.contains("2026"))
        #expect(formatted.contains("15"))
    }

    @Test func unreadBadgeCountsBothSections() {
        let msgs = [message(), message(id: "m2")]
        let notes = [
            notification(type: "week_scored", read: false),
            notification(type: "game_final", read: true),
        ]
        let total = AlertCenterLogic.totalUnreadCount(
            messages: msgs,
            notifications: notes,
            currentBuild: 10_000,
            userCreatedAt: accountCreated,
            readMessageIds: ["m2"],
            now: Date(timeIntervalSince1970: 1_900_000_000)
        )
        #expect(total == 2)
    }

    @Test func unreadBadgeIsZeroWhenEverythingRead() {
        let msgs = [message()]
        let notes = [notification(type: "game_final", read: true)]
        let total = AlertCenterLogic.totalUnreadCount(
            messages: msgs,
            notifications: notes,
            currentBuild: 10_000,
            userCreatedAt: accountCreated.addingTimeInterval(-10_000),
            readMessageIds: ["m1"]
        )
        #expect(total == 0)
    }

    @Test func notificationMarkReadPayloadOnlyTouchesAllowedFields() {
        let payload = AlertCenterLogic.notificationMarkReadPayload()
        #expect(Set(payload.keys) == ["read", "readAt"])
        #expect(payload["read"] as? Bool == true)
        #expect(payload["readAt"] is FieldValue)
    }

    @Test func appMessageReadPayloadOnlyContainsReadAt() {
        let payload = AlertCenterLogic.appMessageReadPayload()
        #expect(Set(payload.keys) == ["readAt"])
        #expect(payload["readAt"] is FieldValue)
    }

    @Test func denylistedChatRowsDropOutOfVisibleNotifications() {
        let rows = [
            notification(type: "chat_message"),
            notification(type: "week_scored"),
        ]
        #expect(AlertCenterLogic.visibleNotifications(rows).count == 1)
        #expect(AlertCenterLogic.visibleNotifications(rows).first?.type == "week_scored")
    }

    @Test func sortAppMessagesByPublishedAtDescending() {
        let older = message(id: "old", publishedAt: Date(timeIntervalSince1970: 100))
        let newer = message(id: "new", publishedAt: Date(timeIntervalSince1970: 200))
        let sorted = AlertCenterLogic.sortAppMessagesByPublishedAt([older, newer])
        #expect(sorted.map(\.id) == ["new", "old"])
    }

    @Test func sortPutsMissingPublishedAtLast() {
        let missing = AppMessage(
            id: "missing",
            title: "T",
            body: "B",
            publishedAt: Date(timeIntervalSince1970: 999),
            sortPublishedAt: nil,
            minBuild: nil,
            maxBuild: nil,
            deepLink: nil,
            expiresAt: nil
        )
        let dated = message(id: "dated", publishedAt: Date(timeIntervalSince1970: 100))
        let sorted = AlertCenterLogic.sortAppMessagesByPublishedAt([missing, dated])
        #expect(sorted.map(\.id) == ["dated", "missing"])
    }

    @Test func toolbarUnreadBadgeTextFormatsCounts() {
        #expect(AlertCenterLogic.toolbarUnreadBadgeText(for: 0) == nil)
        #expect(AlertCenterLogic.toolbarUnreadBadgeText(for: 1) == "1")
        #expect(AlertCenterLogic.toolbarUnreadBadgeText(for: 29) == "29")
        #expect(AlertCenterLogic.toolbarUnreadBadgeText(for: 99) == "99")
        #expect(AlertCenterLogic.toolbarUnreadBadgeText(for: 100) == "99+")
    }

    @Test func notificationsSectionMarkAllFollowsUnreadState() {
        let unreadRows = [
            notification(type: "week_scored", read: false),
            notification(type: "game_final", read: true),
        ]
        #expect(AlertCenterLogic.notificationsSectionShowsMarkAll(unreadRows))
        let readRows = [notification(type: "game_final", read: true)]
        #expect(!AlertCenterLogic.notificationsSectionShowsMarkAll(readRows))
    }

    @Test func appMessagesSectionMarkAllFollowsUnreadState() {
        let msg = message()
        let readIds: Set<String> = []
        #expect(
            AlertCenterLogic.appMessagesSectionShowsMarkAll(
                messages: [msg],
                currentBuild: 10_000,
                userCreatedAt: accountCreated,
                readMessageIds: readIds,
                now: Date(timeIntervalSince1970: 1_900_000_000)
            )
        )
        #expect(
            !AlertCenterLogic.appMessagesSectionShowsMarkAll(
                messages: [msg],
                currentBuild: 10_000,
                userCreatedAt: accountCreated,
                readMessageIds: ["m1"],
                now: Date(timeIntervalSince1970: 1_900_000_000)
            )
        )
    }

    @Test func markAllReadClearsToolbarBadgeCount() {
        let msgs = [message()]
        var notes = [notification(type: "week_scored", read: false)]
        let before = AlertCenterLogic.totalUnreadCount(
            messages: msgs,
            notifications: notes,
            currentBuild: 10_000,
            userCreatedAt: accountCreated,
            readMessageIds: [],
            now: Date(timeIntervalSince1970: 1_900_000_000)
        )
        #expect(before == 2)
        notes = notes.map { $0.markedRead() }
        let after = AlertCenterLogic.totalUnreadCount(
            messages: msgs,
            notifications: notes,
            currentBuild: 10_000,
            userCreatedAt: accountCreated,
            readMessageIds: ["m1"],
            now: Date(timeIntervalSince1970: 1_900_000_000)
        )
        #expect(after == 0)
        #expect(AlertCenterLogic.toolbarUnreadBadgeText(for: after) == nil)
    }

    private var bowlCatalogOpenDay: Date {
        var eastern = Calendar(identifier: .gregorian)
        eastern.timeZone = TimeZone(identifier: "America/New_York")!
        return eastern.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 16))!
    }

    private var beforeBowlCatalog: Date {
        var eastern = Calendar(identifier: .gregorian)
        eastern.timeZone = TimeZone(identifier: "America/New_York")!
        return eastern.date(from: DateComponents(year: 2026, month: 10, day: 1))!
    }

    @Test func showsBowlExplainerEntryInBowlContext() {
        let rules = GroupRules.bowlSeasonOnly()
        #expect(
            AlertCenterLogic.showsBowlExplainerEntry(
                rules: rules,
                referenceWeek: nil,
                currentWeek: nil,
                now: bowlCatalogOpenDay
            )
        )
    }

    @Test func showsBowlExplainerEntryHiddenOutsideBowlContext() {
        let rules = GroupRules.default
        #expect(
            !AlertCenterLogic.showsBowlExplainerEntry(
                rules: rules,
                referenceWeek: nil,
                currentWeek: nil,
                now: beforeBowlCatalog
            )
        )
        #expect(
            !AlertCenterLogic.showsBowlExplainerEntry(
                rules: nil,
                referenceWeek: nil,
                currentWeek: nil,
                now: bowlCatalogOpenDay
            )
        )
    }

    @Test func bowlExplainerEntryDoesNotIncreaseUnreadCounts() {
        let rules = GroupRules.bowlSeasonOnly()
        let shows = AlertCenterLogic.showsBowlExplainerEntry(
            rules: rules,
            referenceWeek: nil,
            currentWeek: nil,
            now: bowlCatalogOpenDay
        )
        #expect(shows)
        let unread = AlertCenterLogic.totalUnreadCount(
            messages: [],
            notifications: [],
            currentBuild: 10_000,
            userCreatedAt: accountCreated,
            readMessageIds: [],
            now: bowlCatalogOpenDay
        )
        #expect(unread == 0)
    }

    @Test func appMessagesMarkAllHiddenWhenOnlyBowlExplainerShows() {
        let rules = GroupRules.bowlSeasonOnly()
        #expect(
            AlertCenterLogic.showsBowlExplainerEntry(
                rules: rules,
                referenceWeek: nil,
                currentWeek: nil,
                now: bowlCatalogOpenDay
            )
        )
        #expect(
            !AlertCenterLogic.appMessagesSectionShowsMarkAll(
                messages: [],
                currentBuild: 10_000,
                userCreatedAt: accountCreated,
                readMessageIds: [],
                now: bowlCatalogOpenDay
            )
        )
    }

    @Test func sectionUnavailableIsPerCollection() {
        #expect(AlertCenterLogic.sectionUnavailable(
            .appMessages,
            appMessagesUnavailable: true,
            notificationsUnavailable: false
        ))
        #expect(!AlertCenterLogic.sectionUnavailable(
            .notifications,
            appMessagesUnavailable: true,
            notificationsUnavailable: false
        ))
        #expect(AlertCenterLogic.sectionUnavailable(
            .notifications,
            appMessagesUnavailable: false,
            notificationsUnavailable: true
        ))
        #expect(!AlertCenterLogic.sectionUnavailable(
            .appMessages,
            appMessagesUnavailable: false,
            notificationsUnavailable: true
        ))
    }
}