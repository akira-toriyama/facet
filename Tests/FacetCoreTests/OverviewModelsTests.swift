import Testing
@testable import FacetCore

struct OverviewModelsTests {
    /// The grid + rail can only ever see `.workspace` sections — an isolate
    /// desktop loud-rejects both overviews, and `FilterProjection.project` (their
    /// only source) mints nothing else. The `GridPick`/`RailPick` `.unassigned`
    /// cases that routed on a receptacle were therefore dead the moment the
    /// receptacle went (t-6rbc), and are gone with it.
    @Test func overviewCellsAreAlwaysWorkspaceKind() {
        let wss = [Workspace(index: 0, name: "A", isActive: true,
                             layoutMode: "float", windows: [win(1)])]
        let r = FilterProjection.project(workspaces: wss, sections: [])
        #expect(r.sections.allSatisfy { $0.sectionType == .workspace })
    }

    private func win(_ id: Int) -> Window {
        Window(id: WindowID(serverID: id), pid: id, appName: "App", title: "",
               isFocused: false, isFloating: false, frame: nil, tags: [])
    }

    /// `ProjectedSection.==` compares the ORDERED window-id list, not the
    /// window set — the source names this "the projection's actual contract:
    /// which windows land in which section". Two sections that hold the same
    /// windows in a different order must be unequal. Regression pin: swapping
    /// the ordered compare for a Set-based one would flip this to equal.
    @Test func windowOrderMakesSectionsUnequal() {
        let a = ProjectedSection(id: "a", label: "L", windows: [win(1), win(2)],
                                 sourceWorkspaceIndex: 0)
        let b = ProjectedSection(id: "a", label: "L", windows: [win(2), win(1)],
                                 sourceWorkspaceIndex: 0)
        #expect(a != b)
    }
}
