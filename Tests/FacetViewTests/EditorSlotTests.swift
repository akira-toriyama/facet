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
        #expect(slot.close(generation: gen, facetActive: true) == .revertActivation)
        #expect(!slot.isOpen)
    }

    @Test func keyboardNavTreeIsReKeyedOnClose() {
        var slot = EditorSlot()
        let (gen, plan) = slot.open(treeKbNav: true)
        #expect(plan == .fresh(selfActivate: false))
        #expect(slot.close(generation: gen, facetActive: true) == .rekeyTree)
    }

    /// The editor of a keyboard-nav tree closes after the user went to another
    /// app: with key back, the tree would keep facet `.regular` behind that app.
    @Test func anEditorClosedBehindAnotherAppLeavesTheTreePassive() {
        var slot = EditorSlot()
        let (gen, _) = slot.open(treeKbNav: true)
        #expect(slot.close(generation: gen, facetActive: false) == .settleTree)
        #expect(!slot.isOpen)
    }

    @Test func aSecondEditorTakesTheSlotOverWithTheFirstActivation() {
        // A passive tree: the first editor turned facet regular + active.
        var slot = EditorSlot()
        let (first, _) = slot.open(treeKbNav: false)
        // The tree has key again without a click (`view --open tree`), and `t`
        // opens the tag manager while the section editor is still up.
        let (second, plan) = slot.open(treeKbNav: true)
        #expect(plan == .handover, "the open editor must be closed first")
        // Closing the replaced editor undoes nothing…
        #expect(slot.close(generation: first, facetActive: true) == nil)
        #expect(slot.isOpen)
        // …and the new editor's close reverts the activation the FIRST one
        // set, not the re-key its own open would have chosen.
        #expect(slot.close(generation: second, facetActive: true) == .revertActivation)
        #expect(!slot.isOpen)
    }

    @Test func aCloseRunsOnce() {
        var slot = EditorSlot()
        let (gen, _) = slot.open(treeKbNav: true)
        #expect(slot.close(generation: gen, facetActive: true) == .rekeyTree)
        #expect(slot.close(generation: gen, facetActive: true) == nil)
    }

    @Test func reopeningTheSameEditorIsAHandoverToo() {
        // A panel's own show() closes its previous instance first; that close
        // fires after the Controller has already opened the new generation.
        var slot = EditorSlot()
        let (first, _) = slot.open(treeKbNav: false)
        let (second, plan) = slot.open(treeKbNav: false)
        #expect(plan == .handover)
        #expect(slot.close(generation: first, facetActive: true) == nil)
        #expect(slot.close(generation: second, facetActive: true) == .revertActivation)
    }
}
