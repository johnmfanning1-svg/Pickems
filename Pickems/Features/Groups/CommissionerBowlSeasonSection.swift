import SwiftUI

/// Bowl Season commissioner block. Coordinators see a read-only summary.
struct CommissionerBowlSeasonSection: View {
    @Environment(AppState.self) private var appState

    let group: PickemGroup
    @Binding var rules: GroupRules
    let canEditMode: Bool
    let leagueWeeks: [WeekSummary]
    let bowlSlateGames: [SlateGame]
    let anyMemberPickOnBowlWeek: Bool
    let bowlWeekDataObserved: Bool
    var highlightedSearchRow: CommissionerSettingsSearchIndex.RowID?

    @State private var pickCount: Int
    @State private var catalogRows: [CommissionerBowlPoolSupport.CatalogRow] = []
    @State private var catalogLoading = false
    @State private var catalogError: String?

    init(
        group: PickemGroup,
        rules: Binding<GroupRules>,
        canEditMode: Bool,
        leagueWeeks: [WeekSummary] = [],
        bowlSlateGames: [SlateGame] = [],
        anyMemberPickOnBowlWeek: Bool = false,
        bowlWeekDataObserved: Bool = true,
        highlightedSearchRow: CommissionerSettingsSearchIndex.RowID? = nil
    ) {
        self.group = group
        _rules = rules
        self.canEditMode = canEditMode
        self.leagueWeeks = leagueWeeks
        self.bowlSlateGames = bowlSlateGames
        self.anyMemberPickOnBowlWeek = anyMemberPickOnBowlWeek
        self.bowlWeekDataObserved = bowlWeekDataObserved
        self.highlightedSearchRow = highlightedSearchRow
        let settings = rules.wrappedValue.effectiveBowlSeason
        _pickCount = State(initialValue: settings.resolvedPickCount(rules: rules.wrappedValue))
    }

    private var isBowlSeasonOnly: Bool { rules.isBowlSeasonOnly }

    private var settings: Binding<CFBBowlSeason.Settings> {
        Binding(
            get: { rules.effectiveBowlSeason },
            set: { rules.bowlSeason = $0 }
        )
    }

    private var modeBinding: Binding<CFBBowlSeason.Mode> {
        Binding(
            get: { settings.wrappedValue.mode },
            set: { mode in
                var next = settings.wrappedValue
                next.mode = mode
                if mode != .modeB {
                    next = CommissionerBowlPoolSupport.disablingCustomPool(from: next)
                }
                settings.wrappedValue = next
            }
        )
    }

    private var catalogSeasonYear: Int {
        CommissionerBowlPoolSupport.inferredSeasonYear(in: leagueWeeks)
    }

    private func refreshPoolCatalogIfNeeded() async {
        guard showsPoolConfiguration else {
            catalogRows = []
            catalogError = nil
            return
        }
        catalogLoading = true
        catalogError = nil
        defer { catalogLoading = false }
        let syntheticWeek = CFBBowlSeason.makeWeekSummary(
            id: CFBBowlSeason.weekId(seasonYear: catalogSeasonYear, slot: .bowlAll),
            slot: .bowlAll,
            rules: rules,
            memberCount: group.memberCount
        )
        do {
            async let scoreboard = ESPNService.shared.fetchScoreboard(for: syntheticWeek)
            async let playoffIds = ESPNService.shared.playoffEventIds()
            let games = try await scoreboard
            let ids = try await playoffIds
            catalogRows = CommissionerBowlPoolSupport.catalogRows(
                games: games,
                playoffEventIds: ids
            )
            if catalogRows.isEmpty {
                catalogError = nil
            }
        } catch {
            catalogRows = []
            catalogError = "Couldn't load the bowl schedule. Pull to refresh or try again."
        }
    }

    private var poolEditGate: CommissionerBowlPoolSupport.EditGate {
        CommissionerBowlPoolSupport.editGate(
            weeks: leagueWeeks,
            slateGames: bowlSlateGames,
            anyMemberPickOnBowlWeek: anyMemberPickOnBowlWeek,
            bowlWeekDataObserved: bowlWeekDataObserved,
            seasonYear: catalogSeasonYear
        )
    }

