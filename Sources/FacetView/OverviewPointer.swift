// The view model side of the pointer monitor the two overview surfaces (the grid
// and the rail) share, `Controller.installOverviewMouseMonitor`.

/// The grid's and the rail's view models both conform.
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
