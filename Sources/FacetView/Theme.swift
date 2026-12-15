// Shared view helpers: the layout-mode badge label + icon (tree / grid /
// rail and the layout picker). The drag-handle dots are `GripDots`. The
// theme state itself (`pal`, `uiFont`) lives in sill's PaletteKit,
// re-exported via Palette.swift.

import Foundation

/// Compact label for a workspace's layout mode, shown on the small
/// per-WS header badge across tree / grid / rail. The master-edge
/// engines have long canonical names (`master-bottom` is 13 chars)
/// that overflow the narrow rail band, so abbreviate `master-EDGE` to
/// `m-EDGE` (≤ 8 chars — the same budget the old `centered` fit).
/// Display-only: the layout picker, CLI, and config keep the full
/// canonical name. Any non-master mode is returned verbatim.
public func layoutBadgeLabel(_ mode: String) -> String {
    guard mode.hasPrefix("master-") else { return mode }
    return "m-" + String(mode.dropFirst("master-".count))
}

/// `IconResolver` spec (`SF:<name>`) for a layout mode — shown on the
/// tree's layout-mode badge and beside each mode in the layout picker
/// (item 7). The master-EDGE engines map to the matching half-filled
/// rectangle so the glyph mirrors where the master pane sits; bsp / grid
/// / stack / float / spiral get a representative split. Unknown modes
/// return "" (no icon — `IconResolver` collapses it gracefully).
public func layoutModeIcon(_ mode: String) -> String {
    switch mode {
    case "bsp":           return "SF:square.split.2x2"
    case "stack":         return "SF:square.stack"
    case "float":         return "SF:macwindow"
    case "grid":          return "SF:square.grid.2x2"
    case "spiral":        return "SF:square.split.bottomrightquarter"
    case "master-left":   return "SF:rectangle.lefthalf.filled"
    case "master-right":  return "SF:rectangle.righthalf.filled"
    case "master-top":    return "SF:rectangle.tophalf.filled"
    case "master-bottom": return "SF:rectangle.bottomhalf.filled"
    case "master-center": return "SF:rectangle.center.inset.filled"
    default:              return ""
    }
}
