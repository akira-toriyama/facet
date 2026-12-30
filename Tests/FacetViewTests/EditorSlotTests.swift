import Testing
@testable import FacetView

/// t-67hz ⑩: the tag editor and the section editor share one slot. Opening
/// either while the other is up hands the slot over: the replaced editor's
/// close is stale, so it can't undo the activation under the new editor.
struct EditorSlotTests {

    @Test func passiveTreeActivatesAndTheCloseReverts() {
        var slot = EditorSlot()
        let (gen, plan) = slot.open(treeKbNav: false)
        #expect(plan == .fresh(selfActivate: true))
        #expect(slot.close(generation: gen, staysInFacet: true) == .revertActivation)
        #expect(!slot.isOpen)
    }

    @Test func keyboardNavTreeIsReKeyedOnClose() {
        var slot = EditorSlot()
        let (gen, plan) = slot.open(treeKbNav: true)
        #expect(plan == .fresh(selfActivate: false))
        #expect(slot.close(generation: gen, staysInFacet: true) == .rekeyTree)
    }

    /// The editor of a keyboard-nav tree closes after the user went to another
    /// app: with key back, the tree would keep facet `.regular` behind that app.
    @Test func anEditorClosedBehindAnotherAppLeavesTheTreePassive() {
        var slot = EditorSlot()
        let (gen, _) = slot.open(treeKbNav: true)
        #expect(slot.close(generation: gen, staysInFacet: false) == .yield)
        #expect(!slot.isOpen)
    }

    /// The editor of a passive tree closes on the way to another app: the app that was
    /// in front before the editor must not come back over the one the user clicked.
    @Test func anEditorClosedOnTheWayToAnotherAppHandsFocusBackToNobody() {
        var slot = EditorSlot()
        let (gen, _) = slot.open(treeKbNav: false)
        #expect(slot.close(generation: gen, staysInFacet: false) == .yield)
        #expect(!slot.isOpen)
    }

    @Test func aSecondEditorTakesTheSlotOverWithTheFirstActivation() {
        // A passive tree: the first editor turned facet regular + active.
        var slot = EditorSlot()
        let (first, _) = slot.open(treeKbNav: false)
        let (second, plan) = slot.open(treeKbNav: true)
        #expect(plan == .handover, "the open editor must be closed first")
        // Closing the replaced editor undoes nothing…
        #expect(slot.close(generation: first, staysInFacet: true) == nil)
        #expect(slot.isOpen)
        // …and the new editor's close reverts the activation the FIRST one
        // set, not the re-key its own open would have chosen.
        #expect(slot.close(generation: second, staysInFacet: true) == .revertActivation)
        #expect(!slot.isOpen)
    }

    /// `view --open tree` with an editor open. Undoing the activation would bring back the
    /// app from before the editor, over the tree that just took the keyboard.
    @Test(arguments: [true, false])
    func anEditorTheTreeTookTheKeyboardFromUndoesNothing(treeKbNav: Bool) {
        var slot = EditorSlot()
        let (gen, _) = slot.open(treeKbNav: treeKbNav)
        let editorCloses = slot.yieldToTree()
        #expect(editorCloses)
        #expect(slot.close(generation: gen, staysInFacet: true) == nil)
        let again = slot.yieldToTree()
        #expect(!again, "no editor is open now")
        #expect(slot.open(treeKbNav: true).plan == .fresh(selfActivate: false))
    }

    @Test func aCloseRunsOnce() {
        var slot = EditorSlot()
        let (gen, _) = slot.open(treeKbNav: true)
        #expect(slot.close(generation: gen, staysInFacet: true) == .rekeyTree)
        #expect(slot.close(generation: gen, staysInFacet: true) == nil)
    }

    @Test func reopeningTheSameEditorIsAHandoverToo() {
        // A panel's own show() closes its previous instance first; that close
        // fires after the Controller has already opened the new generation.
        var slot = EditorSlot()
        let (first, _) = slot.open(treeKbNav: false)
        let (second, plan) = slot.open(treeKbNav: false)
        #expect(plan == .handover)
        #expect(slot.close(generation: first, staysInFacet: true) == nil)
        #expect(slot.close(generation: second, staysInFacet: true) == .revertActivation)
    }
}
