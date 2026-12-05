import CoreGraphics
import Testing
@testable import Pickems

struct AlertCenterToolbarLayoutTests {
    @Test func accessoryHitSizeMatchesSearchControl() {
        #expect(AlertCenterToolbarLayout.accessoryHitSizePoints == 44)
        #expect(AlertCenterToolbarLayout.bellPointSize >= 22)
        #expect(AlertCenterToolbarLayout.bellPointSize <= 24)
    }
}