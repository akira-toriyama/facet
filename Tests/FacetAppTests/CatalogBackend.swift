import CoreGraphics
import FacetCore
@testable import FacetAdapterNative

/// The native adapter's catalog without its windows.
final class CatalogBackend: WindowBackend, @unchecked Sendable {
    let name = "catalog"
    let layoutModes: [String] = []
    var events: AsyncStream<BackendEvent> { AsyncStream { _ in } }
    var errors: AsyncStream<String> { AsyncStream { _ in } }
    private var catalog = WorkspaceCatalog()

    init(names: [String]) {
        catalog.seed(configs: names.enumerated().map {
            (index: $0.offset + 1, config: WorkspaceConfig(name: $0.element))
        })
    }

    func workspaces() -> [Workspace] {
        catalog.snapshot(live: [], focused: nil, activeRect: .zero)
    }
    func addWorkspace() { catalog.addWorkspace() }
    func removeWorkspace(at position: Int?) {
        catalog.removeWorkspace(position ?? catalog.activeIndex)
    }
    func moveActiveWorkspace(to position: Int) { catalog.moveActiveWorkspace(to: position) }
    func renameWorkspace(at position: Int?, to name: String) {
        catalog.renameWorkspace(position ?? catalog.activeIndex, to: name)
    }
    func renameWorkspace(_ id: WorkspaceID, to name: String) -> Bool {
        guard let position = catalog.index(of: id) else { return false }
        catalog.renameWorkspace(position, to: name)
        return true
    }

    func focusedWindow() -> WindowID? { nil }
    func switchWorkspace(toIndex index: Int, autoFocus: Bool) {}
    func switchWorkspaceRelative(_ target: RelativeWorkspace, autoFocus: Bool) {}
    func moveWindow(_ id: WindowID, toWorkspaceIndex index: Int) {}
    func setLayoutMode(workspaceIndex index: Int, mode: String) {}
    func closeWindow(_ id: WindowID) {}
    func perform(_ action: WindowAction) {}
    func retileActiveWorkspace() {}
    func windowMenu(mode: String, floating: Bool, isMaster: Bool,
                    windowCount: Int, isSticky: Bool) -> [WindowMenuItem] { [] }
}
