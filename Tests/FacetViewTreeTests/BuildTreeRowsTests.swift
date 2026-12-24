import XCTest
import FacetCore
import FacetView
@testable import FacetViewTree

final class BuildTreeRowsTests: XCTestCase {
    func testCompositeIDDistinguishesSameWindowInTwoSections() {
        let wid = WindowID(serverID: 42)
        let a = TreeItemID.window(section: "ws:0", wid)
        let b = TreeItemID.window(section: "ws:1", wid)
        XCTAssertNotEqual(a, b)                       // same window, two sections
        XCTAssertEqual(a, .window(section: "ws:0", wid))     // stable
        XCTAssertNotEqual(TreeItemID.header("ws:0"), .header("ws:1"))
    }
}

// MARK: - Task 3: buildTreeRows (headers + window rows)

extension BuildTreeRowsTests {
    // NOTE: `Window.init` order is id/pid/appName/title/isFocused/isFloating/frame,
    // then defaulted isOnscreen/isMaster/bundleId/mark/isSticky/scratchpad/tags —
    // pass only the non-defaulted head (the plan's helper mis-ordered bundleId).
    fileprivate func win(_ id: Int, _ app: String, _ title: String) -> Window {
        Window(id: WindowID(serverID: id), pid: id, appName: app, title: title,
               isFocused: false, isFloating: false, frame: nil)
    }
    fileprivate func sec(_ id: String, _ label: String, _ type: ProjectedSectionType,
                         _ wins: [Window], src: Int?) -> ProjectedSection {
        ProjectedSection(id: id, label: label, windows: wins,
                         sourceWorkspaceIndex: src, sectionType: type)
    }

    func testHeaderThenWindowRows() {
        let rows = buildTreeRows(
            sections: [sec("ws:0", "1", .workspace, [win(1, "Safari", "GitHub")], src: 0)],
            query: "")
        XCTAssertEqual(rows.count, 2)
        guard case .header(.workspace, nil) = rows[0].kind else { return XCTFail() }
        XCTAssertEqual(rows[0].id, .header("ws:0"))
        XCTAssertEqual(rows[0].primary, "workspace · 1 (1)")
        guard case .window(pid: 1) = rows[1].kind else { return XCTFail() }
        XCTAssertEqual(rows[1].id, .window(section: "ws:0", WindowID(serverID: 1)))
        XCTAssertEqual(rows[1].primary, "Safari")
        XCTAssertEqual(rows[1].secondary, "GitHub")
    }

    func testWindowIDNamesItsSection() {
        let w = win(1, "Safari", "GitHub")
        let rows = buildTreeRows(sections: [
            sec("ws:0", "1", .workspace, [w], src: 0),
            sec("section:0:dev", "dev", .matched, [w], src: nil),   // same window, matched
        ], query: "")
        XCTAssertEqual(rows[1].id, .window(section: "ws:0", WindowID(serverID: 1)))
        XCTAssertEqual(rows[3].id, .window(section: "section:0:dev", WindowID(serverID: 1)))
    }

    func testFuzzyFilterDropsNonMatchesAndEmptySections() {
        let rows = buildTreeRows(sections: [
            sec("ws:0", "1", .workspace,
                [win(1, "Safari", "GitHub"), win(2, "Terminal", "zsh")], src: 0),
            sec("ws:1", "2", .workspace, [win(3, "Notes", "todo")], src: 1),
        ], query: "saf")
        // WS1 keeps only Safari; WS2 has no match → whole section dropped.
        XCTAssertEqual(rows.map(\.primary), ["workspace · 1 (1)", "Safari"])
    }

    /// t-eedb HIGH: the header caption carries the 1-based DISPLAY index (the
    /// address `--focus index:N` and the `m`-menu caption speak) and an unnamed
    /// workspace stays distinguishable by it. The ACTIVE workspace is the row's
    /// emphasis (sill `isEmphasized`), never a glyph in the title (t-67hz ③).
    func testWorkspaceHeaderIndexUnnamedAndActiveEmphasis() {
        let rows = buildTreeRows(sections: [
            sec("ws:0", "Web", .workspace, [], src: 0),
            sec("ws:1", "", .workspace, [], src: 1),
        ], query: "", isActive: { $0.id == "ws:0" })
        XCTAssertEqual(rows[0].primary, "workspace · 1 (Web)",
                       "named: index, name — and no active glyph")
        XCTAssertTrue(rows[0].emphasized, "the active workspace is emphasized")
        XCTAssertEqual(rows[1].primary, "workspace · 2",
                       "unnamed: the index alone keeps it addressable")
        XCTAssertFalse(rows[1].emphasized)
    }

