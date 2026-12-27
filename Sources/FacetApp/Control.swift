// The client ↔ server link, declared once for both halves: the server
// claims it (Main.swift) and observes it (`Controller.installCLIControl`),
// and every client verb asks it whether a server runs before it posts.
//
// The DNC name and the status path are FROZEN wire: an old CLI must keep
// driving a new server and back. The name is shared by the dev and release
// bundles on purpose — it is a channel, not a bundle id — so the lock is
// too, and the two cannot run side by side.

import CLIKit
import DaemonKit
import FacetCore

extension FacetApp {
    static let link = DaemonLink(
        app: "facet",
        controlName: "com.facet.app.control",
        statusPath: StatusSnapshot.defaultPath)

    /// `facet daemon --resign`. The identity is `SIGNING_CN` in app.vars.
    static func resign(_: CLIKit.Invocation) -> CLIKit.Outcome {
        link.resign(bundle: "Facet.app", identity: "facet Local Signing")
    }
}
