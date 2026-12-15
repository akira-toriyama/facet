// Layout metrics for the tree panel's chrome — the pinned "Desktop N"
// band (`DesktopBandView`). The tree's rows are sill's `ThemedListView`
// and take their metrics from sill's `ListMetrics`.

import CoreGraphics

/// Default tree panel width. Public so the panel host (FacetApp's
/// PanelHost) can pick it up without redefining the number.
/// User-resizable at runtime (any panel edge).
public let defaultTreePanelWidth: CGFloat = 248

// The pinned "Desktop N" band.
let desktopBandH: CGFloat = 42          // band height; tall enough that the divider has padding above/below
let desktopBandDividerPad: CGFloat = 6   // divider's distance up from the band's bottom edge
let desktopBandFontSize: CGFloat = 14    // "Desktop N" label
let desktopBandLabelGap: CGFloat = 7     // grip → label
let rowPadX: CGFloat = 12                // left/right inset of the grip, label and divider
// Drag-grip glyph at the band's left edge — affords "grab this to move
// the panel". Width is the glyph box; the label is shifted right by
// grip + gap.
let headerGripW: CGFloat = 9