    /// The kind words each answer ONE question — "what IS this section"
    /// (t-mqqw): an isolate desktop's non-matching bucket says `holding ·`
    /// (those windows ARE assigned to workspaces, they just failed the
    /// `match`). Every kind carries the §D caption, index included — the
    /// holding section's label is always empty, so without the index its
    /// header read a cut-off "holding · " and spoke a different address than
    /// the `m` menu and `facet section --focus N` (t-67hz ③).
    func testHeaderLabelsPerKind() {
        let rows = buildTreeRows(sections: [
            sec("section:0:dev", "dev", .matched, [], src: nil),
            sec("holding:1", "", .holding, [win(8, "Y", "")], src: nil),
        ], query: "")
        XCTAssertEqual(rows[0].primary, "matched · 1 (dev)")
        XCTAssertEqual(rows[1].primary, "holding · 2")
    }
}

// MARK: - Task 4: badges + tag overflow

extension BuildTreeRowsTests {
    // Same init-order note as `win` — omit the defaulted `bundleId` (it sits
    // between isMaster and mark), pass the rest in declaration order.
    fileprivate func rich(_ id: Int, master: Bool = false, floating: Bool = false,
                          sticky: Bool = false, onscreen: Bool = true, mark: String? = nil,
                          scratch: String? = nil, tags: [String] = []) -> Window {
        Window(id: WindowID(serverID: id), pid: id, appName: "A", title: "",
               isFocused: false, isFloating: floating, frame: nil,
               isOnscreen: onscreen, isMaster: master, mark: mark, isSticky: sticky,
               scratchpad: scratch, tags: tags)
    }
    fileprivate func badges(_ w: Window) -> [TreeBadge] {
        buildTreeRows(sections: [sec("ws:0", "1", .workspace, [w], src: 0)], query: "")[1].badges
    }

    func testStatusBadges() {
        // t-fp94: badges carry their WORD again (the glyph-only sweep made
        // four near-identical pictograms carry the whole meaning), and the
        // scratchpad shelf spells `scratchpad:NAME` in full.
        XCTAssertEqual(badges(rich(1, master: true)), [TreeBadge(.master, "master")])
        XCTAssertEqual(badges(rich(1, floating: true)), [TreeBadge(.float, "float")])
        XCTAssertEqual(badges(rich(1, sticky: true)), [TreeBadge(.sticky, "sticky")])
        XCTAssertEqual(badges(rich(1, onscreen: false)), [TreeBadge(.hidden, "hidden")])
        // t-c6fm: an isolate-parked window shows as a NORMAL row — no badge (the
        // tree is an inventory, not a screen mirror; park is screen-only). Since
        // t-pvay that is STRUCTURAL, not a choice: `Window` carries no park flag,
        // so the tree cannot badge one even by accident. Nothing left to assert.
        XCTAssertEqual(badges(rich(1, mark: "a")), [TreeBadge(.mark, "a")])
        XCTAssertEqual(badges(rich(1, scratch: "shelf")),
                       [TreeBadge(.scratchpad, "scratchpad:shelf")])
    }

    /// The old ladder's exclusivity: `float` is implied — and suppressed — by
    /// master / sticky / a settled scratchpad (all three force or imply
    /// floating, so the plain label would be noise).
    func testFloatBadgeIsSuppressedWhenImplied() {
        XCTAssertEqual(badges(rich(1, floating: true, sticky: true)),
                       [TreeBadge(.sticky, "sticky")])
        XCTAssertEqual(badges(rich(1, master: true, floating: true)),
                       [TreeBadge(.master, "master")])
        XCTAssertEqual(badges(rich(1, floating: true, scratch: "s")),
                       [TreeBadge(.scratchpad, "scratchpad:s")])
    }

    func testTagBadgesCapWithOverflow() {
        let b = badges(rich(1, tags: ["red", "green", "blue", "amber"]))
        // status badges (none) + 3 tag chips + a "+1" overflow badge
        XCTAssertEqual(b, [
            TreeBadge(.tag, "red"), TreeBadge(.tag, "green"), TreeBadge(.tag, "blue"),
            TreeBadge(.overflow, "+1"),
        ])
    }

    func testStatusBeforeTags() {
        let b = badges(rich(1, master: true, tags: ["x"]))
        XCTAssertEqual(b, [TreeBadge(.master, "master"), TreeBadge(.tag, "x")])
    }
}

