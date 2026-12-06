import Foundation
import FirebaseFirestore

/// In-app Alert Center sections: admin announcements vs push history.
enum AlertCenterSection: String, CaseIterable, Identifiable, Sendable {
    case appMessages = "App Messages"
    case notifications = "Notifications"

    var id: String { rawValue }

    var emptyTitle: String {
        switch self {
        case .appMessages: return "No announcements yet"
        case .notifications: return "No alerts yet"
        }
    }

    var emptyMessage: String {
        switch self {
        case .appMessages:
            return "Product updates and news from the Pickems team will appear here."
        case .notifications:
            return "Deadline reminders, game results, and lead alerts you were eligible for show up here."
        }
    }
}

/// Broadcast announcement from `appMessages/{id}`.
struct AppMessage: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let body: String
    /// Display timestamp (`publishedAt` from Firestore, else `createdAt`, else distant past).
    let publishedAt: Date
    /// Raw `publishedAt` from Firestore; nil sorts last in the client.
    let sortPublishedAt: Date?
    let minBuild: Int?
    let maxBuild: Int?
    let deepLink: String?
    let expiresAt: Date?
}

/// Server-written push log at `users/{uid}/notifications/{id}`.
struct InboxNotification: Identifiable, Equatable, Sendable {
    let id: String
    let type: String
    let prefType: String?
    let title: String
    let body: String
    let subtitle: String?
    let groupId: String?
    let weekId: String?
    let gameId: String?
    let deepLink: String?
    let result: String?
    let createdAt: Date
    let read: Bool

    var isUnread: Bool { !read }

    func markedRead() -> InboxNotification {
        InboxNotification(
            id: id,
            type: type,
            prefType: prefType,
            title: title,
            body: body,
            subtitle: subtitle,
            groupId: groupId,
            weekId: weekId,
            gameId: gameId,
            deepLink: deepLink,
            result: result,
            createdAt: createdAt,
            read: true
        )
    }
}

enum AlertCenterLogic {
    /// v1: league chat pushes are not inbox rows (chat is the thread).
    static let notificationDenylist: Set<String> = ["chat_message"]

    /// Pinned App Messages row; not an `AppMessage` and never counted as unread.
    static let bowlExplainerEntrySubtitle = "Your league's bowl pool rules"

    static func showsBowlExplainerEntry(
        rules: GroupRules?,
        referenceWeek: WeekSummary?,
        currentWeek: WeekSummary?,
        now: Date = Date()
    ) -> Bool {
        guard let rules else { return false }
        return BowlSeasonExplainer.showsReopenControl(
            rules: rules,
            referenceWeek: referenceWeek,
            currentWeek: currentWeek,
            now: now
        )
    }

    static func isNotificationVisible(_ type: String) -> Bool {
        !notificationDenylist.contains(type)
    }

    /// Hides outside optional build window and after `expiresAt`.
    static func isMessageVisible(
        _ message: AppMessage,
        currentBuild: Int,
        now: Date = Date()
    ) -> Bool {
        if let expiresAt = message.expiresAt, expiresAt < now { return false }
        if let min = message.minBuild, currentBuild < min { return false }
        if let max = message.maxBuild, currentBuild > max { return false }
        return true
    }

    /// Brand-new accounts should not see a backlog as unread.
    static func isAppMessageUnread(
        _ message: AppMessage,
        userCreatedAt: Date,
        readMessageIds: Set<String>
    ) -> Bool {
        if readMessageIds.contains(message.id) { return false }
        if message.publishedAt < userCreatedAt { return false }
        return true
    }

    /// Client sort after a query without `orderBy` (nil `publishedAt` last).
    static func sortAppMessagesByPublishedAt(_ messages: [AppMessage]) -> [AppMessage] {
        messages.sorted { lhs, rhs in
            switch (lhs.sortPublishedAt, rhs.sortPublishedAt) {
            case (nil, nil):
                return lhs.id < rhs.id
            case (nil, _):
                return false
            case (_, nil):
                return true
            case let (l?, r?):
                if l == r { return lhs.id < rhs.id }
                return l > r
            }
        }
    }

