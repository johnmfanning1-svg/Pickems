import Combine
import SwiftUI

/// Single 30 fps clock for all CFP sheen layers on the pick list.
enum PlayoffSheenPhase {
    static let period: TimeInterval = 4.2

    static func phase(at date: Date) -> CGFloat {
        let t = date.timeIntervalSinceReferenceDate
        return CGFloat((t / period).truncatingRemainder(dividingBy: 1))
    }

    struct Publisher: ViewModifier {
        @State private var phase = PlayoffCardSheen.midSweepPhase

        func body(content: Content) -> some View {
            content
                .environment(\.playoffSheenPhase, phase)
                .onReceive(Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()) { date in
                    phase = PlayoffSheenPhase.phase(at: date)
                }
        }
    }
}

private struct PlayoffSheenPhaseKey: EnvironmentKey {
    static let defaultValue = PlayoffCardSheen.midSweepPhase
}

extension EnvironmentValues {
    var playoffSheenPhase: CGFloat {
        get { self[PlayoffSheenPhaseKey.self] }
        set { self[PlayoffSheenPhaseKey.self] = newValue }
    }
}

extension View {
    func playoffSheenPhasePublisher() -> some View {
        modifier(PlayoffSheenPhase.Publisher())
    }
}