// MARK: - Task 9: layout-mode subtitle (workspace headers only)

extension BuildTreeRowsTests {
    func testWorkspaceHeaderCarriesLayoutSubtitle() {
        let rows = buildTreeRows(
            sections: [sec("ws:0", "1", .workspace, [], src: 0)],
            query: "",
            layoutMode: { _ in "bsp" })
        guard case .header(.workspace, "bsp") = rows[0].kind else { return XCTFail() }
    }

    func testMatchedHeaderIgnoresLayoutSubtitle() {
        let rows = buildTreeRows(
            sections: [sec("section:0:dev", "dev", .matched, [win(1, "A", "")], src: nil)],
            query: "", layoutMode: { _ in "bsp" })
        guard case .header(.matched, nil) = rows[0].kind else { return XCTFail() }
    }

    // MARK: AX-resolved titles (ledger M2 / t-pfhs S3)

    func testAXTitleFillsABlankBackendTitle() {
        let rows = buildTreeRows(
            sections: [sec("ws:0", "1", .workspace, [win(1, "Code", "")], src: 0)],
            query: "", titles: [WindowID(serverID: 1): "sill — Icons.swift"])
        XCTAssertEqual(rows[1].secondary, "sill — Icons.swift")
    }

    func testBackendTitleWinsOverTheAXMap() {
        let rows = buildTreeRows(
            sections: [sec("ws:0", "1", .workspace, [win(1, "Safari", "GitHub")], src: 0)],
            query: "", titles: [WindowID(serverID: 1): "stale"])
        XCTAssertEqual(rows[1].secondary, "GitHub")
    }

    func testFilterMatchesTheAXResolvedTitle() {
        let sections = [sec("ws:0", "1", .workspace, [win(1, "Code", "")], src: 0)]
        let titles = [WindowID(serverID: 1): "Icons.swift"]
        // Findable by the title the user can SEE …
        XCTAssertEqual(
            buildTreeRows(sections: sections, query: "icons", titles: titles).count, 2)
        // … and the section drops whole without the map (the pre-fix behaviour).
        XCTAssertEqual(buildTreeRows(sections: sections, query: "icons").count, 0)
    }


    func testHoldingHeaderIgnoresLayoutSubtitle() {
        let rows = buildTreeRows(
            sections: [sec("holding:1", "held", .holding, [win(9, "X", "")], src: nil)],
            query: "", layoutMode: { _ in "bsp" })
        guard case .header(.holding, nil) = rows[0].kind else { return XCTFail() }
    }
}

// MARK: - Task 6: TreeViewModel memoization (success-criterion 5)

@MainActor
extension BuildTreeRowsTests {
    func testSetQueryKeepsTheStoredTitles() {
        let vm = TreeViewModel(palette: resolve(.terminal))
        vm.apply(sections: [sec("ws:0", "1", .workspace, [win(1, "Code", "")], src: 0)],
                 titles: [WindowID(serverID: 1): "Icons.swift"])
        // `setQuery` re-enters apply() with NO titles argument — the stored map
        // must survive, or the first keystroke un-finds every Electron-class row.
        vm.setQuery("icons")
        XCTAssertEqual(vm.renderedSections.count, 1)
        XCTAssertEqual(vm.listItems.count, 2)          // header + the still-matching row
    }

    func testARerenderWithoutTitlesKeepsThem() {
        let vm = TreeViewModel(palette: resolve(.terminal))
        let secs = [sec("ws:0", "1", .workspace, [win(1, "Code", "")], src: 0)]
        vm.apply(sections: secs, titles: [WindowID(serverID: 1): "Icons.swift"])
        // A re-render (rename / label / filter change) re-projects the last
        // snapshot WITHOUT re-resolving AX titles — passing none must keep the
        // stored map, not blank every Electron-class row until the next tick.
        vm.apply(sections: secs)
        XCTAssertEqual(vm.listItems.count, 2)
        XCTAssertEqual(vm.listItems[1].secondary, "Icons.swift")
    }

    func testPaletteMutationDoesNotRebuildItems() {
        let vm = TreeViewModel(palette: resolve(.terminal))      // any preset
        vm.apply(sections: [sec("ws:0", "1", .workspace, [win(1, "Safari", "GitHub")], src: 0)])
        let afterApply = vm.rowsRebuildCount             // == 1
        vm.palette = resolve(.dracula)                    // 30 Hz animator only touches palette
        XCTAssertEqual(vm.rowsRebuildCount, afterApply)  // listItems NOT rebuilt
    }
}
