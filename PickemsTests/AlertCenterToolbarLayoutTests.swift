import CoreGraphics
import Testing
@testable import Pickems

/// Layout constants for the alert bell; badge copy/count formatting lives in `AlertCenterTests`.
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
