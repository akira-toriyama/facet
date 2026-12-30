import FacetCore
import Foundation
import Testing
@testable import FacetApp

/// What `Controller.reloadConfig` applies to a running facet.
@MainActor @Suite struct ControllerReloadTests {

    /// The interval changes on a save, 0 stops the timer, and a later value starts it again.
    @Test func aReloadAppliesTheThumbnailRefreshInterval() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("facet-reload-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.toml")
        func save(_ seconds: Int) throws {
            try Data("[grid]\nthumbnail-refresh-seconds = \(seconds)\n".utf8).write(to: file)
        }

        try save(7)
        let controller = Controller(backend: IdleBackend(),
                                    config: FacetConfig.load(path: file.path),
                                    configPath: file.path,
                                    statusPath: dir.path + "/status.json")
        controller.rescheduleThumbnailTimer()    // as `start()` does
        defer { controller.thumbnailTimer?.invalidate() }
        let first = try #require(controller.thumbnailTimer)
        #expect(first.timeInterval == 7)

        try save(20)
        controller.reloadConfig()
        #expect(controller.thumbnailTimer?.timeInterval == 20)
        #expect(!first.isValid, "the old timer must not keep firing beside the new one")

        try save(0)
        controller.reloadConfig()
        #expect(controller.thumbnailTimer == nil)

        try save(5)
        controller.reloadConfig()
        #expect(controller.thumbnailTimer?.timeInterval == 5)
    }
}

/// A backend with no windows, which ignores every command. The other `Controller` suites use it too.
final class IdleBackend: WindowBackend {
    let name = "idle"
    let layoutModes: [String] = []
    var events: AsyncStream<BackendEvent> { AsyncStream { _ in } }
    var errors: AsyncStream<String> { AsyncStream { _ in } }

    func workspaces() -> [Workspace] { [] }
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
