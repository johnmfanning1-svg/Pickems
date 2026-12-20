import SwiftUI

/// Diagonal metallic highlight behind CFP card content (not over labels).
struct PlayoffCardSheen: View {
    let hostAppearance: ColorScheme
    var completed: Bool = false
    var phase: CGFloat
    var effectsMuted: Bool = false
    var suppressedForMeasurement: Bool = false
    var legacyNegativeControl: Bool = false

    private var resolvedPhase: CGFloat {
        min(1, max(0, phase))
    }

    var body: some View {
        Group {
            if effectsMuted || suppressedForMeasurement {
                Color.clear
            } else {
                GeometryReader { geometry in
                    let size = geometry.size
                    let travel = size.width + size.height
                    let offset = (resolvedPhase * 2 - 0.5) * travel
                    let band = max(size.width, size.height) * (legacyNegativeControl ? 0.22 : bandWidth)

                    Rectangle()
                        .fill(sheenGradient)
                        .frame(width: band, height: travel * 1.6)
                        .rotationEffect(.degrees(-32))
                        .offset(x: offset - size.width * 0.35, y: -size.height * 0.2)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                }
                .blendMode(.plusLighter)
                .opacity(surfaceOpacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var bandWidth: CGFloat {
        hostAppearance == .dark ? 0.40 : 0.38
    }

    private var surfaceOpacity: CGFloat {
        if legacyNegativeControl {
            return completed ? 0.58 * 0.88 : 0.58
        }
        let base = hostAppearance == .dark ? 0.74 : 0.64
        return completed ? base * 0.88 : base
    }

    private var sheenGradient: LinearGradient {
        if legacyNegativeControl {
            return LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0), location: 0),
                    .init(color: Color(red: 0.82, green: 0.84, blue: 0.88).opacity(0.10), location: 0.32),
                    .init(color: Color(red: 0.92, green: 0.93, blue: 0.96).opacity(0.55), location: 0.50),
                    .init(color: Color(red: 0.82, green: 0.84, blue: 0.88).opacity(0.10), location: 0.68),
                    .init(color: Color.white.opacity(0), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        let core = hostAppearance == .dark ? 0.72 : 0.62
        return LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0), location: 0),
                .init(color: Color(red: 0.72, green: 0.78, blue: 0.88).opacity(core * 0.40), location: 0.30),
                .init(color: Color(red: 0.88, green: 0.90, blue: 0.96).opacity(core), location: 0.50),
                .init(color: Color(red: 0.72, green: 0.78, blue: 0.88).opacity(core * 0.40), location: 0.70),
                .init(color: Color.white.opacity(0), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// Feathered multiply scrims **above** the sweep — only ink columns; open chrome stays bright.
struct PlayoffSheenInkCorridorAttenuation: View {
    let hostAppearance: ColorScheme

    fileprivate static let featherPoints: CGFloat = 24

    var body: some View {
        ZStack {
            if hostAppearance == .light {
                PlayoffSheenLightHostMultiplySoftening()
            }
            PlayoffSheenLabelCorridorBands(hostAppearance: hostAppearance)
        }
        .compositingGroup()
        .drawingGroup(opaque: false)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PlayoffSheenLabelCorridorBands: View {
    let hostAppearance: ColorScheme

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                featheredAttenuationBand(
                    normalized: CGRect(x: 0, y: 0, width: 1, height: 0.22),
                    size: size,
                    strength: hostAppearance == .dark ? 1.0 : scaled(0.97),
                    featherMultiplier: 0.42
                )
                featheredAttenuationBand(
                    normalized: CGRect(x: 0, y: 0.45, width: 0.34, height: 0.40),
                    size: size,
                    strength: scaled(0.58),
                    featherMultiplier: 1.28
                )
                featheredAttenuationBand(
                    normalized: CGRect(x: 0.37, y: 0.50, width: 0.26, height: 0.14),
                    size: size,
                    strength: hostAppearance == .dark ? 0.98 : scaled(0.94),
                    featherMultiplier: 1.1
                )
                featheredAttenuationBand(
                    normalized: CGRect(x: 0.37, y: 0.63, width: 0.26, height: 0.10),
                    size: size,
                    strength: hostAppearance == .dark ? 0.94 : scaled(0.56),
                    featherMultiplier: 1.05
                )
                featheredAttenuationBand(
                    normalized: CGRect(x: 0.66, y: 0.45, width: 0.34, height: 0.40),
                    size: size,
                    strength: scaled(0.58),
                    featherMultiplier: 1.28
                )
                featheredAttenuationBand(
                    normalized: CGRect(x: 0.58, y: 0.34, width: 0.40, height: 0.28),
                    size: size,
                    strength: scaled(0.70)
                )
                featheredAttenuationBand(
                    normalized: CGRect(x: 0, y: 0.70, width: 1, height: 0.26),
                    size: size,
                    strength: scaled(0.38)
                )
                featheredAttenuationBand(
                    normalized: CGRect(x: 0.34, y: 0.56, width: 0.32, height: 0.16),
                    size: size,
                    strength: hostAppearance == .dark ? 0.95 : scaled(0.44)
                )
                featheredAttenuationBand(
                    normalized: CGRect(x: 0.58, y: 0.72, width: 0.40, height: 0.18),
                    size: size,
                    strength: hostAppearance == .dark ? 0.98 : scaled(0.62)
                )
            }
        }
        .compositingGroup()
        .blendMode(.multiply)
    }

    private func scaled(_ base: CGFloat) -> CGFloat {
        guard hostAppearance == .light else { return base }
        return min(0.96, base * 1.55)
    }

    private func featheredAttenuationBand(
        normalized: CGRect,
        size: CGSize,
        strength: CGFloat,
        featherMultiplier: CGFloat = 1
    ) -> some View {
        let feather = PlayoffSheenInkCorridorAttenuation.featherPoints * featherMultiplier
        let coreWidth = max(1, normalized.width * size.width)
        let coreHeight = max(1, normalized.height * size.height)
        let centerX = (normalized.minX + normalized.width * 0.5) * size.width
        let centerY = (normalized.minY + normalized.height * 0.5) * size.height

        return Rectangle()
            .fill(Color(red: 0.02, green: 0.02, blue: 0.035).opacity(strength))
            .frame(width: coreWidth, height: coreHeight)
            .padding(feather)
            .blur(radius: feather * 0.95)
            .padding(-feather)
            .position(x: centerX, y: centerY)
    }
}

private struct PlayoffSheenLightHostMultiplySoftening: View {
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.05), location: 0),
                    .init(color: Color.black.opacity(0.06), location: 0.45),
                    .init(color: Color.black.opacity(0.08), location: 0.78),
                    .init(color: Color.black.opacity(0.07), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: size.width, height: size.height)
        }
        .blur(radius: PlayoffSheenInkCorridorAttenuation.featherPoints * 0.40)
        .blendMode(.multiply)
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
        @Environment(\.playoffSheenMeasurementPhase) private var measurementPhase
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
        @Environment(\.colorSchemeContrast) private var colorSchemeContrast
        @Environment(\.playoffSheenSuppressedForMeasurement) private var sheenSuppressedForMeasurement
        @Environment(\.playoffSheenLegacyNegativeControl) private var legacyNegativeControl

        private var effectsMuted: Bool {
            reduceTransparency || colorSchemeContrast == .increased
        }

        private var resolvedPhase: CGFloat {
            if let measurementPhase {
                return min(1, max(0, measurementPhase))
            }
            if PlayoffCardSheen.usesFrozenSweepForTests || reduceMotion {
                return PlayoffCardSheen.midSweepPhase
            }
            return sharedPhase
        }

        var body: some View {
            ZStack {
                PlayoffCardSheen(
                    hostAppearance: hostAppearance,
                    completed: completed,
                    phase: resolvedPhase,
                    effectsMuted: effectsMuted,
                    suppressedForMeasurement: sheenSuppressedForMeasurement,
                    legacyNegativeControl: legacyNegativeControl
                )
                if !effectsMuted && !sheenSuppressedForMeasurement && !legacyNegativeControl {
                    PlayoffSheenInkCorridorAttenuation(hostAppearance: hostAppearance)
                }
            }
        }
    }

    static var usesFrozenSweepForTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["PLAYOFF_SHEEN_FROZEN"] == "1"
    }
}