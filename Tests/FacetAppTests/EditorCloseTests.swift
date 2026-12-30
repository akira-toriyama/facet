import AppKit
import FacetCore
import Testing
@testable import FacetApp

/// What becomes of the tree's keyboard nav when the user goes to another app with an
/// editor open (t-1f0z), and of the editor when the tree takes the keyboard (t-rycw).
/// The test process is never the active app. No real editor opens here: it would show on
/// the screen of whoever runs the tests, and take their keys.
@MainActor @Suite struct EditorCloseTests {
    private let controller = Controller(backend: IdleBackend(), config: FacetConfig(),
                                        configPath: "/nonexistent", statusPath: "/dev/null")

    /// Runs `body` with the tree in keyboard nav. `goPassive` sets the policy of the
    /// whole test process, which `ViewContextMenuTests` reads.
    private func inKeyboardNav(_ body: () -> Void) {
        let policy = NSApplication.shared.activationPolicy()
        defer { NSApplication.shared.setActivationPolicy(policy) }
        controller.treeKbNav = true
        body()
    }

    private func facetGoesInactive() {
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
    }

    @Test func theTreeGoesPassiveWhenFacetGoesInactive() {
        inKeyboardNav {
            facetGoesInactive()
            #expect(!controller.treeKbNav)
        }
    }

    /// ⌘-Tab away and back: the editor hides and shows again, over a tree still in nav.
    @Test func anOpenEditorKeepsTheTreeInKeyboardNavWhileFacetIsInactive() {
        inKeyboardNav {
            let (generation, _) = controller.editorSlot.open(treeKbNav: true)
            facetGoesInactive()
            #expect(controller.treeKbNav)
            controller.finishEditor(generation: generation, leavingFacet: false)
            #expect(!controller.treeKbNav, "closed behind the other app")
        }
    }

    /// `view --open tree` with an editor open: left on the screen, the editor would get no key.
    @Test(arguments: [true, false])
    func theTreeTakingTheKeyboardClosesTheEditorAndKeepsIt(treeKbNav: Bool) {
        inKeyboardNav {
            let (generation, _) = controller.editorSlot.open(treeKbNav: treeKbNav)
            controller.panelHost.onKeyChanged?(true)
            #expect(!controller.editorSlot.isOpen)
            controller.finishEditor(generation: generation, leavingFacet: false)
            #expect(controller.treeKbNav)
        }
    }
}
