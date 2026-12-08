import Foundation

/// Authorization mirrored by `deleteGroup` / `deleteGroupForAccountDeletion` callables.
enum GroupDissolvePolicy {
    static func canDeleteAsCommissioner(group: PickemGroup, userId: String) -> Bool {
        group.commissionerId == userId
    }

    static func canDissolveAsSoleMemberForAccountDeletion(group: PickemGroup, userId: String) -> Bool {
        group.memberIds.count == 1 && group.memberIds.contains(userId)
    }
}