    static func sectionUnavailable(
        _ section: AlertCenterSection,
        appMessagesUnavailable: Bool,
        notificationsUnavailable: Bool
    ) -> Bool {
        switch section {
        case .appMessages: return appMessagesUnavailable
        case .notifications: return notificationsUnavailable
        }
    }

    static func visibleAppMessages(
        _ messages: [AppMessage],
        currentBuild: Int,
        userCreatedAt: Date,
        readMessageIds: Set<String>,
        now: Date = Date()
    ) -> [AppMessage] {
        let filtered = messages.filter { isMessageVisible($0, currentBuild: currentBuild, now: now) }
        return sortAppMessagesByPublishedAt(filtered)
    }

    static func unreadAppMessageCount(
        messages: [AppMessage],
        currentBuild: Int,
        userCreatedAt: Date,
        readMessageIds: Set<String>,
        now: Date = Date()
    ) -> Int {
        messages
            .filter { isMessageVisible($0, currentBuild: currentBuild, now: now) }
            .filter { isAppMessageUnread($0, userCreatedAt: userCreatedAt, readMessageIds: readMessageIds) }
            .count
    }

    static func visibleNotifications(_ notifications: [InboxNotification]) -> [InboxNotification] {
        notifications
            .filter { isNotificationVisible($0.type) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func unreadNotificationCount(_ notifications: [InboxNotification]) -> Int {
        notifications
            .filter { isNotificationVisible($0.type) }
            .filter(\.isUnread)
            .count
    }

    static func totalUnreadCount(
        messages: [AppMessage],
        notifications: [InboxNotification],
        currentBuild: Int,
        userCreatedAt: Date,
        readMessageIds: Set<String>,
        now: Date = Date()
    ) -> Int {
        unreadAppMessageCount(
            messages: messages,
            currentBuild: currentBuild,
            userCreatedAt: userCreatedAt,
            readMessageIds: readMessageIds,
            now: now
        ) + unreadNotificationCount(notifications)
    }

    /// Toolbar badge label; nil when there is nothing to show.
    static func toolbarUnreadBadgeText(for unreadCount: Int) -> String? {
        guard unreadCount > 0 else { return nil }
        return unreadCount > 99 ? "99+" : "\(unreadCount)"
    }

    static func notificationsSectionShowsMarkAll(_ notifications: [InboxNotification]) -> Bool {
        visibleNotifications(notifications).contains(where: \.isUnread)
    }

    static func appMessagesSectionShowsMarkAll(
        messages: [AppMessage],
        currentBuild: Int,
        userCreatedAt: Date,
        readMessageIds: Set<String>,
        now: Date = Date()
    ) -> Bool {
        visibleAppMessages(
            messages,
            currentBuild: currentBuild,
            userCreatedAt: userCreatedAt,
            readMessageIds: readMessageIds,
            now: now
        )
        .contains {
            isAppMessageUnread($0, userCreatedAt: userCreatedAt, readMessageIds: readMessageIds)
        }
    }

    /// FCM-shaped payload for `DeepLinkRouter.parseNotification`.
    static func userInfo(for notification: InboxNotification) -> [AnyHashable: Any] {
        var info: [AnyHashable: Any] = [
            "type": notification.type,
            "title": notification.title,
            "body": notification.body,
        ]
        if let pref = notification.prefType { info["prefType"] = pref }
        if let groupId = notification.groupId { info["groupId"] = groupId }
        if let weekId = notification.weekId { info["weekId"] = weekId }
        if let gameId = notification.gameId { info["gameId"] = gameId }
        if let deepLink = notification.deepLink { info["deepLink"] = deepLink }
        if let result = notification.result { info["result"] = result }
        return info
    }

    static func deepLinkAction(for notification: InboxNotification) -> DeepLinkAction? {
        DeepLinkRouter.parseNotification(userInfo: userInfo(for: notification))
    }

    static func deepLinkAction(deepLinkString: String?) -> DeepLinkAction? {
        guard let link = deepLinkString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !link.isEmpty,
              let url = URL(string: link)
        else { return nil }
        return DeepLinkRouter.parse(url: url)
    }

    /// Primary CTA on the App Message detail screen when `deepLink` resolves.
    static func appMessageDeepLinkButtonTitle(for action: DeepLinkAction) -> String {
        switch action {
        case .joinGroup:
            return "Join league"
        case .openPickems, .openWeekPickems:
            return "Open Pickems"
        case .openSelections:
            return "Open Selections"
        case .openLeagues:
            return "Open Leagues"
        case .openSharedLeague:
            return "Open league"
        case .openHome:
            return "Open Home"
        case .openDiscover:
            return "Open Discover"
        case .openLiveSlate:
            return "Open live slate"
        case .openSelectionDeadline:
            return "Open deadline"
        case .openGame:
            return "Open game"
        case .openLeaderboard:
            return "Open leaderboard"
        }
    }

    static func appMessageDetailDateText(_ publishedAt: Date) -> String {
        publishedAt.formatted(date: .abbreviated, time: .shortened)
    }

    /// Matches rules: only `read` + `readAt`, with a server timestamp.
    static func notificationMarkReadPayload() -> [String: Any] {
        [
            "read": true,
            "readAt": FieldValue.serverTimestamp(),
        ]
    }

    static func appMessageReadPayload() -> [String: Any] {
        [
            "readAt": FieldValue.serverTimestamp(),
        ]
    }

    static func appMessage(from snapshot: DocumentSnapshot) -> AppMessage? {
        let data = snapshot.data() ?? [:]
        guard let title = trimmedString(data["title"]),
              let body = trimmedString(data["body"])
        else { return nil }
        let sortPublishedAt = firestoreDate(data["publishedAt"])
        let publishedAt = sortPublishedAt
            ?? firestoreDate(data["createdAt"])
            ?? Date.distantPast
        return AppMessage(
            id: snapshot.documentID,
            title: title,
            body: body,
            publishedAt: publishedAt,
            sortPublishedAt: sortPublishedAt,
            minBuild: positiveInt(data["minBuild"]),
            maxBuild: positiveInt(data["maxBuild"]),
            deepLink: trimmedString(data["deepLink"]),
            expiresAt: firestoreDate(data["expiresAt"])
        )
    }

    static func inboxNotification(from snapshot: DocumentSnapshot) -> InboxNotification? {
        let data = snapshot.data() ?? [:]
        guard let type = trimmedString(data["type"]),
              let title = trimmedString(data["title"]),
              let body = trimmedString(data["body"])
        else { return nil }
        let read = data["read"] as? Bool ?? false
        let createdAt = firestoreDate(data["createdAt"]) ?? Date.distantPast
        return InboxNotification(
            id: snapshot.documentID,
            type: type,
            prefType: trimmedString(data["prefType"]),
            title: title,
            body: body,
            subtitle: trimmedString(data["subtitle"]),
            groupId: trimmedString(data["groupId"]),
            weekId: trimmedString(data["weekId"]),
            gameId: trimmedString(data["gameId"]),
            deepLink: trimmedString(data["deepLink"]),
            result: trimmedString(data["result"]),
            createdAt: createdAt,
            read: read
        )
    }

    private static func trimmedString(_ value: Any?) -> String? {
        switch value {
        case let s as String:
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        default:
            return nil
        }
    }

    private static func positiveInt(_ value: Any?) -> Int? {
        switch value {
        case let n as Int where n > 0: return n
        case let n as Int64 where n > 0: return Int(n)
        case let n as Double where n > 0: return Int(n)
        case let n as NSNumber where n.intValue > 0: return n.intValue
        default:
            return ForceUpdatePolicy.parseMinimumBuild(value)
        }
    }

    private static func firestoreDate(_ value: Any?) -> Date? {
        switch value {
        case let ts as Timestamp: return ts.dateValue()
        case let date as Date: return date
        default:
            return nil
        }
    }
}