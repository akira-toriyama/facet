import XCTest
import FacetCore
import ListCore
@testable import FacetViewTree

/// The tree's drop semantics — one rule set shared by the commit
/// (`Controller.treeDrop`) and sill's `dropTargetValidator`.
final class TreeDropResolutionTests: XCTestCase {

    fileprivate func win(_ id: Int, _ app: String) -> Window {
        Window(id: WindowID(serverID: id), pid: id, appName: app, title: "",
               isFocused: false, isFloating: false, frame: nil)
    }
    fileprivate func sec(_ id: String, _ type: ProjectedSectionType,
                         _ wins: [Window], src: Int?) -> ProjectedSection {
        ProjectedSection(id: id, label: id, windows: wins,
                         sourceWorkspaceIndex: src, sectionType: type)
    }
    fileprivate func drag(_ src: TreeItemID) -> ListCore.DragContext<TreeItemID> {
        ListCore.DragContext(sourceID: src, memberIDs: [src])
    }
    fileprivate func onto(_ id: TreeItemID) -> ListCore.DropTarget<TreeItemID> {
        ListCore.DropTarget(placement: .onto(id: id))
    }
    fileprivate func between(_ id: TreeItemID?) -> ListCore.DropTarget<TreeItemID> {
        ListCore.DropTarget(placement: .between(beforeID: id))
    }

    /// ws:0 [w1], ws:1 [w2] — the ordinary two-workspace tree.
    fileprivate func twoSections() -> [ProjectedSection] {
        [sec("ws:0", .workspace, [win(1, "Safari")], src: 0),
         sec("ws:1", .workspace, [win(2, "Terminal")], src: 1)]
    }

    // MARK: chunk (section reorder)

    func testChunkToAHeaderBoundaryResolves() {
        let r = resolveTreeDrop(drag(.header("ws:1")), between(.header("ws:0")),
                                sections: twoSections(), sectionMode: true,
                                isolateDesktop: false)
        XCTAssertEqual(r, .chunk(boundary: 0))
    }

    func testChunkToTheEndGapResolvesToTheCount() {
        let r = resolveTreeDrop(drag(.header("ws:0")), between(nil),
                                sections: twoSections(), sectionMode: true,
                                isolateDesktop: false)
        XCTAssertEqual(r, .chunk(boundary: 2))
    }

    /// The affordance sill drew on a WINDOW gap did nothing on release —
    /// rejecting it here removes the promise as well as the no-op.
    func testChunkOverAWindowGapIsRejected() {
        let r = resolveTreeDrop(drag(.header("ws:0")),
                                between(.window(section: "ws:1", WindowID(serverID: 2))),
                                sections: twoSections(), sectionMode: true,
                                isolateDesktop: false)
        XCTAssertNil(r)
    }

    /// An isolate desktop's sections are matched-then-holding by construction;
    /// the AppKit tree gated mode-4 on `!isolateDesktop` and the pointer path
    /// lost it in the render swap.
    func testChunkOnAnIsolateDesktopIsRejected() {
        let secs = [sec("iso:matched", .matched, [win(1, "Safari")], src: nil),
                    sec("iso:holding", .holding, [win(2, "Terminal")], src: nil)]
        let r = resolveTreeDrop(drag(.header("iso:matched")), between(nil),
                                sections: secs, sectionMode: true, isolateDesktop: true)
        XCTAssertNil(r)
    }

    func testChunkInTheDegradePathIsRejected() {
        let r = resolveTreeDrop(drag(.header("ws:0")), between(nil),
                                sections: twoSections(), sectionMode: false,
                                isolateDesktop: false)
        XCTAssertNil(r)
    }

    // MARK: window moves

    func testWindowOntoARowInAnotherSectionResolves() {
        let r = resolveTreeDrop(drag(.window(section: "ws:0", WindowID(serverID: 1))),
                                onto(.window(section: "ws:1", WindowID(serverID: 2))),
                                sections: twoSections(), sectionMode: true,
                                isolateDesktop: false)
        XCTAssertEqual(r, .window(id: WindowID(serverID: 1), from: 0, to: 1))
    }

