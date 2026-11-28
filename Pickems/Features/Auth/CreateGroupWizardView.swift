import SwiftUI

struct CreateGroupWizardView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themePalette) private var theme

    @State private var step = 0
    @State private var groupName = ""
    @State private var visibility: LeagueVisibility = .createDefault
    @State private var seasonScope: SeasonScope = .fullSeason
    @State private var rules = GroupRules.default
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var createdGroup: PickemGroup?
    @State private var browseListingNotice: String?

    var onComplete: () -> Void = {}

    private var showsBowlSeasonOnlyOption: Bool {
        CreateLeagueWizardSupport.offersBowlSeasonOnly()
    }

    private var wizardStepCount: Int {
        CreateLeagueWizardSupport.stepCount(for: seasonScope)
    }

    private var reviewStepIndex: Int {
        CreateLeagueWizardSupport.reviewStepIndex(for: seasonScope)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let createdGroup {
                    inviteStep(for: createdGroup)
                } else {
                    wizardContent
                }
            }
            .pickemsScreenBackground()
            .navigationTitle(createdGroup == nil ? "Create League" : "Invite Friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(createdGroup == nil ? "Cancel" : "Done") {
                        if createdGroup != nil {
                            finishAfterCreate()
                        } else {
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private var wizardContent: some View {
        VStack(spacing: 0) {
            ProgressView(value: Double(step + 1), total: Double(wizardStepCount))
                .tint(theme.accent)
                .padding()

            TabView(selection: $step) {
                nameStep.tag(0)
                if seasonScope == .fullSeason {
                    rulesStep.tag(1)
                    reviewStep.tag(2)
                } else {
                    reviewStep.tag(1)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut, value: step)
            .animation(.easeInOut, value: seasonScope)

            HStack {
                if step > 0 {
                    Button("Back") { step -= 1 }
                        .foregroundStyle(PickemsColors.textSecondary)
                }
                Spacer()
                if step < reviewStepIndex {
                    PrimaryButton(title: "Next") { step += 1 }
                        .frame(width: 120)
                        .disabled(step == 0 && groupName.trimmingCharacters(in: .whitespaces).isEmpty)
                } else {
                    PrimaryButton(title: "Create League", isLoading: isWorking) {
                        create()
                    }
                    .frame(width: 160)
                }
            }
            .padding()
        }
        .onChange(of: seasonScope) { oldScope, newScope in
            remapStepAfterSeasonScopeChange(from: oldScope, to: newScope)
        }
        .onAppear {
            if !showsBowlSeasonOnlyOption, seasonScope == .bowlSeasonOnly {
                seasonScope = .fullSeason
            }
        }
    }

    private func remapStepAfterSeasonScopeChange(from oldScope: SeasonScope, to newScope: SeasonScope) {
        guard oldScope != newScope else { return }
        let reviewOld = CreateLeagueWizardSupport.reviewStepIndex(for: oldScope)
        let reviewNew = CreateLeagueWizardSupport.reviewStepIndex(for: newScope)
        if step == reviewOld {
            step = reviewNew
            return
        }
        if newScope == .bowlSeasonOnly, step == 1, oldScope == .fullSeason {
            step = 1
        }
        if newScope == .fullSeason, step == 1, oldScope == .bowlSeasonOnly {
            step = 1
        }
    }

    private var resolvedGroupName: String {
        let trimmed = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "My Pickems" : trimmed
    }

    private var nameStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Name your league")
                    .font(.title2.bold())
                    .foregroundStyle(PickemsColors.textPrimary)
                Text("You'll be the commissioner and can invite friends with a code.")
                    .font(.subheadline)
                    .foregroundStyle(PickemsColors.textSecondary)

                TextField("Saturday Watch Party", text: $groupName)
                    .textFieldStyle(.pickems)

                visibilityChoice

                if showsBowlSeasonOnlyOption {
                    seasonFormatChoice
                }

                if seasonScope == .bowlSeasonOnly {
                    bowlOnlyLeagueTypeChoice
                }

                HelpInfoButton(topic: PickemsHelp.createGroup)
            }
            .padding()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var seasonFormatChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SeasonScope.fullSeason.createSectionTitle)
                .font(.headline)
                .foregroundStyle(PickemsColors.textPrimary)

            ForEach(availableSeasonScopes) { option in
                let selected = seasonScope == option
                Button {
                    guard seasonScope != option else { return }
                    seasonScope = option
                    PickemsHaptics.selection()
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                            .font(.body)
                            .foregroundStyle(selected ? theme.accent : PickemsColors.textSecondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.createOptionTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(PickemsColors.textPrimary)
                            Text(option.createOptionDetail)
                                .font(.caption)
                                .foregroundStyle(PickemsColors.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PickemsColors.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                selected ? theme.accent : PickemsColors.hairlineSubtle,
                                lineWidth: selected ? 1.5 : 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.createOptionTitle)
                .accessibilityValue(selected ? "Selected" : "Not selected")
                .accessibilityHint(option.createOptionDetail)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SeasonScope.fullSeason.createSectionTitle)
    }

    private var availableSeasonScopes: [SeasonScope] {
        showsBowlSeasonOnlyOption ? SeasonScope.allCases : [.fullSeason]
    }

    private var bowlOnlyLeagueTypeChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("League Type")
                .font(.headline)
                .foregroundStyle(PickemsColors.textPrimary)
            Picker("Type", selection: $rules.pickMode) {
                ForEach(PickMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.menu)
            Text(rules.pickMode.createFooter)
                .font(.caption)
                .foregroundStyle(PickemsColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var visibilityChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LeagueVisibility.sectionTitle)
                .font(.headline)
                .foregroundStyle(PickemsColors.textPrimary)
            Text(LeagueVisibility.sectionDetail)
                .font(.subheadline)
                .foregroundStyle(PickemsColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(LeagueVisibility.allCases) { option in
                let selected = visibility == option
                Button {
                    guard visibility != option else { return }
                    visibility = option
                    PickemsHaptics.selection()
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                            .font(.body)
                            .foregroundStyle(selected ? theme.accent : PickemsColors.textSecondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(PickemsColors.textPrimary)
                            Text(option.detail)
                                .font(.caption)
                                .foregroundStyle(PickemsColors.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PickemsColors.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                selected ? theme.accent : PickemsColors.hairlineSubtle,
                                lineWidth: selected ? 1.5 : 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityValue(selected ? "Selected" : "Not selected")
                .accessibilityHint(option.detail)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(LeagueVisibility.sectionTitle)
    }

    private var rulesStep: some View {
        Form {
            Section {
                Picker("Mode", selection: $rules.selectionMode) {
                    ForEach(SelectionMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                if rules.selectionMode == .member {
                    Stepper(
                        "Selections per member: \(rules.selectionsPerMember)",
                        value: $rules.selectionsPerMember,
                        in: 1...10
                    )
                } else {
                    Stepper("Games per week: \(rules.slateSize)", value: $rules.slateSize, in: 1...20)
                }
            } header: {
                Text("Selection")
            } footer: {
                Text(rules.selectionMode == .member
                    ? "Each member selects this many games. The weekly slate size is members × Selections."
                    : "You choose every game for the group each week.")
            }
            Section {
                Picker("Type", selection: $rules.pickMode) {
                    ForEach(PickMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            } header: {
                Text("League Type")
            } footer: {
                Text(rules.pickMode.createFooter)
            }
            Section {
                Picker("Tie breaker", selection: $rules.tieBreaker) {
                    ForEach(TieBreakerPolicy.allCases) { policy in
                        Text(policy.displayName).tag(policy)
                    }
                }
            } header: {
                Text("Deadlines & Ties")
            } footer: {
                Text("Pickems lock at the earliest game kickoff on the slate. You’ll set a Selection deadline each week.")
            }
        }
        .scrollContentBackground(.hidden)
        .onChange(of: rules.selectionMode) { _, mode in
            // Product rule: new leagues lock the whole slate at first kickoff.
            rules.pickDeadline = .firstKickoff
            if mode == .commissioner, rules.slateSize < 1 {
                rules.slateSize = 12
            }
        }
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Review")
                .font(.title2.bold())
                .foregroundStyle(PickemsColors.textPrimary)

            PickemsCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(resolvedGroupName)
                        .font(.headline)
                    Text(visibility.reviewLabel)
                    Text(seasonScope.createReviewSeasonLabel)
                    if seasonScope == .bowlSeasonOnly {
                        Text(seasonScope.createBowlSlateLabel)
                        Text(seasonScope.createBowlModeLabel)
                        Text(rules.pickMode.displayName)
                    } else {
                        Text(rules.selectionMode.displayName)
                        if rules.selectionMode == .member {
                            Text("\(rules.selectionsPerMember) Selection\(rules.selectionsPerMember == 1 ? "" : "s") per member")
                        } else {
                            Text("\(rules.slateSize) games per week")
                        }
                        Text("Pickems lock at first kickoff")
                        Text(rules.pickMode.displayName)
                        Text("Tie-breaker: \(rules.tieBreaker.displayName)")
                    }
                }
                .foregroundStyle(PickemsColors.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(theme.accent)
            }

            Spacer()
        }
        .padding()
    }

    private func inviteStep(for group: PickemGroup) -> some View {
        ScrollView {
            inviteStepContent(for: group)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func inviteStepContent(for group: PickemGroup) -> some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(theme.accent)
                    .accessibilityHidden(true)

                Text("\(group.name) is ready")
                    .font(.title2.bold())
                    .foregroundStyle(PickemsColors.textPrimary)
                    .multilineTextAlignment(.center)

                Text(browseListingNotice ?? LeagueVisibility.createdSubtitle(isPublic: group.isPublic))
                    .font(.subheadline)
                    .foregroundStyle(browseListingNotice == nil ? PickemsColors.textSecondary : PickemsColors.warning)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)

            PickemsCard {
                VStack(spacing: 8) {
                    Text("Invite code")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PickemsColors.textSecondary)
                    Text(group.inviteCode)
                        .font(PickemsTypography.display(36))
                        .foregroundStyle(PickemsColors.textPrimary)
                        .tracking(4)
                        .textSelection(.enabled)
                        .accessibilityLabel("Invite code \(group.inviteCode)")
                }
                .frame(maxWidth: .infinity)
            }

            VStack(spacing: 12) {
                InviteShareButton(group: group)

                SecondaryButton("Skip for now") {
                    finishAfterCreate()
                }
            }
        }
        .padding()
    }

    private func create() {
        Task {
            isWorking = true
            errorMessage = nil
            browseListingNotice = nil
            defer { isWorking = false }

            guard let user = await resolvedUser() else {
                errorMessage = "No signed-in user. Sign in to continue."
                AppLog.notice(AppLog.onboarding, "create league aborted — no profile", metadata: [
                    "signed_in": appState.authService.isSignedIn ? "true" : "false",
                    "uid": AppEvents.shortUID(appState.authService.currentUserId),
                ])
                return
            }
            do {
                let writeRules = CreateLeagueWizardSupport.resolvedRules(seasonScope: seasonScope, draft: rules)
                let result = try await appState.groupService.createGroup(
                    name: resolvedGroupName,
                    commissionerId: user.id,
                    displayName: user.displayName,
                    avatarColorHex: user.avatarColorHex,
                    avatarImageURL: user.avatarImageURL,
                    rules: writeRules,
                    isPublic: visibility.isPublic
                )
                try await appState.groupService.updateRules(groupId: result.group.id, rules: writeRules)
                appState.groupService.loadGroups(for: user.id)
                PickemsHaptics.success()
                // Show invite before dismissing so all entry points (incl. onboarding sheet) get the step.
                browseListingNotice = result.browseListingNotice
                createdGroup = result.group
            } catch {
                errorMessage = UserFacingError.message(for: error, context: .write)
                    ?? error.localizedDescription
                AppLog.error(AppLog.onboarding, "create league wizard failed", error: error)
            }
        }
    }

    private func finishAfterCreate() {
        if let userId = appState.authService.currentUser?.id {
            appState.finishOnboarding(for: userId)
        }
        onComplete()
        dismiss()
    }

    private func resolvedUser() async -> UserProfile? {
        if let user = appState.authService.currentUser { return user }
        await appState.authService.refreshSession()
        if let user = appState.authService.currentUser { return user }

        #if DEBUG
        if DevAuthBypass.isEnabled {
            await appState.authService.activateDevBypass()
        }
        #endif

        return appState.authService.currentUser
    }
}