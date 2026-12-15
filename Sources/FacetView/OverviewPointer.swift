// The pointer half of the two overview surfaces (the grid and the rail),
// shared so a fix to it can never land in one surface only. That already
// happened once (t-67hz ①): the rail learned to release `pointerBusy` before
// its PopupMenu guard, the grid kept the old order, and a context menu opened
// mid-press (the `m` key) swallowed the grid's up event and froze snapshot
// application for the overlay's whole lifetime.
//
// The Controller owns the AppKit monitor; what each event DOES is decided
// here, pure, so the order is pinned by a test rather than by a comment.

/// The view model side of the overview's mouse monitor — the grid's and the
/// rail's view models both conform.
@MainActor
public protocol OverviewPointerModel: AnyObject {
    /// True while any pointer button is down inside the overlay: snapshot
    /// application waits for the release, so a backend refresh can't move
    /// cells under a gesture (the only envelope around sill's internal drag).
    var pointerBusy: Bool { get set }
    /// Ends a pointer drag whose SwiftUI gesture died without an `onEnded`
    /// (the monitor always sees the up event; the gesture may not).
    func pointerDragEndFallback()
}

/// The mouse events the overview's monitor listens to.
public enum OverviewPointerEvent: Sendable {
    case leftDown, leftUp, rightDown
}

/// What the overview's monitor does with one mouse event inside its overlay.
public enum OverviewPointerAction: Sendable, Equatable {
    /// Press: freeze snapshot application (`pointerBusy = true`).
    case press
    /// Release: on the next main-queue turn (after SwiftUI's own gesture
    /// handling) end a gesture that died without `onEnded`, then unfreeze;
    /// put the arrow cursor back now (a drag left it a closed hand).
    case release
    /// Open the surface's context menu and consume the event.
    case contextMenu
    /// Leave the event to someone else (the open PopupMenu's own monitor).
    case pass
}

/// The monitor's decision for `event`. The release is decided BEFORE the
/// PopupMenu guard: a menu that opened mid-press must not eat the up event,
/// or `pointerBusy` latches. Every other event belongs to an open menu.
public func overviewPointerAction(for event: OverviewPointerEvent,
                                  menuOpen: Bool) -> OverviewPointerAction {
    if event == .leftUp { return .release }
    if menuOpen { return .pass }
    switch event {
    case .leftDown:  return .press
    case .rightDown: return .contextMenu
    case .leftUp:    return .release
    }
}