    /// A refresh that puts a section above these two moves both down. A window
    /// id from before it still names its section.
    func testIdsFromBeforeASectionAppearedAboveResolve() {
        let refreshed = [sec("ws:9", .workspace, [win(9, "Notes")], src: 9)] + twoSections()
        for sectionMode in [true, false] {
            let r = resolveTreeDrop(drag(.window(section: "ws:0", WindowID(serverID: 1))),
                                    onto(.window(section: "ws:1", WindowID(serverID: 2))),
                                    sections: refreshed, sectionMode: sectionMode,
                                    isolateDesktop: false)
            XCTAssertEqual(r, .window(id: WindowID(serverID: 1), from: 1, to: 2))
        }
    }

    /// The window left the section its id names (a refresh landed mid-drag).
    func testIdsOfAWindowThatLeftItsSectionAreRejected() {
        let refreshed = [sec("ws:0", .workspace, [], src: 0),
                         sec("ws:1", .workspace, [win(1, "Safari")], src: 1),
                         sec("ws:2", .workspace, [win(2, "Terminal")], src: 2)]
        let stale = TreeItemID.window(section: "ws:0", WindowID(serverID: 1))
        let safari = TreeItemID.window(section: "ws:1", WindowID(serverID: 1))
        let terminal = TreeItemID.window(section: "ws:2", WindowID(serverID: 2))
        for sectionMode in [true, false] {
            func resolve(_ s: TreeItemID, _ t: ListCore.DropTarget<TreeItemID>) -> TreeDropResolution? {
                resolveTreeDrop(drag(s), t, sections: refreshed,
                                sectionMode: sectionMode, isolateDesktop: false)
            }
            XCTAssertNil(resolve(stale, onto(terminal)), "the source")
            XCTAssertNil(resolve(terminal, onto(stale)), "the row dropped onto")
            XCTAssertNil(resolve(terminal, between(stale)), "the row below the gap")
            XCTAssertEqual(resolve(safari, onto(terminal)),
                           .window(id: WindowID(serverID: 1), from: 1, to: 2))
        }
    }

    func testWindowOntoItsOwnSectionIsRejected() {
        let r = resolveTreeDrop(drag(.window(section: "ws:0", WindowID(serverID: 1))),
                                onto(.header("ws:0")),
                                sections: twoSections(), sectionMode: true,
                                isolateDesktop: false)
        XCTAssertNil(r)
    }

    /// t-63h2: a holding row is display-only — inert as a SOURCE …
    func testWindowDraggedOutOfAHoldingSectionIsRejected() {
        let secs = [sec("iso:matched", .matched, [win(1, "Safari")], src: nil),
                    sec("iso:holding", .holding, [win(2, "Terminal")], src: nil)]
        let r = resolveTreeDrop(drag(.window(section: "iso:holding", WindowID(serverID: 2))),
                                onto(.window(section: "iso:matched", WindowID(serverID: 1))),
                                sections: secs, sectionMode: true, isolateDesktop: true)
        XCTAssertNil(r)
    }

    /// … and as a DESTINATION (its membership is the match's complement, not a place).
    func testWindowDroppedIntoAHoldingSectionIsRejected() {
        let secs = [sec("iso:matched", .matched, [win(1, "Safari")], src: nil),
                    sec("iso:holding", .holding, [win(2, "Terminal")], src: nil)]
        let r = resolveTreeDrop(drag(.window(section: "iso:matched", WindowID(serverID: 1))),
                                onto(.window(section: "iso:holding", WindowID(serverID: 2))),
                                sections: secs, sectionMode: true, isolateDesktop: true)
        XCTAssertNil(r)
    }