    var body: some View {
        Group {
            Section {
                if isBowlSeasonOnly {
                    bowlSeasonOnlyRows
                } else if canEditMode {
                    Toggle("Run a Bowl Season week", isOn: enabledBinding)
                        .commissionerSearchHighlight(.bowlSeason, active: highlightedSearchRow)

                    if settings.wrappedValue.isEnabled {
                        modePicker
                        if settings.wrappedValue.mode == .modeA {
                            pickCountRow
                        }
                        rollingSuggestion
                        if settings.wrappedValue.mode == .modeA {
                            secondWeekToggle
                        }
                        if showsPoolConfiguration {
                            CommissionerBowlPoolRows(
                                settings: settings,
                                canEdit: canEditMode,
                                editGate: poolEditGate,
                                catalogRows: catalogRows,
                                catalogLoading: catalogLoading,
                                catalogError: catalogError,
                                highlightedSearchRow: highlightedSearchRow
                            )
                        }
                        seasonStandingsToggle
                        bowlExplainerPreviewRow
                    }
                } else {
                    coordinatorSummary
                }
            } header: {
                Text("Bowl Season")
            } footer: {
                Text(footer)
            }
        }
        .task(id: poolCatalogTaskID) {
            await refreshPoolCatalogIfNeeded()
        }
    }

    private var showsPoolConfiguration: Bool {
        CommissionerBowlPoolSupport.showsPoolConfiguration(
            settings: settings.wrappedValue,
            isBowlSeasonOnly: isBowlSeasonOnly
        )
    }

    private var poolCatalogTaskID: String {
        let enabled = showsPoolConfiguration
        return "\(enabled)-\(rules.isBowlSeasonOnly)-\(settings.wrappedValue.bowlPoolEnabled)"
    }

    @ViewBuilder
    private var bowlSeasonOnlyRows: some View {
        if canEditMode {
            LabeledContent("Slate", value: CFBBowlSeason.userFacingBowlWeekName)
            LabeledContent("Bowl format", value: CFBBowlSeason.Mode.modeB.commissionerLabel)
            rollingSuggestion
            CommissionerBowlPoolRows(
                settings: settings,
                canEdit: canEditMode,
                editGate: poolEditGate,
                catalogRows: catalogRows,
                catalogLoading: catalogLoading,
                catalogError: catalogError,
                highlightedSearchRow: highlightedSearchRow
            )
            seasonStandingsToggle
            bowlExplainerPreviewRow
        } else {
            LabeledContent("Slate", value: CFBBowlSeason.userFacingBowlWeekName)
            LabeledContent("Bowl format", value: CFBBowlSeason.Mode.modeB.commissionerLabel)
            LabeledContent(
                "Season standings",
                value: settings.wrappedValue.countsTowardSeasonStandings ? "Include bowls" : "Bowls separate"
            )
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { settings.wrappedValue.isEnabled },
            set: { on in
                var next = settings.wrappedValue
                next.isEnabled = on
                if on, next.pickCount == nil {
                    next.pickCount = rules.slateSize
                    pickCount = next.resolvedPickCount(rules: rules)
                }
                settings.wrappedValue = next
            }
        )
    }

    private var modePicker: some View {
        Picker("Bowl format", selection: modeBinding) {
            ForEach(CFBBowlSeason.Mode.allCases) { mode in
                Text(mode.commissionerLabel).tag(mode)
            }
        }
        .pickerStyle(.menu)
        .listRowBackground(PickemsColors.cardBackground)
    }

    private var pickCountRow: some View {
        Stepper("Bowl games to pick: \(pickCount)", value: $pickCount, in: 1...20)
            .listRowBackground(PickemsColors.cardBackground)
            .onChange(of: pickCount) { _, value in
                var next = settings.wrappedValue
                next.pickCount = value
                settings.wrappedValue = next
            }
    }

    @ViewBuilder
    private var bowlExplainerPreviewRow: some View {
        if CommissionerBowlPoolSupport.showsBowlExplainerPreviewButton(isCommissioner: canEditMode),
           showsBowlExplainerPreviewContext {
            Button {
                appState.present(
                    .bowlSeasonExplainer(
                        markSeenOnDismiss: CommissionerBowlPoolSupport.bowlExplainerPreviewMarksSeenOnDismiss
                    ),
                    policy: .replace
                )
            } label: {
                Label(
                    CommissionerBowlPoolSupport.bowlExplainerPreviewButtonTitle,
                    systemImage: "info.circle"
                )
            }
            .listRowBackground(PickemsColors.cardBackground)
            .accessibilityLabel(CommissionerBowlPoolSupport.bowlExplainerPreviewButtonTitle)
        }
    }

