// Everything inside the tree panel except the search field: the backdrop, the
// "Desktop N" band, the list with its loading ghost, and the border, cut to the
// panel's rounded shape. One SwiftUI tree in one hosting view, because a second
// hosting view laid over the list for the border would take its clicks:
// `NSHostingView.hitTest` answers with itself even where the content turns hit
// testing off (measured on macOS 26, 2026-12-23).
//
// The panel host (FacetApp's PanelHost) lays the search field over the space kept
// for it here, and routes the mouse-downs that AppKit has to see (`performDrag`).

import AppKit
import FacetView
import Observation
import SwiftUI
import ThemeKitUI

/// What the panel shows around the list. The palette stays in `TreeViewModel`.
@Observable
@MainActor
public final class TreePanelModel {
    /// The mac-desktop ordinal in the "Desktop N" band, nil while unknown.
    public var ordinal: Int?
    /// The type-to-filter band is open.
    public var isSearching = false
    /// The loading ghost covers the list.
    public var skeletonVisible = false
    /// `[border]`; a plain `primary` line while no effect is on.
    public var border = SurfaceBorder()
    /// Where the laid-out rows end, from the list's top; past it is blank. Not cut
    /// at the end of the list: when the list grows over a row that it has already
    /// laid out, it reports nothing that would move a cut one.
    public var rowsBottom: CGFloat = 0

    public init() {}

    /// The search band's height: 0 while it is closed.
    public var searchHeight: CGFloat { isSearching ? treeSearchBandH : 0 }
}

public struct TreePanelView: View {
    let panel: TreePanelModel
    let tree: TreeContentView

    /// The panel's corner. The window has no shape of its own: this one is what
    /// the desktop shows around and what the window's shadow follows.
    static let cornerRadius: CGFloat = 12
    private static let outline = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

    public init(panel: TreePanelModel, tree: TreeContentView) {
        self.panel = panel
        self.tree = tree
    }

    public var body: some View {
        let palette = tree.model.palette
        VStack(spacing: 0) {
            Color.clear.frame(height: panel.searchHeight)
            DesktopBandView(ordinal: panel.ordinal, palette: palette)
                .frame(height: DesktopBandView.height)
            tree
                // For the blank part. The rows set their own cursor over it.
                // `BlankHandle`'s alone left the arrow when the pointer came from
                // outside: the list's scroll view lies under it and sets one too
                // (measured in the capsule VM, 2026-12-23).
                .pointerStyle(.grabIdle)
                .overlay { BlankHandle(panel: panel) }
                .overlay { if panel.skeletonVisible { TreeSkeletonView(palette: palette) } }
        }
        .background { ThemedBackdropView(palette: palette, in: Self.outline) }
        .clipShape(Self.outline)
        .overlay {
            // The line lies inside its outer edge, so its centre turns a tighter
            // corner than the panel does.
            let corner = max(0, Self.cornerRadius - panel.border.lineWidth / 2)
            panel.border.view(palette: palette,
                              in: RoundedRectangle(cornerRadius: corner, style: .continuous))
                .clipShape(Self.outline)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

/// The blank space below the last row, a handle that moves the panel. The host's
/// mouse monitor does the work; this view makes the click reach it. AppKit asks the
/// view under a click whether it takes the click that would activate its window, and
/// the scroll view that lies here answers no, so on a passive panel the click was
/// dropped before any monitor saw it (measured in the capsule VM, 2026-08-11).
private struct BlankHandle: View {
    let panel: TreePanelModel

    var body: some View {
        PanelGrabArea()
            // The outer sliver keeps the OS resize cursor.
            .padding([.horizontal, .bottom], treePanelResizeBand)
            .padding(.top, panel.rowsBottom)
    }
}

/// A clear area that takes the first click of a passive panel and shows the open
/// hand.
struct PanelGrabArea: View {
    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .allowsWindowActivationEvents(true)
            .pointerStyle(.grabIdle)
    }
}