    /// The degrade path files by workspace index — a section without one has
    /// nowhere to put the window, so it must not offer itself as a target.
    func testDegradeDestinationWithoutAWorkspaceIndexIsRejected() {
        let secs = [sec("ws:0", .workspace, [win(1, "Safari")], src: 0),
                    sec("orphan", .workspace, [win(2, "Terminal")], src: nil)]
        let r = resolveTreeDrop(drag(.window(section: "ws:0", WindowID(serverID: 1))),
                                onto(.window(section: "orphan", WindowID(serverID: 2))),
                                sections: secs, sectionMode: false,
                                isolateDesktop: false)
        XCTAssertNil(r)
    }

    // MARK: escape bands (t-65nf T2 — sill's ±32 pt tolerance vs wsBands)

    /// The gap BELOW the last row is the flick-away band: the old tree's
    /// wsBands ended at the list edges and a release past them ABORTED, but
    /// `destinationOrdinal` maps the end gap to the LAST section — a flick
    /// below the tree became a real move (measured: docY 145…175 committed
    /// into the last section).
    func testWindowToTheEndGapAborts() {
        let r = resolveTreeDrop(drag(.window(section: "ws:0", WindowID(serverID: 1))),
                                between(nil),
                                sections: twoSections(), sectionMode: true,
                                isolateDesktop: false)
        XCTAssertNil(r)
    }

    /// Same band above the FIRST header (measured: docY −1…−31 committed into
    /// the first section). An interior header's gap still targets the
    /// previous section — see the test below.
    func testWindowAboveTheFirstHeaderAborts() {
        let r = resolveTreeDrop(drag(.window(section: "ws:1", WindowID(serverID: 2))),
                                between(.header("ws:0")),
                                sections: twoSections(), sectionMode: true,
                                isolateDesktop: false)
        XCTAssertNil(r)
    }

    /// The degrade HEADER drag (mode-3 swap) needs the same two bands. Only
    /// the end gap was killed, so a release above the list clamped to ordinal
    /// 0 and traded two workspaces' contents — and a swap has no undo.
    /// Measured live in the capsule VM (t-dc2w): a header released 16 pt above
    /// the list moved both of workspace 1's windows into workspace 2.
    func testDegradeHeaderAboveTheFirstHeaderAborts() {
        let r = resolveTreeDrop(drag(.header("ws:1")),
                                between(.header("ws:0")),
                                sections: twoSections(), sectionMode: false,
                                isolateDesktop: false)
        XCTAssertNil(r)
    }

    /// The band's other end, so the pair cannot drift apart again.
    func testDegradeHeaderToTheEndGapAborts() {
        let r = resolveTreeDrop(drag(.header("ws:0")), between(nil),
                                sections: twoSections(), sectionMode: false,
                                isolateDesktop: false)
        XCTAssertNil(r)
    }

    /// The kill is the LIST edge, not "any header gap": an interior header's
    /// gap stays a legal swap target (it closes the previous section).
    func testDegradeHeaderAboveAnInteriorHeaderStillSwaps() {
        let secs = twoSections() + [sec("ws:2", .workspace, [win(3, "Notes")], src: 2)]
        let r = resolveTreeDrop(drag(.header("ws:2")),
                                between(.header("ws:1")),
                                sections: secs, sectionMode: false,
                                isolateDesktop: false)
        XCTAssertEqual(r, .swap(from: 2, to: 0))
    }

    /// The degrade path shares the `.window` branch — same escape bands.
    func testDegradeWindowEscapeBandsAbort() {
        XCTAssertNil(resolveTreeDrop(drag(.window(section: "ws:0", WindowID(serverID: 1))),
                                     between(nil),
                                     sections: twoSections(), sectionMode: false,
                                     isolateDesktop: false))
        XCTAssertNil(resolveTreeDrop(drag(.window(section: "ws:1", WindowID(serverID: 2))),
                                     between(.header("ws:0")),
                                     sections: twoSections(), sectionMode: false,
                                     isolateDesktop: false))
    }

    /// The gap ABOVE a header closes the PREVIOUS section (sill's geometry has
    /// no sections; this is where the tree's meaning is applied).
    func testBetweenAboveAHeaderTargetsThePreviousSection() {
        let secs = twoSections() + [sec("ws:2", .workspace, [win(3, "Notes")], src: 2)]
        let r = resolveTreeDrop(drag(.window(section: "ws:2", WindowID(serverID: 3))),
                                between(.header("ws:1")),
                                sections: secs, sectionMode: true,
                                isolateDesktop: false)
        XCTAssertEqual(r, .window(id: WindowID(serverID: 3), from: 2, to: 0))
    }

