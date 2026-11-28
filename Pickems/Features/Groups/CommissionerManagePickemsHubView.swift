import SwiftUI

/// Per-member Pickems progress from the hub chevron — not the inline hub list.
struct CommissionerManagePickemsHubView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.themePalette) private var theme

    let groupId: String
    let week: WeekSummary
    let present: (CommissionerSheetRequest) -> Void
    let managePicks: (GroupMember, WeekSummary, [SlateGame]) -> Void

    private var pinnedMembers: [GroupMember] {
        guard appState.groupService.membersGroupId == groupId else { return [] }
        return appState.groupService.members
    }

    private var pinnedSlate: [SlateGame] {
        CommissionerPinnedLeague.slate(
            pinnedGroupId: groupId,
            observingGroupId: appState.pickService.observingGroupId,
            live: appState.pickService.slateGames,
            captured: []
        )
    }

    var body: some View {
        Form {
            Section {
                pickemsDeadlineRow
            } header: {
                HStack {
                    Text("This Week")
                    Spacer()
                    HelpInfoButton(topic: PickemsHelp.pickDeadline, size: .caption)
                }
            } footer: {
                Text(week.isRollingLock
                    ? "Tap a member to force or clear their Pickems. Lock remaining freezes games that have not kicked off yet."
                    : "Tap a member to force or clear their Pickems.")
            }

            Section {
                let submissions = appState.pickService.observingGroupId == groupId
                    ? appState.pickService.submissions
                    : []
                let pickemsById = Dictionary(
                    uniqueKeysWithValues: SubmissionRoster.rows(
                        members: pinnedMembers,
                        submissions: submissions,
                        slateSize: pinnedSlate.count
                    ).map { ($0.id, $0) }
                )
                ForEach(pinnedMembers) { member in
                    let row = pickemsById[member.id]
                    Button {
                        managePicks(member, week, pinnedSlate)
                    } label: {
                        CommissionerMemberProgressRow(
                            name: member.displayName,
                            made: row?.made ?? 0,
                            total: row?.total ?? pinnedSlate.count,
                            status: row?.status ?? .notStarted,
                            unitName: "Pickems"
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "\(member.displayName), \(row?.made ?? 0) of \(row?.total ?? pinnedSlate.count) Pickems. Manage."
                    )
                    .listRowBackground(PickemsColors.cardBackground)
                }
            } header: {
                Text("Members")
            }
        }
        .scrollContentBackground(.hidden)
        .pickemsScreenBackground()
        .navigationTitle("Manage Pickems")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var pickemsDeadlineRow: some View {
        if week.status == .locked {
            Button("Reopen Pickems") {
                present(.pickDeadline(week))
            }
            .foregroundStyle(theme.accent)
            .listRowBackground(PickemsColors.cardBackground)
        } else if week.isRollingLock {
            Button(rollingPickDeadlineButtonTitle) {
                present(.pickDeadline(week))
            }
            .foregroundStyle(theme.accent)
            .listRowBackground(PickemsColors.cardBackground)
        } else if let summary = pickemsDeadlineSummary {
            CommissionerAdminRow(
                title: "Pickems Deadline",
                systemImage: "lock",
                summary: summary,
                hint: "Opens the Pickems deadline editor."
            ) {
                present(.pickDeadline(week))
            }
        } else {
            Button("Set Pickems Deadline") {
                present(.pickDeadline(week))
            }
            .foregroundStyle(theme.accent)
            .listRowBackground(PickemsColors.cardBackground)
        }
    }

    private var rollingPickDeadlineButtonTitle: String {
        if WeekTransition.arePicksFullyLocked(week) {
            return "Lock remaining / Reopen"
        }
        return "Lock remaining games"
    }

    private var pickemsDeadlineSummary: String? {
        let locked = WeekTransition.arePicksFullyLocked(week)
        return CommissionerAdminSummary.deadlineValue(week.pickDeadline, locked: locked)
    }
}