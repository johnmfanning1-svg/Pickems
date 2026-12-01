import Foundation
import FirebaseFirestore

/// Live listeners for App Messages and per-user Notification History.
///
/// Soft-fails when Firestore rules are not deployed yet (PR 1 pending): listeners
/// set `isUnavailable` and the UI shows empty states instead of crashing.
@MainActor
@Observable
final class AlertCenterService {
    private(set) var appMessages: [AppMessage] = []
    private(set) var notifications: [InboxNotification] = []
    private(set) var readAppMessageIds: Set<String> = []
    private(set) var isUnavailable = false
    private(set) var userId: String?
    private(set) var userCreatedAt = Date()

    var unreadCount: Int {
        AlertCenterLogic.totalUnreadCount(
            messages: appMessages,
            notifications: notifications,
            currentBuild: ForceUpdatePolicy.currentBuildNumber,
            userCreatedAt: userCreatedAt,
            readMessageIds: readAppMessageIds
        )
    }

    var visibleAppMessages: [AppMessage] {
        AlertCenterLogic.visibleAppMessages(
            appMessages,
            currentBuild: ForceUpdatePolicy.currentBuildNumber,
            userCreatedAt: userCreatedAt,
            readMessageIds: readAppMessageIds
        )
    }

    var visibleNotifications: [InboxNotification] {
        AlertCenterLogic.visibleNotifications(notifications)
    }

    @ObservationIgnored
    private lazy var db = Firestore.firestore()
    @ObservationIgnored
    private var messagesListener: ListenerRegistration?
    @ObservationIgnored
    private var notificationsListener: ListenerRegistration?
    @ObservationIgnored
    private var readsListener: ListenerRegistration?

    func start(userId: String, userCreatedAt: Date) {
        guard self.userId != userId || messagesListener == nil else { return }
        stop()
        self.userId = userId
        self.userCreatedAt = userCreatedAt
        isUnavailable = false

        messagesListener = db.appMessages
            .whereField("published", isEqualTo: true)
            .order(by: "publishedAt", descending: true)
            .limit(to: 50)
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self, self.userId == userId else { return }
                    if let error {
                        self.noteListenerError(error, collection: "appMessages")
                        return
                    }
                    guard let snapshot else { return }
                    self.appMessages = snapshot.documents.compactMap { AlertCenterLogic.appMessage(from: $0) }
                }
            }

        notificationsListener = db.userNotifications(userId: userId)
            .order(by: FirestoreField.createdAt, descending: true)
            .limit(to: 100)
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self, self.userId == userId else { return }
                    if let error {
                        self.noteListenerError(error, collection: "notifications")
                        return
                    }
                    guard let snapshot else { return }
                    self.notifications = snapshot.documents.compactMap {
                        AlertCenterLogic.inboxNotification(from: $0)
                    }
                }
            }

        readsListener = db.appMessageReads(userId: userId)
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self, self.userId == userId else { return }
                    if let error {
                        self.noteListenerError(error, collection: "appMessageReads")
                        return
                    }
                    guard let snapshot else { return }
                    self.readAppMessageIds = Set(snapshot.documents.map(\.documentID))
                }
            }
    }

    func stop() {
        messagesListener?.remove()
        notificationsListener?.remove()
        readsListener?.remove()
        messagesListener = nil
        notificationsListener = nil
        readsListener = nil
        userId = nil
        appMessages = []
        notifications = []
        readAppMessageIds = []
        isUnavailable = false
    }

    func markNotificationRead(_ notification: InboxNotification) async {
        guard let userId else { return }
        guard notification.isUnread else { return }
        let ref = db.userNotifications(userId: userId).document(notification.id)
        do {
            try await ref.updateData(AlertCenterLogic.notificationMarkReadPayload())
        } catch {
            AppLog.notice(AppLog.firestore, "notification mark read failed", metadata: [
                "id": notification.id,
                "error": AppLog.describe(error),
            ])
        }
    }

    func markAppMessageRead(_ message: AppMessage) async {
        guard let userId else { return }
        guard AlertCenterLogic.isAppMessageUnread(
            message,
            userCreatedAt: userCreatedAt,
            readMessageIds: readAppMessageIds
        ) else { return }
        let ref = db.appMessageReads(userId: userId).document(message.id)
        do {
            try await ref.setData(AlertCenterLogic.appMessageReadPayload(), merge: true)
        } catch {
            AppLog.notice(AppLog.firestore, "app message read failed", metadata: [
                "id": message.id,
                "error": AppLog.describe(error),
            ])
        }
    }

    func markAllNotificationsRead() async {
        let unread = visibleNotifications.filter(\.isUnread)
        for row in unread {
            await markNotificationRead(row)
        }
    }

    func markAllAppMessagesRead() async {
        let unread = visibleAppMessages.filter {
            AlertCenterLogic.isAppMessageUnread(
                $0,
                userCreatedAt: userCreatedAt,
                readMessageIds: readAppMessageIds
            )
        }
        for row in unread {
            await markAppMessageRead(row)
        }
    }

    private func noteListenerError(_ error: Error, collection: String) {
        isUnavailable = true
        AppLog.notice(AppLog.firestore, "alert center listener unavailable", metadata: [
            "collection": collection,
            "error": AppLog.describe(error),
        ])
    }
}