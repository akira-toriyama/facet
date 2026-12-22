// A captured window image shown as a card beside the tree row that
// triggered it: the tree's hover preview of windows on another workspace.
// Pooled by `PreviewOverlayPool` (a workspace header previews all of its
// windows at once).
//
// The window is sill's overlay shell (`OverlayShell`, t-yv9m): click-through,
// never key, never activates facet, shows while facet is inactive, and casts
// a shadow traced from the card. Its level is `.statusBar`; the tree panel
// sits one above it, so the panel stays operable on top of a preview.
// Everything the card shows is the SwiftUI `PreviewCard`.

import AppKit
import SwiftUI
import FacetCore
import ThemeKitUI

@MainActor
public final class PreviewOverlay {
    private let shell = OverlayShell(hasShadow: true, rootView: PreviewCard())
    public private(set) var shownWindow: WindowID?

    /// Per-surface palette (PR-B). Wired by the pool to the tree box —
    /// the preview border echoes the tree theme accent.
    public var paletteBox: PaletteBox!

    public init() {}

    /// `screenFrame` is the final on-screen panel rect in AppKit
    /// coords (bottom-left origin). Caller is responsible for
    /// sizing + positioning — see `Controller.popoverFrame`.
    public func show(_ img: NSImage, at screenFrame: NSRect, for id: WindowID) {
        shownWindow = id
        log.debug("previewOverlay show window=\(id.serverID) frame=\(screenFrame)")
        shell.rootView = PreviewCard(image: img, border: Color(nsColor: paletteBox.pal.primary))
        shell.show(at: screenFrame)           // orderFrontRegardless: never key
    }

    public func hide() {
        guard shownWindow != nil else { return }
        shownWindow = nil
        shell.hide()
    }
}

/// The preview card: the image fitted into the overlay's whole frame
/// (letterboxed if the aspect differs), clipped to a continuous 8 pt corner,
/// with a 2 pt accent border drawn inside the edge.
struct PreviewCard: View {
    var image: NSImage?
    var border: Color = .clear

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(shape)
        .overlay(shape.strokeBorder(border, lineWidth: 2))
    }
}
