import Testing
@testable import FacetCore

/// `ApplyResolver` — the pure validator for the section-model DnD MOVE. A MOVE is
/// always a workspace MEMBERSHIP move (ws→ws); the dest must be a `"ws:"` id,
/// else the drop is inert. Pure; CI-only (CLT can't run `swift test`).
struct ApplyResolverTests {

    private func win(_ id: Int, app: String = "App", sticky: Bool = false) -> Window {
        Window(id: WindowID(serverID: id), pid: id, appName: app, title: "",
               isFocused: false, isFloating: false, frame: nil,
               isMaster: false, isSticky: sticky, tags: [])
    }

    // MARK: - workspace membership move (ws → ws)

    @Test func planWorkspaceToWorkspaceMove() {
        // ws→ws: a pure membership move via destWorkspaceIndex.
        let p = ApplyResolver.plan(
            window: win(1), fromSectionID: "ws:0", toSectionID: "ws:1",
            destWorkspaceIndex: 1)
        #expect(!p.isInert)
        #expect(p.destWorkspaceIndex == 1)
    }

    @Test func planSameSectionIsInert() {
        let p = ApplyResolver.plan(
            window: win(1), fromSectionID: "ws:1", toSectionID: "ws:1",
            destWorkspaceIndex: 1)
        #expect(p.isInert)
    }

    @Test func planStickyToWorkspaceIsInert() {
        // moveWindow rejects sticky windows → snap-back rather than no-op.
        let p = ApplyResolver.plan(
            window: win(1, sticky: true), fromSectionID: "ws:0", toSectionID: "ws:1",
            destWorkspaceIndex: 1)
        #expect(p.isInert)
    }

    // MARK: - non-workspace destinations are inert (snap-back)

    /// An isolate desktop's two synthesized sections: the `match` decides who is
    /// in them, so a drop onto either is inert.
    @Test(arguments: ["section:0:Web", "holding:1"])
    func planDropOntoSynthesizedSectionIsInert(toSectionID: String) {
        let p = ApplyResolver.plan(
            window: win(1), fromSectionID: "ws:0", toSectionID: toSectionID,
            destWorkspaceIndex: nil)
        #expect(p.isInert)
    }
}
