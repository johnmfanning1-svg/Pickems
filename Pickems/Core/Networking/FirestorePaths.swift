import FirebaseFirestore

enum FirestoreCollection {
    static let users = "users"
    static let handles = "handles"
    static let groups = "groups"
    static let inviteCodes = "inviteCodes"
    static let weeks = "weeks"
    static let nominations = "nominations"
    static let games = "games"
    static let picks = "picks"
    static let submissions = "submissions"
    static let revealedPicks = "revealedPicks"
    static let members = "members"
    static let standings = "standings"
    static let seasons = "seasons"
    static let career = "career"
    static let messages = "messages"
    static let reports = "reports"
    static let appConfig = "appConfig"
    static let vetoVotes = "vetoVotes"
    static let vetoes = "vetoes"
    static let vetoTallies = "vetoTallies"
    static let appMessages = "appMessages"
    static let notifications = "notifications"
    static let appMessageReads = "appMessageReads"
}

enum FirestoreDocument {
    static let currentStandings = "current"
    static let liveConfig = "live"
}

enum FirestoreField {
    static let memberIds = "memberIds"
    static let fcmToken = "fcmToken"
    static let liveActivityToken = "liveActivityToken"
    static let liveActivityGroupId = "liveActivityGroupId"
    static let liveActivityWeekId = "liveActivityWeekId"
    static let liveActivityKey = "liveActivityKey"
    static let groupId = "groupId"
    static let nominationCount = "nominationCount"
    static let spread = "spread"
    static let spreadTeamId = "spreadTeamId"
    static let lockedSpread = "lockedSpread"
    static let lockedSpreadTeamId = "lockedSpreadTeamId"
    static let liveSpread = "liveSpread"
    static let liveSpreadTeamId = "liveSpreadTeamId"
    static let createdAt = "createdAt"
    static let isDeleted = "isDeleted"
    static let lastReadChatAt = "lastReadChatAt"
    static let chatMuted = "chatMuted"
    static let chatEnabled = "chatEnabled"
    static let minimumBuild = "minimumBuild"
    static let tieBreakOrder = "tieBreakOrder"
    static let pickMode = "pickMode"
}

extension Firestore {
    func group(_ groupId: String) -> DocumentReference {
        collection(FirestoreCollection.groups).document(groupId)
    }

    func week(groupId: String, weekId: String) -> DocumentReference {
        group(groupId).collection(FirestoreCollection.weeks).document(weekId)
    }

    func user(_ userId: String) -> DocumentReference {
        collection(FirestoreCollection.users).document(userId)
    }

    func inviteCode(_ code: String) -> DocumentReference {
        collection(FirestoreCollection.inviteCodes).document(code)
    }

    func handle(_ key: String) -> DocumentReference {
        collection(FirestoreCollection.handles).document(key)
    }

    /// Remote feature flags and kill switches, written only by the admin portal.
    var liveAppConfig: DocumentReference {
        collection(FirestoreCollection.appConfig).document(FirestoreDocument.liveConfig)
    }

    var appMessages: CollectionReference {
        collection(FirestoreCollection.appMessages)
    }

    func userNotifications(userId: String) -> CollectionReference {
        user(userId).collection(FirestoreCollection.notifications)
    }

    func appMessageReads(userId: String) -> CollectionReference {
        user(userId).collection(FirestoreCollection.appMessageReads)
    }
}

extension DocumentReference {
    var weeks: CollectionReference { collection(FirestoreCollection.weeks) }
    var members: CollectionReference { collection(FirestoreCollection.members) }
    var standings: CollectionReference { collection(FirestoreCollection.standings) }
    var seasons: CollectionReference { collection(FirestoreCollection.seasons) }
    var career: CollectionReference { collection(FirestoreCollection.career) }
}

extension DocumentReference {
    var nominations: CollectionReference { collection(FirestoreCollection.nominations) }
    var vetoes: CollectionReference { collection(FirestoreCollection.vetoes) }
    var vetoTallies: CollectionReference { collection(FirestoreCollection.vetoTallies) }
    var games: CollectionReference { collection(FirestoreCollection.games) }
    var picks: CollectionReference { collection(FirestoreCollection.picks) }
    var revealedPicks: CollectionReference { collection(FirestoreCollection.revealedPicks) }
}

/// Chat lives flat under the group doc — `weekId` is a field, not a path segment,
/// so one listener powers both the league feed and a week filter.
extension DocumentReference {
    var messages: CollectionReference { collection(FirestoreCollection.messages) }
    var reports: CollectionReference { collection(FirestoreCollection.reports) }
}
