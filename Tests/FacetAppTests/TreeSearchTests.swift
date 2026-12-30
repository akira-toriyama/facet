import AppKit
import FacetCore
import FacetViewTree
import Testing
@testable import FacetApp

/// The tree's live filter, driven through the real search field and its field editor.
@MainActor @Suite struct TreeSearchTests {
    private let controller: Controller

    init() {
        controller = Controller(backend: IdleBackend(), config: FacetConfig(),
                                configPath: "/nonexistent", statusPath: "/dev/null")
        controller.panelHost.treeVM.apply(sections: [
            section(1, "日本語のメモ"), section(2, "build log"),
        ], activeWorkspaceIndex: 1)
    }

    /// The input method shows marked text in the field but reports no change until it commits.
    @Test func theFilterFollowsTheCommitAndNotTheComposition() throws {
        let editor = try compose("日本")
        #expect(shown == ["1", "2"])
        editor.insertText("日本", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(shown == ["1"])
    }

    /// A row click and hiding the tree end the search through `exitActive`. The click
    /// looks its row up afterwards, so a section that is still filtered out loses it.
    @Test func endingTheSearchWhileComposingBringsEveryRowBack() throws {
        // `exitActive` sets the policy of the whole test process, which
        // `ViewContextMenuTests` reads.
        let policy = NSApplication.shared.activationPolicy()
        defer { NSApplication.shared.setActivationPolicy(policy) }
        _ = try compose("日本")
        controller.exitActive(restore: false)
        #expect(controller.panelHost.searchBar.stringValue == "日本",
                "leaving the field must commit the marked text, or this test shows nothing")
        #expect(shown == ["1", "2"])
    }

    /// The tree loses key to an editor and takes it back when the editor closes. The test
    /// calls `resignKey` itself and keeps the controller from hearing of it, as an open
    /// editor does: a real editor would show on the screen of whoever runs the tests.
    @Test func theSearchFieldTakesTheKeysAgainWhenKeyComesBackFromAnEditor() throws {
        controller.treeKbNav = true
        controller.enterSearchFromMenu()
        let host = controller.panelHost
        try typeText("lo")
        let onKeyChanged = host.onKeyChanged
        host.onKeyChanged = nil
        host.panel.resignKey()
        #expect(!host.searchBar.isFirstResponderNow,
                "losing key must take the focus from the field, or this test shows nothing")
        onKeyChanged?(true)
        try typeText("g")
        #expect(host.searchBar.stringValue == "log")
        #expect(shown == ["2"])
    }

    private func typeText(_ text: String) throws {
        try #require(controller.panelHost.panel.firstResponder as? NSTextView)
            .insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// The labels of the sections the tree shows.
    private var shown: [String] { controller.panelHost.treeVM.renderedSections.map(\.label) }

    /// Puts `text` in the search field the way an input method does before it commits.
    /// It opens the search itself: another test can run between `init` and the test, and
    /// `EditorCloseTests` ends the keyboard nav of every controller.
    private func compose(_ text: String) throws -> NSTextView {
        controller.treeKbNav = true
        controller.enterSearchFromMenu()
        let editor = try #require(controller.panelHost.panel.firstResponder as? NSTextView)
        editor.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(controller.panelHost.searchBar.isComposing)
        return editor
    }

    private func section(_ n: Int, _ title: String) -> ProjectedSection {
        ProjectedSection(id: "ws:\(n)", label: "\(n)", windows: [
            Window(id: WindowID(serverID: n), pid: n, appName: "App\(n)", title: title,
                   isFocused: false, isFloating: false, frame: nil, isOnscreen: true),
        ], sourceWorkspaceIndex: n)
    }
}
