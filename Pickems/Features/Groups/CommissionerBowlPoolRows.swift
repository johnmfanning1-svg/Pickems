import SwiftUI

/// Bowl Bonanza custom pool controls inside Commissioner Settings (Mode B).
struct CommissionerBowlPoolRows: View {
    @Binding var settings: CFBBowlSeason.Settings
    let canEdit: Bool
    let editGate: CommissionerBowlPoolSupport.EditGate
    let catalogRows: [CommissionerBowlPoolSupport.CatalogRow]
    let catalogLoading: Bool
    var catalogError: String?
    var highlightedSearchRow: CommissionerSettingsSearchIndex.RowID?

    private var poolBinding: Binding<CFBBowlPlayoff.PoolRules> {
        Binding(
            get: { settings.pool ?? CFBBowlPlayoff.PoolRules() },
            set: { newValue in
                var next = settings
                next.pool = newValue
                settings = next
            }
        )
    }

    private var selectedIds: Set<String> {
        CommissionerBowlPoolSupport.selectedEventIds(in: settings.pool)
    }

    private var poolEditable: Bool {
        CommissionerBowlPoolSupport.poolControlsEditable(editGate: editGate, canEdit: canEdit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            slateScopePicker
            if settings.bowlPoolEnabled {
                playoffPicker
                catalogHeader
                catalogBody
            }
            if let footer = CommissionerBowlPoolSupport.editLockFooter(editGate), settings.bowlPoolEnabled {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
                    .padding(.top, 8)
            }
        }
        .listRowBackground(PickemsColors.cardBackground)
    }

    private var slateScopePicker: some View {
        Picker("Bowl Bonanza slate", selection: customPoolBinding) {
            Text(CommissionerBowlPoolSupport.allBowlsScopeLabel).tag(false)
            Text(CommissionerBowlPoolSupport.chooseBowlsScopeLabel).tag(true)
        }
        .accessibilityLabel("Bowl Bonanza slate, \(settings.bowlPoolEnabled ? CommissionerBowlPoolSupport.chooseBowlsScopeLabel : CommissionerBowlPoolSupport.allBowlsScopeLabel)")
        .pickerStyle(.menu)
        .disabled(!poolEditable)
        .commissionerSearchHighlight(.bowlPoolScope, active: highlightedSearchRow)
    }

    private var customPoolBinding: Binding<Bool> {
        Binding(
            get: { settings.bowlPoolEnabled },
            set: { enabled in
                settings = enabled
                    ? CommissionerBowlPoolSupport.enablingCustomPool(from: settings)
                    : CommissionerBowlPoolSupport.disablingCustomPool(from: settings)
            }
        )
    }

    private var playoffPicker: some View {
        Picker("Playoff games", selection: playoffBinding) {
            ForEach(CFBBowlPlayoff.PlayoffInclusion.allCases, id: \.self) { option in
                Text(option == .all ? "All" : "None").tag(option)
            }
        }
        .pickerStyle(.menu)
        .disabled(!poolEditable)
        .commissionerSearchHighlight(.bowlPlayoff, active: highlightedSearchRow)
    }

    private var playoffBinding: Binding<CFBBowlPlayoff.PlayoffInclusion> {
        Binding(
            get: { poolBinding.wrappedValue.playoffInclusion },
            set: { value in
                var pool = poolBinding.wrappedValue
                pool.playoffInclusion = value
                poolBinding.wrappedValue = pool
            }
        )
    }

    @ViewBuilder
    private var catalogHeader: some View {
        let count = selectedIds.count
        HStack {
            Text("\(count) bowl\(count == 1 ? "" : "s") selected")
                .font(.subheadline.weight(.medium))
            Spacer()
            if catalogLoading {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.top, 12)
        .commissionerSearchHighlight(.bowlPoolBowls, active: highlightedSearchRow)
    }

    @ViewBuilder
    private var catalogBody: some View {
        if let catalogError {
            Text(catalogError)
                .font(.caption)
                .foregroundStyle(PickemsColors.warning)
                .padding(.top, 6)
        } else if catalogLoading, catalogRows.isEmpty {
            Text("Loading bowl schedule…")
                .font(.caption)
                .foregroundStyle(PickemsColors.textSecondary)
                .padding(.top, 6)
        } else if catalogRows.isEmpty {
            Text("The bowl catalog unlocks after the CFP selection show.")
                .font(.caption)
                .foregroundStyle(PickemsColors.textSecondary)
                .padding(.top, 6)
        } else {
            ForEach(catalogRows) { row in
                bowlToggle(row)
            }
        }
    }

    private func bowlToggle(_ row: CommissionerBowlPoolSupport.CatalogRow) -> some View {
        Toggle(isOn: bowlSelectionBinding(row.espnEventId)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.subheadline)
                Text(row.matchup)
                    .font(.caption)
                    .foregroundStyle(PickemsColors.textSecondary)
                if row.teamsPending {
                    Text(CommissionerBowlPoolSupport.teamsFilledLaterHint)
                        .font(.caption2)
                        .foregroundStyle(PickemsColors.textSecondary)
                }
            }
        }
        .disabled(CommissionerBowlPoolSupport.catalogRowToggleDisabled(poolEditable: poolEditable))
        .opacity(CommissionerBowlPoolSupport.catalogRowOpacity(teamsPending: row.teamsPending))
    }

    private func bowlSelectionBinding(_ eventId: String) -> Binding<Bool> {
        Binding(
            get: { selectedIds.contains(eventId) },
            set: { on in
                let next = CommissionerBowlPoolSupport.toggleSelection(
                    eventId: eventId,
                    selected: on,
                    pool: settings.pool
                )
                var bowl = settings
                bowl.pool = next
                settings = bowl
            }
        )
    }
}