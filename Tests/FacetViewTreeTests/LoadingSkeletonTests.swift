// t-67th — the `--loading` skeleton's content-ready rule, and the §D caption
// index the row menus title themselves with. Both used to live inside the
// AppKit tree (`SidebarView.update`'s signature short-circuit and its
// `sectionHeaderDisplay`); they are pure now, so they are pinned here against a
// real `TreeViewModel`.

import XCTest
import FacetCore
import FacetView
@testable import FacetViewTree

@MainActor
final class LoadingSkeletonTests: XCTestCase {

    private func win(_ id: Int, _ app: String, focused: Bool = false) -> Window {
        Window(id: WindowID(serverID: id), pid: id, appName: app, title: "",
               isFocused: focused, isFloating: false, frame: nil)
    }
    private func ws(_ i: Int, _ label: String, _ wins: [Window]) -> ProjectedSection {
        ProjectedSection(id: "ws:\(i)", label: label, windows: wins,
                         sourceWorkspaceIndex: i)
    }
    private func vm(_ sections: [ProjectedSection], active: Int? = 0) -> TreeViewModel {
        let m = TreeViewModel(palette: resolve(.terminal))
        m.apply(sections: sections, activeWorkspaceIndex: active)
        return m
    }

    /// Desktop 1: ws0 [Safari*, Terminal] · ws1 [] · ws2 [Mail]
    private var desktop1: [ProjectedSection] {
        [ws(0, "", [win(1, "Safari", focused: true), win(2, "Terminal")]),
         ws(1, "", []),
         ws(2, "", [win(3, "Mail")])]
    }

    // MARK: - LoadingSkeleton

    /// The mid-switch refreshes still carry the desktop being left: the
    /// skeleton must stay up through them, or the old tree flashes.
    func testHoldsWhileTheTreeStillShowsWhatItWasRaisedOver() {
        let m = vm(desktop1)
        var s = LoadingSkeleton()
        s.show(over: m.shownContent(macDesktop: 1))
        m.apply(sections: desktop1, activeWorkspaceIndex: 0)
        XCTAssertFalse(s.settle(on: m.shownContent(macDesktop: 1)))
        XCTAssertTrue(s.isShown)
    }

    func testNewContentDropsIt() {
        let m = vm(desktop1)
        var s = LoadingSkeleton()
        s.show(over: m.shownContent(macDesktop: 1))
        m.apply(sections: [ws(0, "", [win(9, "Xcode", focused: true)])],
                activeWorkspaceIndex: 0)
        XCTAssertTrue(s.settle(on: m.shownContent(macDesktop: 2)))
        XCTAssertFalse(s.isShown)
    }

    /// Two desktops can list the same windows (an empty one and another
    /// empty one, say): the ordinal the "Desktop N" band names is content too.
    func testADesktopChangeAloneDropsIt() {
        let m = vm(desktop1)
        var s = LoadingSkeleton()
        s.show(over: m.shownContent(macDesktop: 1))
        XCTAssertTrue(s.settle(on: m.shownContent(macDesktop: 2)))
        XCTAssertFalse(s.isShown)
    }

    /// The switch lands focus on another window: the fill moved, so this is
    /// new content even with the same rows.
    func testAFocusChangeDropsIt() {
        let m = vm(desktop1)
        var s = LoadingSkeleton()
        s.show(over: m.shownContent(macDesktop: 1))
        m.apply(sections: [ws(0, "", [win(1, "Safari"), win(2, "Terminal", focused: true)]),
                           ws(1, "", []),
                           ws(2, "", [win(3, "Mail")])],
                activeWorkspaceIndex: 0)
        XCTAssertTrue(s.settle(on: m.shownContent(macDesktop: 1)))
    }

    /// The keyboard cursor is not what the skeleton hides: moving it must not
    /// drop the skeleton early.
    func testMovingTheCursorDoesNotDropIt() {
        let m = vm(desktop1)
        var s = LoadingSkeleton()
        s.show(over: m.shownContent(macDesktop: 1))
        m.seedCursor()
        m.moveCursor(1)
        XCTAssertFalse(s.settle(on: m.shownContent(macDesktop: 1)))
        XCTAssertTrue(s.isShown)
    }

    /// The `MS` cap drops it whatever the tree shows; after that there is
    /// nothing left for a refresh to drop.
    func testClearDropsItWhateverTheTreeShows() {
        let m = vm(desktop1)
        var s = LoadingSkeleton()
        s.show(over: m.shownContent(macDesktop: 1))
        s.clear()
        XCTAssertFalse(s.isShown)
        XCTAssertFalse(s.settle(on: m.shownContent(macDesktop: 2)))
    }

    // MARK: - captionIndex(ofSection:)

    /// A search filter drops the zero-match sections from the rendered list,
    /// but the caption keeps the section's place in the whole tree — the
    /// number `--focus index:N` takes and the header row shows.
    func testCaptionIndexIgnoresTheSearchFilter() {
        let m = vm(desktop1)
        m.setQuery("Mail")
        XCTAssertEqual(m.renderedSections.map(\.id), ["ws:2"])
        XCTAssertEqual(m.captionIndex(ofSection: "ws:2"), 3)
        XCTAssertEqual(m.captionIndex(ofSection: "ws:0"), 1)
    }

    /// The caption follows the order the tree was fed (a session reorder is
    /// applied before `apply`), in the by-workspace degrade too (t-67hz ④:
    /// the degrade caption once read a stale section list instead).
    func testCaptionIndexFollowsTheFedOrder() {
        let m = vm([ws(2, "", [win(3, "Mail")]),
                    ws(0, "", [win(1, "Safari", focused: true)]),
                    ws(1, "", [])])
        XCTAssertEqual(m.captionIndex(ofSection: "ws:0"), 2)
        XCTAssertNil(m.captionIndex(ofSection: "ws:9"))
    }
}
