import CoreGraphics
import Testing
@testable import Pickems

struct AlertCenterToolbarLayoutTests {
    @Test func accessoryHitSizeMatchesSearchControl() {
        #expect(AlertCenterToolbarLayout.accessoryHitSizePoints == 44)
        #expect(AlertCenterToolbarLayout.bellPointSize >= 22)
        #expect(AlertCenterToolbarLayout.bellPointSize <= 24)
    }

    @Test func profileTeamThemeToolbarMatchesAccessoryMetrics() {
        #expect(AlertCenterToolbarLayout.bellPointSizePoints == 23)
        #expect(AlertCenterToolbarLayout.accessoryHitSize == CGFloat(44))
    }
}