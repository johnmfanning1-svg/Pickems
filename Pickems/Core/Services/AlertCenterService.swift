import Foundation
import FirebaseFirestore

/// Live listeners for App Messages and per-user Notification History.
///
/// Soft-fails per collection when a listener errors (e.g. rules not deployed).
/// A failure in one collection does not blank the other section.
@MainActor
@Observable
final class AlertCenterService {
    private(set) var appMessages: [AppMessage] = []
    private(set) var notifications: [InboxNotification] = []
    private(set) var readAppMessageIds: Set<String> = []
    private(set) var appMessagesUnavailable = false
    private(set) var notificationsUnavailable = false
    private(set) var userId: String?
    private(set) var userCreatedAt = Date.distantPast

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
        appMessagesUnavailable = false
        notificationsUnavailable = false

        messagesListener = db.appMessages
            .whereField("published", isEqualTo: true)
            .limit(to: 50)
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self, self.userId == userId else { return }
                    if let error {
                        self.appMessagesUnavailable = true
                        self.logListenerError(error, collection: "appMessages")
                        return
                    }
                    guard let snapshot else { return }
                    self.appMessagesUnavailable = false
                    let parsed = snapshot.documents.compactMap { AlertCenterLogic.appMessage(from: $0) }
                    self.appMessages = AlertCenterLogic.sortAppMessagesByPublishedAt(parsed)
                }
            }

        notificationsListener = db.userNotifications(userId: userId)
            .order(by: FirestoreField.createdAt, descending: true)
            .limit(to: 100)
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self, self.userId == userId else { return }
                    if let error {
                        self.notificationsUnavailable = true
                        self.logListenerError(error, collection: "notifications")
                        return
                    }
                    guard let snapshot else { return }
                    self.notificationsUnavailable = false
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
                        self.logListenerError(error, collection: "appMessageReads")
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
        appMessagesUnavailable = false
        notificationsUnavailable = false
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
        guard let userId else { return }
        let unread = visibleNotifications.filter(\.isUnread)
        guard !unread.isEmpty else { return }
        let unreadIds = Set(unread.map(\.id))
        applyNotificationsReadLocally(ids: unreadIds)
        let batch = db.batch()
        let payload = AlertCenterLogic.notificationMarkReadPayload()
        for row in unread {
            let ref = db.userNotifications(userId: userId).document(row.id)
            batch.updateData(payload, forDocument: ref)
        }
        do {
            try await batch.commit()
        } catch {
            AppLog.notice(AppLog.firestore, "mark all notifications read failed", metadata: [
                "count": "\(unread.count)",
                "error": AppLog.describe(error),
            ])
        }
    }

    func markAllAppMessagesRead() async {
        guard let userId else { return }
        let unread = visibleAppMessages.filter {
            AlertCenterLogic.isAppMessageUnread(
                $0,
                userCreatedAt: userCreatedAt,
                readMessageIds: readAppMessageIds
            )
        }
        guard !unread.isEmpty else { return }
        let unreadIds = Set(unread.map(\.id))
        readAppMessageIds.formUnion(unreadIds)
        let batch = db.batch()
        let payload = AlertCenterLogic.appMessageReadPayload()
        for row in unread {
            let ref = db.appMessageReads(userId: userId).document(row.id)
            batch.setData(payload, forDocument: ref, merge: true)
        }
        do {
            try await batch.commit()
        } catch {
            AppLog.notice(AppLog.firestore, "mark all app messages read failed", metadata: [
                "count": "\(unread.count)",
                "error": AppLog.describe(error),
            ])
        }
    }

    private func applyNotificationsReadLocally(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        notifications = notifications.map { row in
            ids.contains(row.id) ? row.markedRead() : row
        }
    }

    private func logListenerError(_ error: Error, collection: String) {
        AppLog.notice(AppLog.firestore, "alert center listener error", metadata: [
            "collection": collection,
            "error": AppLog.describe(error),
        ])
    }
}