import SwiftUI

struct AlertCenterView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.themePalette) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var section: AlertCenterSection = .notifications

    private var service: AlertCenterService { appState.alertCenterService }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $section) {
                    ForEach(AlertCenterSection.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                if isSectionUnavailable {
                    sectionUnavailableView
                } else {
                    switch section {
                    case .appMessages:
                        appMessagesList
                    case .notifications:
                        notificationsList
                    }
                }
            }
            .pickemsScreenBackground()
            .navigationTitle("Alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if showsMarkAll {
                        Button("Mark all read") {
                            Task {
                                switch section {
                                case .appMessages:
                                    await service.markAllAppMessagesRead()
                                case .notifications:
                                    await service.markAllNotificationsRead()
                                }
                            }
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
    }

    private var isSectionUnavailable: Bool {
        AlertCenterLogic.sectionUnavailable(
            section,
            appMessagesUnavailable: service.appMessagesUnavailable,
            notificationsUnavailable: service.notificationsUnavailable
        )
    }

    private var sectionUnavailableView: some View {
        ContentUnavailableView(
            section == .appMessages ? "Announcements unavailable" : "Alerts unavailable",
            systemImage: "bell.slash",
            description: Text("This section may still be updating. Try again later, or check the other tab.")
        )
        .frame(maxHeight: .infinity)
    }

    private var showsMarkAll: Bool {
        switch section {
        case .appMessages:
            return AlertCenterLogic.appMessagesSectionShowsMarkAll(
                messages: service.appMessages,
                currentBuild: ForceUpdatePolicy.currentBuildNumber,
                userCreatedAt: service.userCreatedAt,
                readMessageIds: service.readAppMessageIds
            )
        case .notifications:
            return AlertCenterLogic.notificationsSectionShowsMarkAll(service.notifications)
        }
    }

    private var showsBowlExplainerEntry: Bool {
        AlertCenterLogic.showsBowlExplainerEntry(
            rules: appState.groupService.selectedGroup?.rules,
            referenceWeek: appState.bowlExplainerReferenceWeek(),
            currentWeek: appState.groupService.currentWeek
        )
    }

    private var appMessagesList: some View {
        let rows = service.visibleAppMessages
        return Group {
            if rows.isEmpty && !showsBowlExplainerEntry {
                emptySection(.appMessages)
            } else {
                List {
                    if showsBowlExplainerEntry {
                        AlertCenterBowlExplainerRow()
                            .listRowBackground(PickemsColors.cardBackground)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                dismiss()
                                PickemsPresentation.afterTap {
                                    appState.present(
                                        .bowlSeasonExplainer(markSeenOnDismiss: false),
                                        policy: .replace
                                    )
                                }
                            }
                    }
                    ForEach(rows) { message in
                        NavigationLink {
                            AlertCenterAppMessageDetailView(
                                message: message,
                                onDeepLink: { action in
                                    dismiss()
                                    PickemsPresentation.afterTap {
                                        appState.handleDeepLink(action)
                                    }
                                }
                            )
                        } label: {
                            AlertCenterAppMessageRow(
                                message: message,
                                isUnread: AlertCenterLogic.isAppMessageUnread(
                                    message,
                                    userCreatedAt: service.userCreatedAt,
                                    readMessageIds: service.readAppMessageIds
                                )
                            )
                        }
                        .listRowBackground(PickemsColors.cardBackground)
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    private var notificationsList: some View {
        let rows = service.visibleNotifications
        return Group {
            if rows.isEmpty {
                emptySection(.notifications)
            } else {
                List {
                    ForEach(rows) { notification in
                        AlertCenterNotificationRow(notification: notification)
                            .listRowBackground(PickemsColors.cardBackground)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                Task {
                                    await service.markNotificationRead(notification)
                                    if let action = AlertCenterLogic.deepLinkAction(for: notification) {
                                        dismiss()
                                        PickemsPresentation.afterTap {
                                            appState.handleDeepLink(action)
                                        }
                                    }
                                }
                            }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func emptySection(_ section: AlertCenterSection) -> some View {
        EmptyStateView(
            icon: section == .appMessages ? "megaphone" : "bell",
            title: section.emptyTitle,
            message: section.emptyMessage
        )
        .frame(maxHeight: .infinity)
        .padding()
    }
}

private struct AlertCenterBowlExplainerRow: View {
    @Environment(\.themePalette) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.accent)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(BowlSeasonExplainer.reopenControlTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PickemsColors.textPrimary)
                Text(AlertCenterLogic.bowlExplainerEntrySubtitle)
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(BowlSeasonExplainer.reopenControlTitle). \(AlertCenterLogic.bowlExplainerEntrySubtitle)")
        .accessibilityHint("Opens Bowl Season rules for your league.")
    }
}

private struct AlertCenterAppMessageRow: View {
    let message: AppMessage
    let isUnread: Bool
    @Environment(\.themePalette) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(isUnread ? theme.accent : Color.clear)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(message.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PickemsColors.textPrimary)
                    Spacer(minLength: 8)
                    Text(message.publishedAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                        .font(.caption)
                        .foregroundStyle(PickemsColors.textSecondary)
                }
                Text(message.body)
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(message.title). \(message.body)")
        .accessibilityValue(isUnread ? "Unread" : "Read")
        .accessibilityHint("Opens the full announcement.")
        .accessibilityAddTraits(.isButton)
    }
}

private struct AlertCenterAppMessageDetailView: View {
    let message: AppMessage
    let onDeepLink: (DeepLinkAction) -> Void

    @Environment(AppState.self) private var appState

    private var deepLinkAction: DeepLinkAction? {
        AlertCenterLogic.deepLinkAction(deepLinkString: message.deepLink)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PickemsSpacing.md) {
                Text(message.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(PickemsColors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(AlertCenterLogic.appMessageDetailDateText(message.publishedAt))
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)

                Text(message.body)
                    .font(.body)
                    .foregroundStyle(PickemsColors.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if let action = deepLinkAction {
                    PrimaryButton(title: AlertCenterLogic.appMessageDeepLinkButtonTitle(for: action)) {
                        onDeepLink(action)
                    }
                    .padding(.top, PickemsSpacing.sm)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(PickemsSpacing.md)
        }
        .pickemsScreenBackground()
        .navigationTitle("Announcement")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await appState.alertCenterService.markAppMessageRead(message)
        }
    }
}

private struct AlertCenterNotificationRow: View {
    let notification: InboxNotification

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(notification.isUnread ? PickemsColors.warning : Color.clear)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(notification.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PickemsColors.textPrimary)
                    Spacer(minLength: 8)
                    Text(notification.createdAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                        .font(.caption)
                        .foregroundStyle(PickemsColors.textSecondary)
                }
                if let subtitle = notification.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PickemsColors.textSecondary)
                }
                Text(notification.body)
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(notification.title). \(notification.body)")
        .accessibilityValue(notification.isUnread ? "Unread" : "Read")
    }
}