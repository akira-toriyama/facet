import Testing
@testable import FacetView

/// t-67hz ①: the overview's mouse monitor, one decision table for the grid and
/// the rail. The grid used to run the PopupMenu guard first, so a menu opened
/// mid-press (`m`) swallowed the up event and `pointerBusy` stayed latched for
/// the overlay's whole lifetime.
struct OverviewPointerTests {

    @Test func theReleaseRunsEvenWhileAMenuIsOpen() {
        #expect(overviewPointerAction(for: .leftUp, menuOpen: true) == .release)
        #expect(overviewPointerAction(for: .leftUp, menuOpen: false) == .release)
    }

    @Test func anOpenMenuOwnsEveryOtherClick() {
        #expect(overviewPointerAction(for: .leftDown, menuOpen: true) == .pass)
        #expect(overviewPointerAction(for: .rightDown, menuOpen: true) == .pass)
    }

    @Test func withoutAMenuAPressFreezesAndARightClickOpensOne() {
        #expect(overviewPointerAction(for: .leftDown, menuOpen: false) == .press)
        #expect(overviewPointerAction(for: .rightDown, menuOpen: false) == .contextMenu)
    }
}
