import SwiftUI

/// Diagonal metallic highlight behind CFP card content (not over labels).
struct PlayoffCardSheen: View {
    var completed: Bool = false
    /// When set, pins the sweep for deterministic renders/tests (0…1 cycle).
    var frozenPhase: CGFloat? = nil

    @Environment(\.colorScheme) private var hostColorScheme

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let phase = resolvedPhase
            let travel = size.width + size.height
            let offset = (phase * 2 - 0.5) * travel
            let band = max(size.width, size.height) * 0.22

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
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var resolvedPhase: CGFloat {
        min(1, max(0, frozenPhase ?? Self.midSweepPhase))
    }

    private var surfaceOpacity: CGFloat {
        let base = hostColorScheme == .dark ? 0.58 : 0.40
        return completed ? base * 0.88 : base
    }

    private var sheenGradient: LinearGradient {
        LinearGradient(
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
}

extension PlayoffCardSheen {
    /// Mid-sweep reference used for reduce-motion and regression snapshots.
    static let midSweepPhase: CGFloat = 0.46

    /// Animated sheen timeline (host appearance, not card-local `.dark` override).
    struct AnimatedSweep: View {
        var completed: Bool = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            if PlayoffCardSheen.usesFrozenSweepForTests || reduceMotion {
                PlayoffCardSheen(completed: completed, frozenPhase: PlayoffCardSheen.midSweepPhase)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let period: TimeInterval = 4.2
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let phase = CGFloat((t / period).truncatingRemainder(dividingBy: 1))
                    PlayoffCardSheen(completed: completed, frozenPhase: phase)
                }
            }
        }
    }

    static var usesFrozenSweepForTests: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["PLAYOFF_SHEEN_FROZEN"] == "1"
        #else
        false
        #endif
    }
}