    // MARK: the retired AppKit tree's drop bands, written down (t-67th)
    //
    // The AppKit tree hit-tested a window drop against one band per section:
    // the header, its rows and the gap under them. Anywhere inside another
    // section's band moved the window there; its own band and anything past
    // the list edges did nothing. These pin the parts of that rule no test
    // above covers, so the rule outlives the code it came from.

    /// A window dropped onto another section's HEADER files into that section.
    ///
    /// bite-exempt: pins behaviour the retired AppKit tree defined, not a fix
    func testWindowOntoAnotherSectionsHeaderMoves() {
        let r = resolveTreeDrop(drag(.window(section: "ws:0", WindowID(serverID: 1))),
                                onto(.header("ws:1")),
                                sections: twoSections(), sectionMode: true,
                                isolateDesktop: false)
        XCTAssertEqual(r, .window(id: WindowID(serverID: 1), from: 0, to: 1))
    }

    /// The gap between two rows of another section belongs to that section.
    ///
    /// bite-exempt: pins behaviour the retired AppKit tree defined, not a fix
    func testWindowIntoTheGapBetweenAnotherSectionsRowsMoves() {
        let secs = [sec("ws:0", .workspace, [win(1, "Safari")], src: 0),
                    sec("ws:1", .workspace, [win(2, "Terminal"), win(3, "Notes")], src: 1)]
        let r = resolveTreeDrop(drag(.window(section: "ws:0", WindowID(serverID: 1))),
                                between(.window(section: "ws:1", WindowID(serverID: 3))),
                                sections: secs, sectionMode: true,
                                isolateDesktop: false)
        XCTAssertEqual(r, .window(id: WindowID(serverID: 1), from: 0, to: 1))
    }

    /// The by-workspace degrade files a window by the same bands.
    ///
    /// bite-exempt: pins behaviour the retired AppKit tree defined, not a fix
    func testDegradeWindowOntoAnotherWorkspacesRowMoves() {
        let r = resolveTreeDrop(drag(.window(section: "ws:1", WindowID(serverID: 2))),
                                onto(.window(section: "ws:0", WindowID(serverID: 1))),
                                sections: twoSections(), sectionMode: false,
                                isolateDesktop: false)
        XCTAssertEqual(r, .window(id: WindowID(serverID: 2), from: 1, to: 0))
    }

    /// On an isolate desktop the AppKit tree refused every window move and
    /// every section reorder: membership comes from the `match`, and the two
    /// sections have a fixed order. Fed with what `projectIsolateDesktop`
    /// really emits, so the pin holds against the projection and not against
    /// hand-built sections: every source the tree can lift, every placement
    /// sill can offer, nothing resolves.
    ///
    /// bite-exempt: pins behaviour the retired AppKit tree defined, not a fix
    func testNothingResolvesOnARealIsolateDesktop() {
        let wss = [Workspace(index: 0, name: "", isActive: true, layoutMode: "bsp",
                             windows: [win(1, "Google Chrome"), win(2, "Terminal"),
                                       win(3, "Google Chrome")])]
        let secs = FilterProjection.projectIsolateDesktop(
            workspaces: wss, match: "app~=Chrome", label: "Web",
            showNonMatching: true).sections
        XCTAssertEqual(secs.map(\.sectionType), [.matched, .holding])
        let ids = buildTreeRows(sections: secs, query: "").map(\.id)
        let targets = ids.flatMap { [onto($0), between($0)] } + [between(nil)]
        for source in ids {
            for target in targets {
                XCTAssertNil(resolveTreeDrop(drag(source), target, sections: secs,
                                             sectionMode: true, isolateDesktop: true),
                             "\(source) → \(target.placement)")
            }
        }
    }
}
