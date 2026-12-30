// Per-surface palette handle (facet PR-B).
//
// facet's theme used to be a single module-level `pal` (PaletteKit's
// `ResolvedPalette`), read at hundreds of view-side call sites. PR-B
// makes the theme PER-SURFACE: the tree panel, the grid overlay and the
// rail overlay each own their own resolved palette, driven by the config
// keys `[tree]/[grid]/[rail].theme` (`""` / unset = inherit `[theme]`).
//
// A `PaletteBox` is the shared, mutable handle that ties one surface's
// chrome together: the view plus its border / scrollers / overlays /
// popup all hold the SAME box, so a re-theme (hot-reload, `daemon --theme`) or
// a 30 Hz animator tick updates `box.pal` in ONE place and every reader
// of that surface sees it at once.
//
// Each `pal`-reading class keeps a `paletteBox` and exposes a computed
// `var pal { paletteBox.pal }`. That instance member shadows the legacy
// module-level `pal`, so the existing `pal.foreground` read sites are
// unchanged — they just resolve to the surface's box instead of the
// global. The Controller is the single writer.

import AppKit
import PaletteKit

@MainActor
public final class PaletteBox {
    private var theme: () -> ResolvedPalette

    /// The theme as macOS's light or dark appearance has it.
    public private(set) var pal: ResolvedPalette

    /// The theme on the solid black of the grid and the rail, which stay dark in the
    /// light appearance. It differs from `pal` only where a color follows macOS (all of
    /// `system`): here that color is the dark one for good.
    ///
    /// Resolved at each read, because a fixed color no longer follows the accent color
    /// the user picks in System Settings: the next grid or rail to open has the new one.
    ///
    /// Resolving the theme in the dark appearance is not enough: a tint that a view
    /// makes from a color that still follows macOS (`withAlphaComponent`, so sill's
    /// `surface(_:)` too) takes the appearance of that moment.
    public var onBlack: ResolvedPalette {
        var palette = pal
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            func fixed(_ c: NSColor) -> NSColor { c.usingColorSpace(.sRGB) ?? c }
            let p = theme()
            palette = p.with(
                foreground: fixed(p.foreground), muted: fixed(p.muted),
                tertiary: fixed(p.tertiary), primary: fixed(p.primary),
                secondary: fixed(p.secondary))
        }
        return palette
    }

    /// `theme` must resolve the palette itself, not return one resolved before:
    /// `onBlack` runs it again, in the dark appearance.
    public init(_ theme: @escaping () -> ResolvedPalette) {
        self.theme = theme
        pal = theme()
    }

    /// Replace the theme. The rule for `theme` is `init`'s.
    public func set(_ theme: @escaping () -> ResolvedPalette) {
        self.theme = theme
        pal = theme()
    }
}
