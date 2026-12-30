import FacetCore
import Testing
@testable import FacetApp

/// Which workspace gets the name when `workspace --remove` or `--move` runs while the
/// rename editor is open. The editor itself stays closed: it would show on the screen of
/// whoever runs the tests.
@MainActor @Suite struct SectionRenameTargetTests {

    /// What the tree shows when the user confirms the name.
    enum Snapshot: CaseIterable {
        /// The change is reconciled: the new indexes.
        case reconciled
        /// The user is faster than the reconcile: the old ones.
        case stale
    }

    private let backend = CatalogBackend(names: ["A", "B", "C"])
    private let controller: Controller

    /// A rename schedules a refresh, and that holds the controller on `cliQueue`. Released
    /// there, its panels go away off the main thread, which crashes the test process.
    private static var controllers: [Controller] = []

    init() {
        controller = Controller(backend: backend, config: FacetConfig(),
                                configPath: "/nonexistent", statusPath: "/dev/null")
        Self.controllers.append(controller)
    }

    @Test(arguments: Snapshot.allCases)
    func theNameFollowsTheWorkspaceWhenOneBeforeItIsRemoved(snapshot: Snapshot) throws {
        let names = try rename("B", to: "X", snapshot) { $0.removeWorkspace(at: 1) }
        #expect(names == ["X", "C"])
    }

    @Test(arguments: Snapshot.allCases)
    func theNameFollowsAMovedWorkspace(snapshot: Snapshot) throws {
        let names = try rename("A", to: "X", snapshot) { $0.moveActiveWorkspace(to: 3) }
        #expect(names == ["B", "C", "X"])
    }

    @Test(arguments: Snapshot.allCases)
    func theNameOfARemovedWorkspaceGoesToNoOther(snapshot: Snapshot) throws {
        let names = try rename("B", to: "X", snapshot) { $0.removeWorkspace(at: 2) }
        #expect(names == ["A", "C"])
    }

    /// Opens the editor of the workspace `name`, runs `change`, and confirms `newName`.
    /// Returns the names of the workspaces afterwards.
    private func rename(_ name: String, to newName: String, _ snapshot: Snapshot,
                        while change: (CatalogBackend) -> Void) throws -> [String] {
        render()
        let section = try #require(controller.lastSections.first { $0.label == name })
        let commit = controller.sectionRenameCommit(for: section)
        change(backend)
        if snapshot == .reconciled { render() }
        commit(newName)
        cliQueue.sync {}
        return backend.workspaces().map(\.name)
    }

    /// Stands in for `Controller.apply`, which fills `lastSections` only on a mac desktop
    /// that config.toml gives sections to.
    private func render() {
        controller.lastWorkspaces = backend.workspaces()
        controller.lastSections = FilterProjection.project(
            workspaces: controller.lastWorkspaces, sections: []).sections
    }
}
