import CoreGraphics
import SwiftUI
import Testing
@testable import FacetView

/// The grid's and the rail's mark badge: a pill down to 12×13 pt, a dot below.
struct MiniMarkBadgeTests {

    @Test func thePillGivesWayToTheDotOnlyOnATinyThumb() {
        #expect(miniMarkPillFits(CGSize(width: 12, height: 13)))
        #expect(!miniMarkPillFits(CGSize(width: 11.5, height: 13)))
        #expect(!miniMarkPillFits(CGSize(width: 12, height: 12.5)))
    }

    @Test @MainActor func theMarkIsSetInTheThemesFont() {
        func width(_ font: FontKind) -> CGFloat {
            var theme = ThemeSpec.terminal
            theme.font = font
            return NSHostingView(rootView: MiniMarkBadge(
                mark: "mail", thumbSize: CGSize(width: 80, height: 60),
                pal: resolve(theme))).fittingSize.width
        }
        #expect(width(.rounded) < width(.mono))
    }
}
