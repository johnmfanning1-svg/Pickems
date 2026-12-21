import SwiftUI

extension GamePickRowPresentation.PickResultTone {
    var color: Color {
        switch self {
        case .success: return PickemsColors.success
        case .lost: return PickemsColors.lost
        case .secondary: return PickemsColors.textSecondary
        case .warning: return PickemsColors.warning
        }
    }
}

struct GamePickRow: View {
    let game: SlateGame
    let selectedTeamId: String?
    var isDisabled: Bool = false
    var liveCard: ESPNLiveGameCard? = nil
    var homeRank: Int? = nil
    var awayRank: Int? = nil
    var showConfidenceToggle: Bool = false
    var isConfidence: Bool = false
    var onConfidenceToggle: (() -> Void)? = nil
    /// Shown when the row is disabled because this game has locked.
    var lockedCaption: String? = nil
    var showsSpread: Bool = true
    var winResultTitle: String = "Covered"
    let onSelect: (String) -> Void
    @Environment(\.themePalette) private var theme
    @Environment(\.colorScheme) private var hostAppearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playoffContrastMeasurementHidesLabelText) private var hidesLabelTextForContrast
    @State private var watching = false
    @State private var bounceToken = 0
    @State private var successPulse = false

    private var resolvedAwayRank: Int? {
        GamePickRowPresentation.resolvedRank(explicit: awayRank, live: liveCard?.awayCuratedRank)
    }

    private var resolvedHomeRank: Int? {
        GamePickRowPresentation.resolvedRank(explicit: homeRank, live: liveCard?.homeCuratedRank)
    }

    private var displayedStatus: SlateGame.GameStatus {
        liveCard?.status ?? game.status
    }

    private var scoreColumn: GamePickRowPresentation.ComfortableScoreColumn? {
        GamePickRowPresentation.comfortableScoreColumn(
            from: GamePickRowPresentation.statusColumn(
                game: game,
                liveCard: liveCard,
                isDisabled: isDisabled
            )
        )
    }

    private var showsResultBadge: Bool {
        guard displayedStatus == .final || displayedStatus == .voided,
              let result = liveCard?.pickResult else { return false }
        return result != .pending
    }

    private var isPlayoffGame: Bool {
        game.isPlayoff == true
    }

    private var isPlayoffCompleted: Bool {
        isPlayoffGame && displayedStatus == .final
    }

    private var playoffInk: PlayoffChrome.PlayoffInkTokens {
        PlayoffChrome.ink(hostAppearance: hostAppearance)
    }

    /// Locked/final playoff picks: full-strength team marks and abbreviations (not system disabled gray).
    private var playoffLockedPickControls: Bool {
        isPlayoffGame && isDisabled
    }

    var body: some View {
        Group {
            if isPlayoffGame {
                PlayoffCardChrome(
                    eventNote: game.eventNote,
                    isCompleted: isPlayoffCompleted,
                    awayTeamId: game.awayTeamId,
                    homeTeamId: game.homeTeamId,
                    winnerTeamId: game.winnerTeamId
                ) {
                    pickRowContent
                }
            } else {
                PickemsCard(
                    padding: EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
                ) {
                    pickRowContent
                }
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(successPulse ? PickemsColors.success : Color.clear, lineWidth: 1.5)
                .animation(.easeOut(duration: 0.6), value: successPulse)
                .allowsHitTesting(false)
        }
        .opacity(
            GamePickRowPresentation.rowOpacity(
                isDisabled: isDisabled,
                isPlayoffGame: isPlayoffGame,
                status: displayedStatus,
                dense: false
            )
        )
        .accessibilityElement(children: .contain)
        .onAppear {
            watching = displayedStatus != .final && displayedStatus != .voided
        }
        .onChange(of: watch) { old, new in
            celebrateIfNeeded(from: old, to: new)
        }
    }

    private var pickRowContent: some View {
        VStack(spacing: PickemsSpacing.xs) {
            HStack {
                teamButton(
                    teamId: game.awayTeamId,
                    name: game.awayTeamAbbreviation,
                    logo: game.awayTeamLogoURL,
                    rank: resolvedAwayRank,
                    caption: "Away"
                )
                centerColumn
                teamButton(
                    teamId: game.homeTeamId,
                    name: game.homeTeamAbbreviation,
                    logo: game.homeTeamLogoURL,
                    rank: resolvedHomeRank,
                    caption: "Home"
                )
            }

            metaRow

            if showConfidenceToggle {
                Button {
                    onConfidenceToggle?()
                } label: {
                    Label(
                        isConfidence ? "Confidence pick (2x)" : "Make confidence pick",
                        systemImage: isConfidence ? "bolt.circle.fill" : "bolt.circle"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isConfidence ? theme.accent : PickemsColors.textSecondary)
                }
                .disabled(isDisabled)
            }

            if let lockedCaption, !hidesLabelTextForContrast {
                Label(lockedCaption, systemImage: "lock.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PickemsColors.textSecondary)
            }
        }
    }

    private var watch: GamePickRowPresentation.PickWatch {
        GamePickRowPresentation.PickWatch(status: displayedStatus, result: liveCard?.pickResult)
    }

    private var centerColumn: some View {
        let inkHidden = hidesLabelTextForContrast
        return VStack(spacing: 2) {
            Text(game.matchupSeparator)
                .font(.caption.weight(.semibold))
                .foregroundStyle(
                    inkHidden
                        ? Color.clear
                        : (isPlayoffGame ? playoffInk.textPrimary.color : PickemsColors.textSecondary)
                )
            if let scoreColumn {
                if !scoreColumn.score.isEmpty {
                    Text(scoreColumn.score)
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(
                            inkHidden
                                ? Color.clear
                                : (isPlayoffGame ? playoffInk.textPrimary.color : PickemsColors.textPrimary)
                        )
                        .fixedSize()
                }
                Text(scoreColumn.caption)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(
                        inkHidden
                            ? Color.clear
                            : (scoreColumn.captionIsVoided
                                ? GamePickRowPresentation.voidedStatusLabelColor(
                                    hostAppearance: hostAppearance,
                                    onPlayoffGlass: isPlayoffGame
                                )
                                : (scoreColumn.captionIsLive
                                    ? (isPlayoffGame
                                        ? PlayoffChrome.liveQuarterCaptionColor(
                                            awayTeamId: game.awayTeamId,
                                            homeTeamId: game.homeTeamId,
                                            winnerTeamId: game.winnerTeamId,
                                            isFinal: isPlayoffCompleted,
                                            hostAppearance: hostAppearance,
                                            glassCompleted: isPlayoffCompleted
                                        )
                                        : PickemsColors.warning)
                                    : (isPlayoffGame && isPlayoffCompleted
                                        ? playoffInk.textPrimary.color
                                        : (isPlayoffGame
                                            ? playoffInk.textSecondary.color
                                            : PickemsColors.textSecondary))))
                    )
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHidden(inkHidden)
    }

    private var metaRow: some View {
        HStack(alignment: .center, spacing: PickemsSpacing.xs) {
            Text(game.kickoffMetaLine)
                .font(.caption)
                .foregroundStyle(
                    hidesLabelTextForContrast
                        ? Color.clear
                        : (isPlayoffGame ? playoffInk.textPrimary.color : PickemsColors.textSecondary)
                )
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(hidesLabelTextForContrast)
            if showsResultBadge, let result = liveCard?.pickResult, !hidesLabelTextForContrast {
                pickResultBadge(result)
            } else if showsSpread {
                LockedSpreadLabel(
                    lockedText: game.favoriteSpreadDisplay,
                    liveText: liveCard?.liveSpreadLabel,
                    isLocked: true,
                    isFinal: displayedStatus == .final,
                    font: .caption.weight(.semibold),
                    lockedColor: isPlayoffGame ? playoffInk.textPrimary.color : PickemsColors.textSecondary,
                    lockedPillTitle: "Line locked",
                    lockedPillColor: isPlayoffGame ? playoffInk.pillText.color : nil,
                    pillStrokeOpacity: isPlayoffGame ? playoffInk.pillStrokeOpacity : 0.55
                )
                .multilineTextAlignment(.trailing)
            }
        }
    }

    @ViewBuilder
    private func pickResultBadge(_ result: ESPNLiveGameCard.PickResult) -> some View {
        Label(
            GamePickRowPresentation.resultBadgeTitle(result, winTitle: winResultTitle),
            systemImage: resultSymbol(result)
        )
        .font(.caption.weight(.semibold))
        .foregroundStyle(
            isPlayoffGame && result == .win
                ? playoffInk.covered.color
                : GamePickRowPresentation.pickResultTone(result).color
        )
        .symbolEffect(.bounce, value: reduceMotion ? 0 : bounceToken)
    }

    private func resultSymbol(_ result: ESPNLiveGameCard.PickResult) -> String {
        switch result {
        case .win: return "checkmark.circle.fill"
        case .loss: return "xmark.circle.fill"
        case .push: return "minus.circle.fill"
        case .pending: return "clock.fill"
        case .voided: return "slash.circle"
        }
    }

    private func celebrateIfNeeded(
        from _: GamePickRowPresentation.PickWatch,
        to new: GamePickRowPresentation.PickWatch
    ) {
        if new.status != .final, new.status != .voided {
            watching = true
            return
        }
        guard watching, let result = new.result, result != .pending else { return }
        guard let effect = CelebrationPolicy.watchingEffect(
            wasWatching: true,
            becameFinal: true,
            result: result,
            winTitle: winResultTitle,
            awayName: game.awayTeamName,
            homeName: game.homeTeamName,
            isNeutral: game.isNeutralSite
        ) else {
            watching = false
            return
        }
        watching = false
        AccessibilityNotification.Announcement(effect.announcement).post()
        guard effect.feedback == .success else { return }
        PickemsHaptics.success()
        if !reduceMotion {
            bounceToken += 1
        }
        successPulse = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            successPulse = false
        }
    }

    /// Empty string is treated as no pick so a cleared Pickem can be tapped again.
    private var resolvedSelectedTeamId: String? {
        GamePickRowPresentation.resolvedSelectedTeamId(selectedTeamId)
    }

    private func pickAccent(for teamId: String) -> Color {
        isPlayoffGame
            ? PlayoffPickAccent.resolved(
                forTeamId: teamId,
                glassCompleted: isPlayoffCompleted,
                hostAppearance: hostAppearance
            )
            : theme.accent
    }

    private func checkmarkFill(for teamId: String) -> Color {
        guard isPlayoffGame else { return theme.accent }
        let rgb = PlayoffPickAccent.resolvedRGB(
            forTeamId: teamId,
            glassCompleted: isPlayoffCompleted,
            hostAppearance: hostAppearance
        )
        return ColorContrast.onAccent(for: rgb).color
    }

    @ViewBuilder
    private func checkmarkIcon(teamId: String, accent: Color) -> some View {
        let icon = Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 14, weight: .semibold))
        if isPlayoffGame {
            icon
                .symbolRenderingMode(.palette)
                .foregroundStyle(checkmarkFill(for: teamId), accent)
        } else {
            icon.foregroundStyle(theme.accent)
        }
    }

    private func teamButton(
        teamId: String,
        name: String,
        logo: String?,
        rank: Int?,
        caption: String
    ) -> some View {
        let isSelected = resolvedSelectedTeamId == teamId
        let accent = pickAccent(for: teamId)
        let access = GamePickRowPresentation.teamAccessibility(
            caption: caption,
            abbreviation: name,
            rank: rank,
            isSelected: isSelected,
            isDisabled: isDisabled,
            lockedCaption: lockedCaption,
            showsSpread: showsSpread
        )
        let button = Button {
            guard !isDisabled else { return }
            PickemsHaptics.selection()
            // Tap again to clear the Pickem only — never the slate Selection.
            onSelect(isSelected ? "" : teamId)
        } label: {
            let inkHidden = hidesLabelTextForContrast
            VStack(spacing: 2) {
                TeamMark(
                    logoURL: logo,
                    abbreviation: name,
                    teamId: teamId,
                    rank: rank,
                    size: 28,
                    showsAbbreviationFallback: false,
                    primaryPlaceholderIcon: playoffLockedPickControls
                )
                .opacity(inkHidden ? 0.001 : 1)
                .accessibilityHidden(inkHidden)
                Text(name)
                    .font(.body.weight(.semibold))
            }
            .foregroundStyle(
                inkHidden
                    ? Color.clear
                    : (playoffLockedPickControls || isPlayoffGame
                        ? PlayoffChrome.teamNameInk(hostAppearance: hostAppearance)
                        : PickemsColors.textPrimary)
            )
            .padding(.vertical, PickemsSpacing.xs)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background {
                if inkHidden {
                    Color.clear
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            isSelected
                                ? accent.opacity(isPlayoffGame ? PlayoffChrome.pickFillOpacity : 0.22)
                                : Color.clear
                        )
                }
            }
            .overlay {
                if !inkHidden {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isSelected ? accent : Color.clear, lineWidth: 1.5)
                }
            }
            .overlay {
                if isPlayoffGame, isSelected, !inkHidden {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(PlayoffChrome.pickStrokeHalo, lineWidth: 1)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected, !inkHidden {
                    checkmarkIcon(teamId: teamId, accent: accent)
                        .padding(PickemsSpacing.xxs)
                        .accessibilityHidden(true)
                }
            }
            .animation(.snappy(duration: 0.2), value: isSelected)
        }

        return Group {
            if playoffLockedPickControls {
                button.buttonStyle(PlayoffLockedPickButtonStyle())
            } else if isPlayoffGame {
                button.buttonStyle(.plain)
            } else {
                button
            }
        }
        .disabled(isDisabled)
        .accessibilityLabel(access.label)
        .accessibilityAddTraits(access.isSelected ? [.isSelected] : [])
        .accessibilityHint(access.hint)
    }
}

#if DEBUG
#Preview("CFP final comfortable light", traits: .sizeThatFitsLayout) {
    ScrollView {
        PlayoffFinalCardRenderer.comfortableRow(colorScheme: .light)
    }
}

#Preview("CFP final comfortable dark", traits: .sizeThatFitsLayout) {
    ScrollView {
        PlayoffFinalCardRenderer.comfortableRow(colorScheme: .dark)
    }
}
#endif
