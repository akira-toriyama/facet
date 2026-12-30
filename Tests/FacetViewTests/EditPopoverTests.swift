import AppKit
import SwiftUI
import Testing
import ThemeKit
@testable import FacetView

/// Which outside clicks close an editor (t-r82k). The candidate list of an input
/// method is a panel of facet's own process that facet did not make.
@MainActor
@Suite(.serialized)
struct EditPopoverTests {

    /// Whether a click on `window` closes an editor.
    private func closes(on window: NSWindow?, composing: Bool, menuOpen: Bool = false) -> Bool {
        var closed = false
        let popover = EditPopover(content: Color.clear.frame(width: 100, height: 40),
                                  anchor: .zero,
                                  outsideClickCloses: { !menuOpen },
                                  isComposing: { composing },
                                  onOutsideClick: { closed = true })
        popover.outsideClick(on: window)
        popover.close()
        return closed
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
}
