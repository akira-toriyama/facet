import FacetCore
import Testing
@testable import FacetApp

/// Which workspace keeps the place the user dragged it to when `workspace --remove`,
/// `--move` or `--add` runs afterwards.
@MainActor @Suite struct SectionReorderTests {
    private let backend = CatalogBackend(names: ["A", "B", "C"])
    private let controller: Controller

    /// A reorder schedules a refresh, and that holds the controller on `cliQueue`. Released
    /// there, its panels go away off the main thread, which crashes the test process.
    private static var controllers: [Controller] = []

    /// Starts with C dragged to the front.
    init() throws {
        controller = Controller(backend: backend, config: FacetConfig(),
                                configPath: "/nonexistent", statusPath: "/dev/null")
        controller.userHidden = true    // the refresh would show the tree on the screen
        Self.controllers.append(controller)
        try #require(shown() == ["A", "B", "C"])
        controller.reorderSection(move: "ws:2", toBoundary: 0)
        try #require(shown() == ["C", "A", "B"])
    }

    @Test func theOrderFollowsTheWorkspacesWhenOneIsRemoved() {
        backend.removeWorkspace(at: 1)
        #expect(shown() == ["C", "B"])
    }

    @Test func theOrderFollowsAMovedWorkspace() {
        backend.moveActiveWorkspace(to: 3)
        #expect(backend.workspaces().map(\.name) == ["B", "C", "A"])
        #expect(shown() == ["C", "A", "B"])
    }

    @Test func anAddedWorkspaceDoesNotTakeThePlaceOfARemovedOne() {
        backend.removeWorkspace(at: 3)
        backend.addWorkspace()
        #expect(shown() == ["A", "B", ""])
    }

    /// The workspaces' names in the order the views show them, once a refresh has run.
    private func shown() -> [String] {
        controller.apply(backend.workspaces())
        return controller.lastDisplayWorkspaces.map(\.name)
    }
}
