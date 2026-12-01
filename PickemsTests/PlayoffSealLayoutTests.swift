import Foundation
import Testing
@testable import Pickems

struct PlayoffSealLayoutTests {
    @Test func laceAxisIsHorizontallyCenteredAt16And34pt() {
        for size in [16.0, 34.0] as [CGFloat] {
            let center = PlayoffSealLayout.map(
                x: PlayoffSealLayout.laceAxisX,
                y: PlayoffSealLayout.laceMidY,
                size: size
            )
            #expect(abs(center.x - size / 2) < 0.001)
            #expect(abs(center.y - size / 2) < 0.001)
        }
    }

    @Test func scaledPointsStayInsideArtworkBounds() {
        for size in [16.0, 34.0] as [CGFloat] {
            let top = PlayoffSealLayout.map(x: 32, y: 11.2, size: size)
            let bottom = PlayoffSealLayout.map(x: 32, y: 52.8, size: size)
            #expect(top.y >= 0)
            #expect(bottom.y <= size)
            #expect(top.x >= 0 && top.x <= size)
        }
    }

    @Test func scaleIsProportionalToViewBox() {
        let small = PlayoffSealLayout.map(x: 64, y: 64, size: 16)
        let large = PlayoffSealLayout.map(x: 64, y: 64, size: 34)
        let ratio = large.x / small.x
        #expect(abs(ratio - 34 / 16) < 0.001)
    }
}