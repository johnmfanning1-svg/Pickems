import SwiftUI

/// Maps the 64×64 playoff seal artwork into any square layout size.
enum PlayoffSealLayout {
    static let viewBox: CGFloat = 64
    static let laceAxisX: CGFloat = 32
    static let laceMidY: CGFloat = 32

    static func map(x: CGFloat, y: CGFloat, size: CGFloat) -> CGPoint {
        let scale = size / viewBox
        return CGPoint(x: x * scale, y: y * scale)
    }
}

/// Original V2 playoff mark: upright football with laces inside a gold ring (not an official CFP asset).
struct PlayoffSeal: View {
    var size: CGFloat = 34
    var lightFill: Bool = false

    private var scale: CGFloat { size / PlayoffSealLayout.viewBox }

    private var innerFill: Color {
        lightFill
            ? Color(red: 255 / 255, green: 252 / 255, blue: 244 / 255)
            : Color(red: 0.067, green: 0.067, blue: 0.078)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(innerFill)
                .overlay {
                    Circle()
                        .strokeBorder(goldGradient, lineWidth: 3.2 * scale)
                }

            PlayoffSealFootball()
                .stroke(
                    goldGradient,
                    style: StrokeStyle(lineWidth: 3.15 * scale, lineJoin: .round)
                )

            PlayoffSealLace()
                .stroke(
                    Color(red: 0.91, green: 0.82, blue: 0.48),
                    style: StrokeStyle(lineWidth: 2.85 * scale, lineCap: .round)
                )

            PlayoffSealStitches()
                .stroke(
                    Color(red: 0.91, green: 0.82, blue: 0.48),
                    style: StrokeStyle(lineWidth: 2.7 * scale, lineCap: .round)
                )
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var goldGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.94, green: 0.85, blue: 0.54),
                Color(red: 0.79, green: 0.64, blue: 0.30),
                Color(red: 0.55, green: 0.43, blue: 0.16)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

private enum PlayoffSealPath {
    static func point(x: CGFloat, y: CGFloat, in rect: CGRect) -> CGPoint {
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        let mapped = PlayoffSealLayout.map(x: x, y: y, size: side)
        return CGPoint(x: origin.x + mapped.x, y: origin.y + mapped.y)
    }
}

private struct PlayoffSealFootball: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            PlayoffSealPath.point(x: x, y: y, in: rect)
        }

        path.move(to: pt(32, 11.2))
        path.addCurve(to: pt(51.4, 32), control1: pt(46.2, 16.2), control2: pt(51.4, 23.8))
        path.addCurve(to: pt(32, 52.8), control1: pt(51.4, 40.2), control2: pt(46.2, 47.8))
        path.addCurve(to: pt(12.6, 32), control1: pt(17.8, 47.8), control2: pt(12.6, 40.2))
        path.addCurve(to: pt(32, 11.2), control1: pt(12.6, 23.8), control2: pt(17.8, 16.2))
        path.closeSubpath()
        return path
    }
}

private struct PlayoffSealLace: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: PlayoffSealPath.point(x: 32, y: 21.5, in: rect))
        path.addLine(to: PlayoffSealPath.point(x: 32, y: 42.5, in: rect))
        return path
    }
}

private struct PlayoffSealStitches: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            PlayoffSealPath.point(x: x, y: y, in: rect)
        }
        path.move(to: pt(27.4, 25.5))
        path.addLine(to: pt(36.6, 25.5))
        path.move(to: pt(26.8, 32))
        path.addLine(to: pt(37.2, 32))
        path.move(to: pt(27.4, 38.5))
        path.addLine(to: pt(36.6, 38.5))
        return path
    }
}

#Preview("Playoff seal") {
    ZStack {
        Color.black
        PlayoffSeal(size: 34)
            .shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1)
    }
    .padding(40)
}