// How a cancelled drag's ghost leaves the grid and the rail: it flies home to
// what it was lifted from while it fades. A committed drop's ghost must not
// move (the landed window appears elsewhere), so the flight belongs to the
// cancel alone: the view models clear the drag inside `withAnimation` there,
// and nowhere else.

import SwiftUI

/// How long a cancelled drag's ghost takes to fly home (s).
public let overviewGhostReturnDuration: TimeInterval = 0.15

/// Removal transition for a drag ghost placed with `.position(location)`.
/// Outside an animated transaction it has no effect: the ghost just goes.
/// The ghost needs a `.zIndex` above its siblings: a `ZStack` draws a view that
/// is leaving at the bottom, so without one the flight hides under the overview.
public struct GhostReturnTransition: Transition {
    let offset: CGSize

    /// `home` is the rect the ghost was lifted from; nil (its source is no
    /// longer on screen) fades it in place.
    public init(from location: CGPoint, home: CGRect?) {
        offset = home.map { CGSize(width: $0.midX - location.x,
                                   height: $0.midY - location.y) } ?? .zero
    }

    public func body(content: Content, phase: TransitionPhase) -> some View {
        let gone = phase == .didDisappear
        content
            .offset(gone ? offset : .zero)
            .opacity(gone ? 0 : 1)
    }
}
