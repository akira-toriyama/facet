// Layout metrics for the tree panel around its list, shared by
// `TreePanelView` and the panel host. The tree's rows are sill's `ThemedListView`
// and take their metrics from sill's `ListMetrics`.

import CoreGraphics

/// Default tree panel width. Public so the panel host (FacetApp's
/// PanelHost) can pick it up without redefining the number.
/// User-resizable at runtime (any panel edge).
public let defaultTreePanelWidth: CGFloat = 248

/// Height of the search band while it is open.
public let treeSearchBandH: CGFloat = 38

/// Width of the sliver along the panel's edges that belongs to the OS: a click
/// there must reach normal window dispatch, where `.resizable`'s theme-frame edge
/// handling starts a resize (t-yr1j). Slightly over AppKit's own band, so a click
/// under the resize cursor never moves the panel.
public let treePanelResizeBand: CGFloat = 6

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
