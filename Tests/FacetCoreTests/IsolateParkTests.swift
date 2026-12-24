import Testing
@testable import FacetCore

/// `IsolatePark.parkSet` — the pure "which windows anchor-park while an isolate
/// desktop is active?" helper (t-c6fm machinery, t-0sbm gate). On a
/// `[desktop.N] type="isolate"` mac desktop the park is ALWAYS-ON (inherent — no
/// mode to arm): the active workspace's windows that do NOT satisfy the `match`
/// slide to the corner, so the screen shows only the matched set (dwm-style
/// focus). DERIVED from `match` every reconcile, so there is no stored park-set
/// to desync.
///
/// The rule: park = non-matching AND not sticky (`everywhere`). Sticky windows
/// are "always visible" by definition, so they are exempt; a float has NO
/// special handling — it parks by the same rule as a tiled window. Pure; CI-only.
struct IsolateParkTests {

    private func win(_ id: Int, app: String = "App", tags: [String] = []) -> Window {
        Window(id: WindowID(serverID: id), pid: id, appName: app, title: "",
               isFocused: false, isFloating: false, frame: nil, tags: tags)
    }

    private func filter(_ src: String) -> FacetFilter {
        switch FacetFilter.parse(src) {
        case .success(let f): return f
        case .failure(let e): Issue.record("parse failed: \(e.message)"); return .all
        }
    }

    private func ids(_ w: [WindowID]) -> [Int] { w.map(\.serverID) }

    // MARK: - core rule: park = non-matching AND not sticky

    @Test func outOfMatchWindowIsParked() {
        let match = filter("app~=Slack or app=Mail")   // "Chat"
        let park = IsolatePark.parkSet(
            windows: [win(1, app: "Code"), win(2, app: "Google Chrome")],
            inWorkspaceNamed: "Main", match: match, sticky: [])
        #expect(ids(park) == [1, 2])   // neither matches Chat → both park
    }

    @Test func inMatchWindowNotParked() {
        let match = filter("app~=Slack or app=Mail")
        let park = IsolatePark.parkSet(
            windows: [win(1, app: "Slack"), win(2, app: "Code")],
            inWorkspaceNamed: "Main", match: match, sticky: [])
        #expect(ids(park) == [2])   // Slack matches → stays; Code parks
    }

    @Test func stickyOutOfMatchIsExempt() {
        let match = filter("app~=Slack")
        // window 2 is non-matching BUT sticky → must stay visible.
        let park = IsolatePark.parkSet(
            windows: [win(1, app: "Code"), win(2, app: "Music")],
            inWorkspaceNamed: "Main", match: match,
            sticky: [WindowID(serverID: 2)])
        #expect(ids(park) == [1])   // only the non-sticky one parks
    }

    /// A float has no special exemption — a floating non-matching window still
    /// slides to the corner.
    @Test func floatOutOfMatchIsParked() {
        let match = filter("app~=Slack")
        var floater = win(1, app: "Calculator")
        floater = Window(id: floater.id, pid: floater.pid, appName: floater.appName,
                         title: floater.title, isFocused: false, isFloating: true,
                         frame: nil, tags: [])
        let park = IsolatePark.parkSet(windows: [floater],
                                       inWorkspaceNamed: "Main", match: match, sticky: [])
        #expect(ids(park) == [1])
    }

    @Test func isolateTagMatchParksUntaggedKeepsTagged() {
        let match = filter("tag~=chat")
        let park = IsolatePark.parkSet(
            windows: [win(1, app: "Slack", tags: ["chat"]), win(2, app: "Code", tags: [])],
            inWorkspaceNamed: "Main", match: match, sticky: [])
        #expect(ids(park) == [2])   // untagged parks; tagged stays
    }

    @Test func allMatchNothingParks() {
        let match = filter("app~=Slack or app=Code")
        let park = IsolatePark.parkSet(
            windows: [win(1, app: "Slack"), win(2, app: "Code")],
            inWorkspaceNamed: "Main", match: match, sticky: [])
        #expect(park.isEmpty)
    }
}
