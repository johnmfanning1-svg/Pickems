import SwiftUI

/// Read-only season format on League settings (set at create; bowl-only cannot revert).
struct CommissionerSeasonFormatSection: View {
    @Binding var rules: GroupRules
    let baselineScope: SeasonScope
    let canEditSeasonScope: Bool
    let bowlContestStarted: Bool
    var highlightedSearchRow: CommissionerSettingsSearchIndex.RowID?

    var body: some View {
        Section {
            if canEditSeasonScope, baselineScope == .fullSeason, !bowlContestStarted {
                Picker(SeasonScope.createSectionTitle, selection: seasonScopeBinding) {
                    ForEach(SeasonScope.allCases) { scope in
                        Text(scope.commissionerSummaryLabel).tag(scope)
                    }
                }
                .pickerStyle(.menu)
                .commissionerSearchHighlight(.leagueSeasonFormat, active: highlightedSearchRow)
            } else {
                LabeledContent(
                    SeasonScope.createSectionTitle,
                    value: rules.seasonScope.commissionerSummaryLabel
                )
                .commissionerSearchHighlight(.leagueSeasonFormat, active: highlightedSearchRow)
            }

            if rules.isBowlSeasonOnly {
                LabeledContent("Slate", value: rules.seasonScope.createBowlSlateLabel)
                LabeledContent("Bowl format", value: rules.seasonScope.createBowlModeLabel)
            }
        } header: {
            Text(SeasonScope.createSectionTitle)
        } footer: {
            Text(footerCopy)
        }
    }

    private var seasonScopeBinding: Binding<SeasonScope> {
        Binding(
            get: { rules.seasonScope },
            set: { newScope in
                guard !bowlContestStarted else { return }
                rules = CommissionerSeasonFormatSupport.rulesApplyingSeasonScopeChange(
                    from: baselineScope,
                    to: newScope,
                    draftRules: rules
                )
            }
        )
    }

    private var footerCopy: String {
        if canEditSeasonScope, baselineScope == .fullSeason {
            if bowlContestStarted {
                return CommissionerSeasonFormatSupport.bowlContestStartedFooter
            }
            return "Switch to Bowl season only during the postseason window. Saving asks you to confirm — the change can't be undone and members only see bowl-season weeks."
        }
        return rules.seasonScope.commissionerReadOnlyDetail
    }
}