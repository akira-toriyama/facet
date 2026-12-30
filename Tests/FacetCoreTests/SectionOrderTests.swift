import Testing
@testable import FacetCore

/// `SectionOrder` — the session-only, display-only reorder applied to the
/// PROJECTED section list (never the config input). Stable-partition +
/// insert-between are pure. The algorithm was bench-verified standalone
/// before porting; these lock it.
struct SectionOrderTests {

    private let wss = (0..<4).map {
        Workspace(index: $0, name: "W\($0)", isActive: false,
                  layoutMode: "float", windows: [])
    }

    /// The indexes of the workspaces, permuted by the override that has the
    /// workspaces at `order` in this order.
    private func applied(_ order: [Int]?) -> [Int] {
        SectionOrder.applyWorkspaces(order.map { $0.map { wss[$0].id } }, to: wss)
            .map(\.index)
    }

    // MARK: - apply (stable-partition)

    @Test func noOverrideIsIdentity() {
        #expect(applied(nil) == [0, 1, 2, 3])
        #expect(applied([]) == [0, 1, 2, 3])
    }

    @Test func fullOverrideIsExactPermutation() {
        #expect(applied([3, 0, 2, 1]) == [3, 0, 2, 1])
    }

    /// Known workspaces first in override order; the others (added after the
    /// override was captured) keep their own order, appended.
    @Test func partialOverrideAppendsNewcomersInTheirOrder() {
        #expect(applied([2, 0]) == [2, 0, 1, 3])
    }

