// `facet daemon --rescue` — one-shot crash recovery. facet parks hidden
// windows at a display's bottom-right anchor sliver `(maxX-1, maxY-1)`
// (position only, no resize). A graceful quit restores them itself
// (mechanism ①); but if facet CRASHES, those windows are stranded in
// the corner. `daemon --rescue` is the documented recovery command:
// it scans the ACTIVE desktop for corner-parked windows and moves
// them back on-screen, then exits — WITHOUT starting the server
// (facet is presumed dead).
//
// Stateless (detects purely from live geometry — facet never persists,
// memory: config-default-behavior) and approximate ("anywhere on screen is fine":
// the goal is just to make them visible, not to restore the exact
// pre-park position). Active-desktop scope only — public AX can move
// windows on the current Space only (memory: facet-per-native-space-ws);
// re-run after switching desktops to rescue another one.
//
import AppKit
import CLIKit
import CoreGraphics
import FacetAccessibility
import FacetCore

extension FacetApp {

    /// Scan the active desktop for anchor-sliver-parked windows and
    /// move each back on-screen. Reuses facet's own `com.facet.app`
    /// AX grant (AX trust is keyed on code signature, so a one-shot
    /// invocation of the signed binary is trusted just like the
    /// server). Exit 0 when done (N moved, including N=0 — nothing to
    /// rescue is success), 1 when Accessibility is not granted.
    @MainActor
    static func rescue(_: CLIKit.Invocation) -> CLIKit.Outcome {
        if let msg = AXPermission.errorMessageIfMissing() {
            return .fail(1, "facet: \(msg)")
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        let candidates = AXRescue.liveCandidates(excludingPID: selfPID)

        // Per-display on-screen destination. `visibleFrame` is
        // @MainActor; this one-shot runs on the main thread with no
        // run loop yet, so `assumeIsolated` is safe (memory: R1 in the
        // window-rescue plan).
        let moved = AXRescue.rescueCornerParked(candidates) { bounds in
            let anchor = CGPoint(x: bounds.maxX - 1, y: bounds.maxY - 1)
            let visible = MainActor.assumeIsolated {
                Displays.visibleFrame(containing: anchor)
            }
            return RescueGeometry.rescueTarget(visibleFrame: visible)
        }

        var outcome = CLIKit.Outcome.ok(
            "facet: rescued \(moved) window(s) on the active desktop")
        // A probe that fails says nothing about a server, so it adds no note.
        if case .running? = try? link.probe() {
            outcome.stderr = "facet: a server is running, so its next workspace "
                + "switch may hide them again\n"
        }
        return outcome
    }
}
