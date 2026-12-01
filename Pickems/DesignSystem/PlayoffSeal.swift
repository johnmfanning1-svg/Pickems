import SwiftUI

/// Original V2 playoff mark: upright football with laces inside a gold ring (not an official CFP asset).
struct PlayoffSeal: View {
    var size: CGFloat = 34

    private var scale: CGFloat { size / 64 }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.067, green: 0.067, blue: 0.078))
                .overlay {
                    Circle()
                        .strokeBorder(goldGradient, lineWidth: 3.2 * scale)
                }

            PlayoffSealFootball()
                .stroke(
                    goldGradient,
                    style: StrokeStyle(lineWidth: 3.15 * scale, lineJoin: .round)
                )

            Path { path in
                path.move(to: CGPoint(x: 32, y: 21.5))
                path.addLine(to: CGPoint(x: 32, y: 42.5))
            }
            .stroke(Color(red: 0.91, green: 0.82, blue: 0.48), style: StrokeStyle(lineWidth: 2.85 * scale, lineCap: .round))

            ForEach(0..<stitchLines.count, id: \.self) { index in
                let line = stitchLines[index]
                Path { path in
                    path.move(to: line.start)
                    path.addLine(to: line.end)
                }
                .stroke(
                    Color(red: 0.91, green: 0.82, blue: 0.48),
                    style: StrokeStyle(lineWidth: 2.7 * scale, lineCap: .round)
                )
            }
        }
        .frame(width: 64 * scale, height: 64 * scale)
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

    private var stitchLines: [(start: CGPoint, end: CGPoint)] {
        [
            (CGPoint(x: 27.4, y: 25.5), CGPoint(x: 36.6, y: 25.5)),
            (CGPoint(x: 26.8, y: 32), CGPoint(x: 37.2, y: 32)),
            (CGPoint(x: 27.4, y: 38.5), CGPoint(x: 36.6, y: 38.5))
        ]
    }
}

private struct PlayoffSealFootball: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        let sx = w / 64
        let sy = h / 64

        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * sx, y: y * sy)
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

#Preview("Playoff seal") {
    ZStack {
        Color.black
        PlayoffSeal(size: 34)
            .shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1)
    }
    .padding(40)
}