#if DEBUG
import SwiftUI
import UIKit

@MainActor
enum PlayoffFinalCardRenderer {
    static func comfortableRow(colorScheme: ColorScheme) -> some View {
        GamePickRow(
            game: PlayoffFinalCardFixture.game,
            selectedTeamId: "252",
            isDisabled: true,
            liveCard: PlayoffFinalCardFixture.liveCard,
            lockedCaption: "Locked at kickoff",
            showsSpread: true,
            onSelect: { _ in }
        )
        .padding(16)
        .pickemsScreenBackground()
        .environment(\.colorScheme, colorScheme)
        .preferredColorScheme(colorScheme)
    }

    static func renderComfortable(colorScheme: ColorScheme, width: CGFloat = 390) -> UIImage? {
        let content = comfortableRow(colorScheme: colorScheme)
            .frame(width: width)
        return ShareCardRenderer.render(
            content,
            proposedSize: ProposedViewSize(width: width, height: nil),
            scale: 2,
            colorScheme: colorScheme
        )
    }

    static func denseRow(colorScheme: ColorScheme) -> some View {
        GamePickRowDense(
            game: PlayoffFinalCardFixture.game,
            selectedTeamId: "252",
            isDisabled: true,
            liveCard: PlayoffFinalCardFixture.liveCard,
            lockedCaption: "Locked at kickoff",
            showsSpread: true,
            onSelect: { _ in }
        )
        .padding(16)
        .pickemsScreenBackground()
        .environment(\.colorScheme, colorScheme)
        .preferredColorScheme(colorScheme)
    }

    static func renderDense(colorScheme: ColorScheme, width: CGFloat = 390) -> UIImage? {
        let content = denseRow(colorScheme: colorScheme)
            .frame(width: width)
        return ShareCardRenderer.render(
            content,
            proposedSize: ProposedViewSize(width: width, height: nil),
            scale: 2,
            colorScheme: colorScheme
        )
    }

    static func renderComfortableCFP(
        game: SlateGame,
        liveCard: ESPNLiveGameCard?,
        selectedTeamId: String,
        isDisabled: Bool,
        colorScheme: ColorScheme,
        width: CGFloat = 390,
        measurement: PlayoffCFPRenderMeasurementOptions = PlayoffCFPRenderMeasurementOptions(),
        mergeProcessMeasurementEnvironment: Bool = true
    ) -> UIImage? {
        let opts = mergeProcessMeasurementEnvironment
            ? measurement.mergedWithEnvironmentFallback()
            : measurement
        let content = GamePickRow(
            game: game,
            selectedTeamId: selectedTeamId,
            isDisabled: isDisabled,
            liveCard: liveCard,
            lockedCaption: isDisabled ? "Locked at kickoff" : nil,
            showsSpread: true,
            onSelect: { _ in }
        )
        .padding(16)
        .pickemsScreenBackground()
        .environment(\.colorScheme, colorScheme)
        .environment(\.playoffContrastMeasurementHidesLabelText, opts.hidesLabelText)
        .environment(\.playoffSheenSuppressedForMeasurement, opts.sheenDisabled)
        .environment(\.playoffSheenLegacyNegativeControl, opts.legacyNegativeControlSheen)
        .environment(\.playoffSheenMeasurementPhase, opts.sheenPhase)
        .preferredColorScheme(colorScheme)
        .frame(width: width)
        return ShareCardRenderer.render(
            content,
            proposedSize: ProposedViewSize(width: width, height: nil),
            scale: 2,
            colorScheme: colorScheme
        )
    }
}
#endif
