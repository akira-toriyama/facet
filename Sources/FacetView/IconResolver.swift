// Icon spec → `NSImage`. Menu rows name their icon as `SF:<name>`, the spelling
// sibling `wand` uses, so the backend can say which icon an item has without
// AppKit. Every other glyph in facet is one of sill's Phosphor icons, by slug.
//
// All of them are TEMPLATE images: sill's parts colour them at draw time.

import AppKit
import FacetCore
import ThemeKit

@MainActor
public enum IconResolver {

    /// The side of a menu icon's canvas, and the size its symbol is drawn at.
    /// sill scales the canvas into the row's icon box.
    private static let menuCanvas: CGFloat = 26
    private static let menuSymbolPt: CGFloat = 16

    /// The menu icon `spec` names, or nil for "" (no icon). An unknown name is
    /// logged and gives no icon.
    ///
    /// The symbol is centred on a square canvas, because sill fits an image to the
    /// icon box: a bare `minus` or `xmark` would grow to the width of the widest
    /// symbol beside it.
    static func menuIcon(_ spec: String) -> NSImage? {
        guard !spec.isEmpty else { return nil }
        let name = spec.hasPrefix("SF:") ? String(spec.dropFirst(3)) : ""
        let look = NSImage.SymbolConfiguration(pointSize: menuSymbolPt, weight: .medium, scale: .large)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(look) else {
            log.line("icon-resolver: \"\(spec)\" names no SF Symbol — drawing no icon")
            return nil
        }
        return centred(symbol, side: menuCanvas)
    }

    /// `symbol` in the middle of a square canvas, made smaller if it does not fit.
    /// `nonisolated`, so the drawing handler has no actor: nothing says which thread
    /// asks an `NSImage` to draw.
    private nonisolated static func centred(_ symbol: NSImage, side: CGFloat) -> NSImage {
        let fit = min(1, side / max(symbol.size.width, symbol.size.height))
        let size = NSSize(width: symbol.size.width * fit, height: symbol.size.height * fit)
        let icon = NSImage(size: NSSize(width: side, height: side), flipped: false) { canvas in
            symbol.draw(in: NSRect(x: canvas.midX - size.width / 2, y: canvas.midY - size.height / 2,
                                   width: size.width, height: size.height))
            return true
        }
        icon.isTemplate = true
        return icon
    }

    /// One of sill's Phosphor icons, by slug.
    public static func phosphorImage(_ slug: String, pt: CGFloat) -> NSImage? {
        ThemeKit.phosphorImage(slug, pt: pt)
    }
}
