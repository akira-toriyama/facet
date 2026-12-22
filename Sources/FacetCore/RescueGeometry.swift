// Pure geometry behind the window-rescue feature — un-stranding
// windows that facet parked at a display's bottom-right anchor
// sliver `(maxX-1, maxY-1)` and then left there when it quit or
// crashed. Two stateless helpers, both unit-testable without
// NSScreen / AX / AppKit: they take rectangles / points in, answer
// a geometric question, return a bool / point out.
//
// Why this lives in FacetCore, separate from `Displays` (the
// NSScreen wrapper in FacetAccessibility): same split as
// `DisplayGeometry` — `Displays` asks the OS what the screens look
// like (side-effectful, not test-isolated, stays in the AX module);
// `RescueGeometry` is pure CGRect / CGPoint maths over those answers
// (no AppKit, no AX), so it belongs here where the testable half
// stays testable. Sibling of `DisplayGeometry.swift`.
//
// Used by all three rescue mechanisms (memory: facet-window-policy /
// facet-hide-fork-scope):
//   ① graceful restore-on-terminate uses EXACT recorded origins, so
//      it does NOT need these helpers.
//   ② auto-heal on desktop activation finds orphan slivers via
//      `parkDisplay` and moves them to `rescueTarget`.
//   ③ `facet daemon --rescue` one-shot does the same detection + move.

import CoreGraphics

public enum RescueGeometry {

    /// One display, both rects in Quartz coords (top-left origin).
    public struct Display: Equatable, Sendable {
        public let bounds: CGRect
        /// `bounds` minus the menu bar and the Dock.
        public let visibleFrame: CGRect

        public init(bounds: CGRect, visibleFrame: CGRect) {
            self.bounds = bounds
            self.visibleFrame = visibleFrame
        }
    }

    /// How far inside an edge a parked origin can land. `parkAnchor`
    /// REQUESTS `(maxX-1, maxY-1)`, but macOS CLAMPS the window so that
    /// its title bar stays above the bottom of the VISIBLE frame: 32pt for
    /// TextEdit, 41 for Chrome, 52 for a window with a toolbar (Finder,
    /// Safari, System Settings). With the Dock on the right it also keeps
    /// 40pt of the width left of the Dock. Do not widen the band to reach
    /// over the Dock: its size is a user setting, so a wider band still
    /// misses a larger Dock and starts to move ordinary windows.
    public static let cornerBand: CGFloat = 60

    /// True when `origin` (a window's top-left) sits in `display`'s
    /// bottom-right corner — i.e. the window is a parked sliver (almost
    /// entirely off-screen past the corner, only the clamped title-bar
    /// corner showing). On each axis the corner is the display's own edge
    /// or the visible frame's, because the clamp works against the visible
    /// frame: a Dock at the bottom or on the right keeps a sliver its whole
    /// size away from the display's edge. Detection is by POSITION only:
    /// `parkAnchor` never resizes, so the window keeps its real size and
    /// only its near-corner origin betrays the park. No real window keeps
    /// its top-left this close to the corner, so the band is safe against
    /// false positives.
    public static func isCornerParked(origin: CGPoint,
                                      on display: Display,
                                      band: CGFloat = cornerBand)
        -> Bool
    {
        func near(_ value: CGFloat, _ edges: CGFloat...) -> Bool {
            edges.contains { (0...band).contains($0 - value) }
        }
        return near(origin.x, display.bounds.maxX, display.visibleFrame.maxX)
            && near(origin.y, display.bounds.maxY, display.visibleFrame.maxY)
    }

    /// The display that `origin` is parked on, or nil when the window is
    /// not a parked sliver. A sliver keeps its origin a pixel inside its
    /// display, so only the display that contains it can match.
    public static func parkDisplay(of origin: CGPoint,
                                   among displays: [Display]) -> Display? {
        displays.first {
            $0.bounds.contains(origin) && isCornerParked(origin: origin, on: $0)
        }
    }

    /// Approximate on-screen rescue origin: the display's visible
    /// frame top-left nudged in by `inset` so the title bar is
    /// grabbable and clear of the menu bar. Approximate is fine — the
    /// goal is just to get the window back on-screen ("anywhere on
    /// OK"); the exact pre-park position is only restored on graceful
    /// quit (mechanism ①), which has it in memory.
    public static func rescueTarget(visibleFrame: CGRect,
                                    inset: CGFloat = 24) -> CGPoint {
        CGPoint(x: visibleFrame.minX + inset,
                y: visibleFrame.minY + inset)
    }
}
