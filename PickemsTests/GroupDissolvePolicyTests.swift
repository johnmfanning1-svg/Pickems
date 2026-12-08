import Foundation
import Testing
@testable import Pickems

struct GroupDissolvePolicyTests {
    private func group(
        commissionerId: String = "comm",
        memberIds: [String] = ["comm", "member"]
    ) -> PickemGroup {
        PickemGroup(
            id: "g1",
            name: "Test",
            inviteCode: "CODE",
            commissionerId: commissionerId,
            memberIds: memberIds,
            rules: .default,
            createdAt: Date(timeIntervalSince1970: 0),
            isPublic: false
        )
    }

    @Test func commissionerDeleteRequiresCommissionerRole() {
        #expect(GroupDissolvePolicy.canDeleteAsCommissioner(group: group(), userId: "comm"))
        #expect(!GroupDissolvePolicy.canDeleteAsCommissioner(group: group(), userId: "member"))
    }

    @Test func accountDeletionDissolveRequiresSoleMembership() {
        #expect(
            GroupDissolvePolicy.canDissolveAsSoleMemberForAccountDeletion(
                group: group(memberIds: ["solo"]),
                userId: "solo"
            )
        )
        #expect(
            GroupDissolvePolicy.canDissolveAsSoleMemberForAccountDeletion(
                group: group(commissionerId: "comm", memberIds: ["member"]),
                userId: "member"
            )
        )
        #expect(
            !GroupDissolvePolicy.canDissolveAsSoleMemberForAccountDeletion(
                group: group(),
                userId: "comm"
            )
        )
        #expect(
            !GroupDissolvePolicy.canDissolveAsSoleMemberForAccountDeletion(
                group: group(),
                userId: "member"
            )
        )
    }
}