    /// A workspace removed mid-session is ignored — no crash, no phantom row —
    /// and the one that has its index now does not get its place.
    @Test func removedWorkspaceInOverrideIsIgnored() {
        #expect(SectionOrder.applyWorkspaces(
            [WorkspaceID(), wss[2].id, wss[0].id], to: wss).map(\.index)
                == [2, 0, 1, 3])
    }

    /// First-occurrence-wins for a DUPLICATED override id: `[2, 0, 2]` ranks 2
    /// before 0, and neither shows twice.
    @Test func duplicateOverrideIdKeepsFirstOccurrencePosition() {
        #expect(applied([2, 0, 2]) == [2, 0, 1, 3])
    }

    /// The tree's sections take the order the grid and the rail take.
    @Test func sectionsTakeTheOrderOfTheirWorkspaces() {
        let order = [wss[3].id, wss[1].id]
        let sections = FilterProjection.project(workspaces: wss, sections: []).sections
        #expect(SectionOrder.apply(order, to: sections).map(\.sourceWorkspaceID)
                == SectionOrder.applyWorkspaces(order, to: wss).map(\.id))
    }

    /// An isolate desktop's sections have no workspace: an override that is left
    /// from before the desktop got its type does not touch them.
    @Test func sectionsWithoutAWorkspaceKeepTheirOrder() {
        let sections = [("section:0:Web", ProjectedSectionType.matched), ("holding:1", .holding)]
            .map { ProjectedSection(id: $0.0, label: "", windows: [],
                                    sourceWorkspaceIndex: nil, sectionType: $0.1) }
        #expect(SectionOrder.apply([wss[1].id, wss[0].id], to: sections) == sections)
    }

    // MARK: - reorder (insert-between with self-shift)

    private let cur = ["A", "B", "C", "D"]

    @Test func moveDownShiftsBoundary() {
        // A (idx 0) → boundary 3 (after C, before D): from < boundary → shift
        #expect(SectionOrder.reorder(cur, move: "A", toBoundary: 3) ==
                       ["B", "C", "A", "D"])
    }

    @Test func moveUpNoShift() {
        // D (idx 3) → boundary 1 (after A): from > boundary → no shift
        #expect(SectionOrder.reorder(cur, move: "D", toBoundary: 1) ==
                       ["A", "D", "B", "C"])
    }

    @Test func moveToOwnBoundariesIsIdentity() {
        #expect(SectionOrder.reorder(cur, move: "A", toBoundary: 0) == cur)
        #expect(SectionOrder.reorder(cur, move: "A", toBoundary: 1) == cur)
    }

    @Test func moveToFrontAndEnd() {
        #expect(SectionOrder.reorder(cur, move: "B", toBoundary: 0) ==
                       ["B", "A", "C", "D"])
        #expect(SectionOrder.reorder(cur, move: "C", toBoundary: 4) ==
                       ["A", "B", "D", "C"])
    }

    @Test func absentIdIsIdentity() {
        #expect(SectionOrder.reorder(cur, move: "Z", toBoundary: 2) == cur)
    }

    // MARK: - filtered-boundary translation (t-65nf T1)
    //
    // The tree's chunk boundary is measured against the RENDERED (search-
    // filtered) list, but `reorder` mutates the FULL display list. The
    // measured regression: A/B/C/D with only B/C/D matching — "C above B" is
    // rendered boundary 0, which applied untranslated committed [C,A,B,D]
    // instead of [A,C,B,D], and the session order kept the error.

    @Test func translateIsIdentityWhenNothingIsFiltered() {
        for b in 0...cur.count {
            #expect(SectionOrder.translateBoundary(b, rendered: cur, all: cur) == b)
        }
    }

    @Test func translateMapsARenderedBoundaryIntoTheFullList() {
        // rendered [B,C,D] over all [A,B,C,D]: "before B" (0) → before B (1).
        let t = SectionOrder.translateBoundary(0, rendered: ["B", "C", "D"],
                                               all: cur)
        #expect(t == 1)
        #expect(SectionOrder.reorder(cur, move: "C", toBoundary: t) ==
                ["A", "C", "B", "D"])
    }

    @Test func translateEndGapLandsRightAfterTheLastRenderedID() {
        // A hidden trailing E must not be jumped: end of [B,C,D] = after D.
        #expect(SectionOrder.translateBoundary(
            3, rendered: ["B", "C", "D"], all: ["A", "B", "C", "D", "E"]) == 4)
    }

    @Test func translateStaleRenderedIDClampsToTheEnd() {
        #expect(SectionOrder.translateBoundary(
            1, rendered: ["B", "Z", "D"], all: cur) == cur.count)
    }

    @Test func boundaryPastEndClampsToTail() {
        #expect(SectionOrder.reorder(cur, move: "A", toBoundary: 99) ==
                       ["B", "C", "D", "A"])
    }

    /// A NEGATIVE (below-range) boundary clamps to the front via `max(0, …)`,
    /// never traps on an insert-at-negative-index. C (idx 2) → boundary -5:
    /// from < -5 is false (no self-shift), insert clamps -5→0, C lands first.
    /// The upper clamp is pinned by `boundaryPastEndClampsToTail`; this pins
    /// the symmetric lower clamp the contract promises.
    @Test func negativeBoundaryClampsToFront() {
        #expect(SectionOrder.reorder(cur, move: "C", toBoundary: -5) ==
                       ["C", "A", "B", "D"])
    }

    // MARK: - pre-removal boundary contract
    //
    // `reorder` counts its boundary in the list BEFORE the moved section is
    // taken out, so landing the section at ordinal `g` exactly at ordinal `tgt`
    // takes boundary `tgt` moving up and `tgt + 1` moving down. The tree's
    // chunk drop hands `reorder` boundaries in that convention (the gap above a
    // header = that header's index in the rendered list, the dragged section
    // still in it — `resolveTreeDrop` → `.chunk(boundary:)`). Pinned across
    // every (g, tgt) pair.

    /// The boundary that lands the section at `g` exactly at `tgt`.
    private func landingBoundary(g: Int, tgt: Int) -> Int { tgt < g ? tgt : tgt + 1 }

    @Test func keyboardReorderLandsAtTargetOrdinal() {
        let n = cur.count
        for g in 0..<n {
            for tgt in 0..<n where tgt != g {
                let out = SectionOrder.reorder(
                    cur, move: cur[g], toBoundary: landingBoundary(g: g, tgt: tgt))
                #expect(out.firstIndex(of: cur[g]) == tgt,
                    "lift \(g) aim \(tgt): \(cur[g]) should land at index \(tgt), got \(out)")
                #expect(out.sorted() == cur.sorted(),    // totality
                               "lift \(g) aim \(tgt) must stay a permutation")
            }
        }
    }

    @Test func keyboardReorderAdjacentMoves() {
        // Aim one slot down: A(0) → tgt 1 lands A at index 1 (past B).
        #expect(
            SectionOrder.reorder(cur, move: "A", toBoundary: landingBoundary(g: 0, tgt: 1)) ==
            ["B", "A", "C", "D"])
        // Aim one slot up: D(3) → tgt 2 lands D at index 2.
        #expect(
            SectionOrder.reorder(cur, move: "D", toBoundary: landingBoundary(g: 3, tgt: 2)) ==
            ["A", "B", "D", "C"])
    }
}
