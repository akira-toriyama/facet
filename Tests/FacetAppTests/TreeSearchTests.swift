import AppKit
import FacetCore
import FacetViewTree
import Testing
@testable import FacetApp

/// The tree's live filter, driven through the real search field and its field editor.
@MainActor @Suite struct TreeSearchTests {
    private let controller: Controller

    init() {
        _ = NSApplication.shared    // `exitActive` sets the activation policy
        controller = Controller(backend: IdleBackend(), config: FacetConfig(),
                                configPath: "/nonexistent", statusPath: "/dev/null")
        controller.panelHost.treeVM.apply(sections: [
            section(1, "日本語のメモ"), section(2, "build log"),
        ], activeWorkspaceIndex: 1)
        controller.treeKbNav = true
        controller.enterSearchFromMenu()
    }

    /// The input method shows marked text in the field but reports no change until it commits.
    @Test func theFilterFollowsTheCommitAndNotTheComposition() throws {
        let editor = try compose("日本")
        #expect(shown == ["1", "2"])
        editor.insertText("日本", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(shown == ["1"])
    }

    /// A row click and hiding the tree end the search through `exitActive`.
    @Test func actingOnARowWhileComposingBringsEveryRowBack() throws {
        _ = try compose("日本")
        controller.exitActive(restore: false)
        #expect(controller.panelHost.searchBar.stringValue == "日本",
                "leaving the field must commit the marked text, or this test shows nothing")
        #expect(shown == ["1", "2"])
    }

    /// Another app or a mac-desktop switch takes key away without `exitActive`.
    @Test func losingKeyWhileComposingBringsEveryRowBack() throws {
        _ = try compose("日本")
        controller.handlePanelKeyChange(isKey: false)
        #expect(controller.panelHost.searchBar.stringValue == "日本",
                "leaving the field must commit the marked text, or this test shows nothing")
        #expect(shown == ["1", "2"])
    }

    /// The labels of the sections the tree shows.
    private var shown: [String] { controller.panelHost.treeVM.renderedSections.map(\.label) }

    /// Puts `text` in the search field the way an input method does before it commits.
    private func compose(_ text: String) throws -> NSTextView {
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
