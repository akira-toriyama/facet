import CoreGraphics
import Testing
@testable import FacetView

/// The grid's and the rail's mark badge: a pill down to 12×13 pt, a dot below.
struct MiniMarkBadgeTests {

    @Test func thePillGivesWayToTheDotOnlyOnATinyThumb() {
        #expect(miniMarkPillFits(CGSize(width: 12, height: 13)))
        #expect(!miniMarkPillFits(CGSize(width: 11.5, height: 13)))
        #expect(!miniMarkPillFits(CGSize(width: 12, height: 12.5)))
    }
}
