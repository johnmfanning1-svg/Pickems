import SwiftUI

/// Diagonal metallic highlight behind CFP card content (not over labels).
struct PlayoffCardSheen: View {
    let hostAppearance: ColorScheme
    var completed: Bool = false
    var phase: CGFloat
    var effectsMuted: Bool = false

    private var resolvedPhase: CGFloat {
        min(1, max(0, phase))
    }

    var body: some View {
        Group {
            if effectsMuted || PlayoffCardSheen.suppressedForMeasurement {
                Color.clear
            } else {
                ZStack {
                    GeometryReader { geometry in
                        let size = geometry.size
                        let travel = size.width + size.height
                        let offset = (resolvedPhase * 2 - 0.5) * travel
                        let band = max(size.width, size.height) * 0.22

                        Rectangle()
                            .fill(sheenGradient)
                            .frame(width: band, height: travel * 1.6)
                            .rotationEffect(.degrees(-32))
                            .offset(x: offset - size.width * 0.35, y: -size.height * 0.2)
                            .frame(width: size.width, height: size.height)
                            .clipped()
                    }
                    .blendMode(blendMode)
                    .opacity(surfaceOpacity)

                    if PlayoffCardSheen.contrastNegativeControlSheenOpacity != nil {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0),
                                        Color.white.opacity(0.65),
                                        Color.white.opacity(0)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .blendMode(.screen)
                            .opacity(0.85)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var blendMode: BlendMode {
        PlayoffCardSheen.contrastNegativeControlSheenOpacity != nil ? .screen : .softLight
    }

    private var surfaceOpacity: CGFloat {
        if PlayoffCardSheen.contrastNegativeControlSheenOpacity != nil {
            return PlayoffCardSheen.contrastNegativeControlSheenOpacity!
        }
        // Dark host: keep geometric label-region surface peak ≤ ~0.18 at mid-sweep.
        let base = hostAppearance == .dark ? 0.18 : 0.20
        return completed ? base * 0.88 : base
    }

    private var sheenGradient: LinearGradient {
        // Cool silver — visible sweep in chrome; label contrast uses surface luminance sampling.
        let core = hostAppearance == .dark ? 0.20 : 0.18
        return LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0), location: 0),
                .init(color: Color(red: 0.68, green: 0.71, blue: 0.76).opacity(core * 0.35), location: 0.32),
                .init(color: Color(red: 0.74, green: 0.76, blue: 0.80).opacity(core), location: 0.50),
                .init(color: Color(red: 0.68, green: 0.71, blue: 0.76).opacity(core * 0.35), location: 0.68),
                .init(color: Color.white.opacity(0), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

extension PlayoffCardSheen {
    /// Mid-sweep reference used for reduce-motion and regression snapshots.
    static let midSweepPhase: CGFloat = 0.46

    /// Maximum gamma-encoded background luma behind white labels (4.5:1 vs #FFFFFF).
    static let maxBackgroundLuminanceForWhiteText: CGFloat = 0.183

    struct AnimatedSweep: View {
        let hostAppearance: ColorScheme
        var completed: Bool = false

        @Environment(\.playoffSheenPhase) private var sharedPhase
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
        @Environment(\.colorSchemeContrast) private var colorSchemeContrast

        private var effectsMuted: Bool {
            reduceTransparency || colorSchemeContrast == .increased
        }

        private var resolvedPhase: CGFloat {
            if PlayoffCardSheen.usesFrozenSweepForTests || reduceMotion {
                return PlayoffCardSheen.midSweepPhase
            }
            return sharedPhase
        }

        var body: some View {
            PlayoffCardSheen(
                hostAppearance: hostAppearance,
                completed: completed,
                phase: resolvedPhase,
                effectsMuted: effectsMuted
            )
        }
    }

    static var usesFrozenSweepForTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["PLAYOFF_SHEEN_FROZEN"] == "1"
    }

    /// Set `PLAYOFF_SHEEN_DISABLED=1` to render cards without the sweep (contrast diagnostics).
    static var suppressedForMeasurement: Bool {
        ProcessInfo.processInfo.environment["PLAYOFF_SHEEN_DISABLED"] == "1"
    }

    /// Forces an unrealistically bright sweep so contrast regression tests must fail.
    static var contrastNegativeControlSheenOpacity: CGFloat? {
        ProcessInfo.processInfo.environment["PLAYOFF_SHEEN_CONTRAST_NEGATIVE_CONTROL"] == "1" ? 0.6 : nil
    }
}
