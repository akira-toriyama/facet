import AppKit
import SwiftUI
import Testing
import ThemeKit
@testable import FacetView

/// Which outside clicks close an editor (t-r82k), and which of them take the user to
/// another app (t-1f0z). The candidate list of Kotoeri is a panel of facet's own
/// process that facet did not make.
@MainActor
@Suite(.serialized)
struct EditPopoverTests {

    /// Whether a click on `window` closes an editor.
    private func closes(on window: NSWindow?, composing: Bool, menuOpen: Bool = false) -> Bool {
        leaves(on: window, activatesItsApp: false, composing: composing, menuOpen: menuOpen) != nil
    }

    /// Whether the editor that a click on `window` closed says that the user is leaving
    /// facet. nil: the click closed nothing.
    private func leaves(on window: NSWindow?, activatesItsApp: Bool, composing: Bool = false,
                        menuOpen: Bool = false) -> Bool? {
        var leaving: Bool?
        let popover = EditPopover(content: Color.clear.frame(width: 100, height: 40),
                                  anchor: .zero,
                                  outsideClickCloses: { !menuOpen },
                                  isComposing: { composing },
                                  onOutsideClick: { leaving = $0 })
        popover.outsideClick(on: window, activatesItsApp: activatesItsApp)
        popover.close()
        return leaving
    }

    private let candidateList = NSPanel()
    private let treePanel = makeWindowShell(WindowShellSpec(keyMode: .never, level: .floating))

    @Test func aClickOnACandidateKeepsTheEditor() {
        #expect(!closes(on: candidateList, composing: true))
    }

    @Test func aClickElsewhereClosesTheEditorEvenWhileComposing() {
        #expect(closes(on: treePanel, composing: true))
        #expect(closes(on: nil, composing: true), "another app's window")
    }

    @Test func everyOutsideClickClosesTheEditorWithNoConversion() {
        for window in [candidateList, treePanel, nil] {
            #expect(closes(on: window, composing: false))
        }
    }

    @Test func anOpenMenuOfTheEditorOwnsTheClick() {
        #expect(!closes(on: nil, composing: false, menuOpen: true))
    }

    @Test func onlyAClickThatActivatesAnotherAppLeavesFacet() {
        #expect(leaves(on: nil, activatesItsApp: true) == true)
        #expect(leaves(on: nil, activatesItsApp: false) == false, "a right-click, or the menu bar")
        #expect(leaves(on: treePanel, activatesItsApp: true) == false, "a window of facet")
    }

    @Test func aLeftClickOnANormalWindowOrTheDesktopActivatesItsApp() {
        func activates(_ type: NSEvent.EventType, _ modifiers: NSEvent.ModifierFlags = [],
                       level: CGWindowLevelKey = .normalWindow) -> Bool {
            EditPopover.clickActivates(type, modifiers: modifiers,
                                       windowLevel: Int(CGWindowLevelForKey(level)))
        }
        #expect(activates(.leftMouseDown))
        #expect(activates(.leftMouseDown, level: .desktopIconWindow))
        #expect(activates(.leftMouseDown, level: .floatingWindow))
        #expect(activates(.leftMouseDown, level: .modalPanelWindow))
        #expect(!activates(.rightMouseDown))
        #expect(!activates(.leftMouseDown, .command))
        #expect(!activates(.leftMouseDown, level: .mainMenuWindow))
        #expect(!activates(.leftMouseDown, level: .dockWindow))
    }
}
