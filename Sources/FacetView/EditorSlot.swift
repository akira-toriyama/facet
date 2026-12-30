// The tag editor and the section editor share ONE slot (t-67hz ⑩): opening
// either closes whichever is open, so the two never stand on screen together.
// The tree taking the keyboard closes it too (`yieldToTree`): left on the screen,
// it would get no key.
//
// An editor that takes key may first have to turn facet into a regular,
// active app (when the tree was passive), and its close undoes exactly that.
// When one editor replaces another, the activation stays as the first one set
// it: the replaced editor's close must NOT undo it, or facet drops to
// `.accessory` under the editor that just opened (and the app it remembered
// to hand focus back to is lost). Each open gets a generation, and a close
// that carries an older one is stale.

/// The open/close bookkeeping of the editor slot. Pure — the Controller
/// carries out what it returns.
public struct EditorSlot: Sendable, Equatable {

    /// What an open asks the Controller to do before it shows the editor.
    public enum OpenPlan: Sendable, Equatable {
        /// The slot was empty: activate facet first when `selfActivate`
        /// (the tree was passive), remembering the frontmost app.
        case fresh(selfActivate: Bool)
        /// An editor holds the slot: close it (its close is stale now) and
        /// keep the activation it set.
        case handover
    }

    /// What a close asks the Controller to do.
    public enum ClosePlan: Sendable, Equatable {
        /// The editor activated facet itself: back to `.accessory`, and hand
        /// focus back to the app it remembered.
        case revertActivation
        /// The tree was in keyboard nav: give it key back.
        case rekeyTree
        /// The user is in another app, or on the way there: leave the keyboard to
        /// that app, and let the tree go passive, as when it loses key itself.
        case yield
    }

    public private(set) var generation = 0
    public private(set) var isOpen = false
    /// The open editor (or the one it replaced) turned facet regular + active.
    public private(set) var selfActivated = false

    public init() {}

    /// An editor is about to open. `treeKbNav`: the tree holds keyboard nav
    /// (facet is already a regular, active app). Returns the generation the
    /// new editor's close must carry.
    public mutating func open(treeKbNav: Bool) -> (generation: Int, plan: OpenPlan) {
        generation &+= 1
        if isOpen { return (generation, .handover) }
        isOpen = true
        selfActivated = !treeKbNav
        return (generation, .fresh(selfActivate: selfActivated))
    }

    /// The editor opened as `generation` closed. nil when it is stale — a
    /// newer editor owns the slot, so there is nothing to undo.
    /// `staysInFacet`: facet is the active app, and what closed the editor does
    /// not change that.
    public mutating func close(generation: Int, staysInFacet: Bool) -> ClosePlan? {
        guard isOpen, generation == self.generation else { return nil }
        isOpen = false
        defer { selfActivated = false }
        guard staysInFacet else { return .yield }
        return selfActivated ? .revertActivation : .rekeyTree
    }

    /// The tree took the keyboard (`view --open tree`). True when an editor is open: it
    /// must close, and its close is stale. The tree has key and facet is regular + active,
    /// so there is nothing to undo.
    public mutating func yieldToTree() -> Bool {
        defer { isOpen = false; selfActivated = false }
        return isOpen
    }
}
