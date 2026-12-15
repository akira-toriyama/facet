// What the user picked inside the overview grid. The workspace
// case fires for clicks on a cell's empty area; the window case
// fires for clicks on a specific window thumb inside a cell
// (z-order: window thumbs draw last so they win the more-specific
// hit).

import FacetCore

public enum GridPick: Sendable, Equatable {
    case workspace(workspaceIndex: Int)
    /// A specific window thumb. `homeWorkspaceIndex` is the WINDOW's home WS
    /// (0-based wire index) — the workspace of the cell it was drawn in.
    case window(homeWorkspaceIndex: Int, pid: Int, windowID: WindowID)
}