    private var showsBowlExplainerPreviewContext: Bool {
        isBowlSeasonOnly || settings.wrappedValue.isEnabled
    }

    private var rollingSuggestion: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(rollingCopy)
                .font(.caption)
                .foregroundStyle(PickemsColors.textSecondary)
        }
        .listRowBackground(PickemsColors.cardBackground)
    }

    private var rollingCopy: String {
        if settings.wrappedValue.mode == .modeB {
            return "Every bowl game uses rolling lock — each game locks at kickoff, including CFP games as they are scheduled."
        }
        return "Rolling lock is recommended for bowl weeks — each game locks at kickoff."
    }

    private var secondWeekToggle: some View {
        Toggle("Add a second bowl week (NY6 & CFP)", isOn: secondWeekBinding)
            .listRowBackground(PickemsColors.cardBackground)
    }

    private var secondWeekBinding: Binding<Bool> {
        Binding(
            get: { settings.wrappedValue.includesSecondWeek },
            set: { on in
                var next = settings.wrappedValue
                next.includesSecondWeek = on
                settings.wrappedValue = next
            }
        )
    }

    private var standingsToggleLocked: Bool {
        CFBBowlSeason.standingsToggleLocked(weeks: leagueWeeks)
    }

    private var seasonStandingsToggle: some View {
        Toggle("Bowl results count toward season standings", isOn: seasonStandingsBinding)
            .disabled(standingsToggleLocked)
            .listRowBackground(PickemsColors.cardBackground)
    }

    private var seasonStandingsBinding: Binding<Bool> {
        Binding(
            get: { settings.wrappedValue.countsTowardSeasonStandings },
            set: { on in
                guard !standingsToggleLocked else { return }
                var next = settings.wrappedValue
                next.countsTowardSeasonStandings = on
                settings.wrappedValue = next
            }
        )
    }

    private var coordinatorSummary: some View {
        Group {
            if settings.wrappedValue.isEnabled {
                LabeledContent("Bowl Season", value: coordinatorModeLabel)
                LabeledContent(
                    "Season standings",
                    value: settings.wrappedValue.countsTowardSeasonStandings ? "Include bowls" : "Bowls separate"
                )
            } else {
                Text("Bowl Season is off for this league.")
                    .foregroundStyle(PickemsColors.textSecondary)
            }
        }
        .listRowBackground(PickemsColors.cardBackground)
    }

    private var coordinatorModeLabel: String {
        switch settings.wrappedValue.mode {
        case .modeA:
            return "\(CFBBowlSeason.Mode.modeA.commissionerLabel) — \(pickCount) games"
        case .modeB:
            return CFBBowlSeason.Mode.modeB.commissionerLabel
        }
    }

    private var footer: String {
        if isBowlSeasonOnly {
            if settings.wrappedValue.bowlPoolEnabled {
                return """
                Choose which bowls count for \(CFBBowlSeason.userFacingBowlWeekName). Playoff games are added on top when set to All. \
                Pickems lock at each game's kickoff. Season format is set under League.
                """
            }
            return """
            This league is Bowl season only — every FBS bowl and the full CFP bracket in one Bowl Bonanza contest. \
            Pickems lock at each game's kickoff. Season format is set under League.
            """
        }
        if !canEditMode {
            return "Coordinators can run bowl weeks but cannot change the bowl format."
        }
        if standingsToggleLocked {
            return "A bowl week is already scored — season standings inclusion can't be changed."
        }
        if settings.wrappedValue.mode == .modeB {
            if settings.wrappedValue.bowlPoolEnabled {
                return """
                Choose which bowls count for \(CFBBowlSeason.userFacingBowlWeekName). Playoff games are added on top when set to All. \
                You can change the pool until the first kickoff if nobody has picked.
                """
            }
            return """
            Pick every FBS bowl and the full CFP bracket in one contest starting Dec 6. \
            New CFP matchups appear as ESPN schedules them — you don't rebuild the slate. \
            Army–Navy stays on Week 15.
            """
        }
        return """
        After the Dec 6 selection show, build a slate from the postseason catalog. \
        Army–Navy stays on Week 15; Celebration Bowl belongs on a bowl week.
        """
    }
}