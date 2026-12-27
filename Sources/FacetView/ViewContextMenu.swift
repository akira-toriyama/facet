// facet's context menus, all of them: the tree, the grid and the rail show the
// SAME menu for a workspace header (layout-engine picker) and a window (ops
// menu), and the tag editor's Rename / Delete is one too. Each caller supplies
// its own snapshot, hit point and window; what the menu holds and how it looks
// is decided here. The menu itself is sill's `ThemedMenu`.
//
// Rows are grouped by section: a header row comes in each time the section name
// changes, even for a single group (item 4). A menu that filters by typing keeps
// the header of a group that still has a match.

import AppKit
import FacetCore
import ThemeKitUI

@MainActor
public enum ViewContextMenu {

    // MARK: - The one open menu

    /// The menu opened last; at most one is open at a time.
    private static var menu: ThemedMenu?
    /// facet's key monitors ask this first and leave the event alone while it is
    /// true. The menu keeps every key from the host, but AppKit runs local
    /// monitors in no fixed order, so the host's may see the key before the menu's.
    public private(set) static var isOpen = false

    /// One above the inline editors (`EditPopover`, `.popUpMenu`): windows of one
    /// level stack in the order they were last shown.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)

    /// Close the open menu, if there is one. No fade: a panel move that follows it
    /// blocks the main thread.
    public static func close() {
        menu?.dismiss(animated: false)
    }

    /// Open a menu at `scr` (screen coordinates) for the window `host`, closing the one
    /// that is open. The menu goes away when its host closes or loses key, and stays
    /// where it is while the host moves or changes size: the tree's panel does with
    /// every row it gains or loses.
    ///
    /// Every call makes a new `ThemedMenu`. sill decides once per menu, from the
    /// app's activation policy, whether its panel hides while the app is inactive,
    /// and facet's policy changes: `.regular` while the tree or an editor has the
    /// keyboard, `.accessory` otherwise. A menu kept from the first would never
    /// show in the second.
    static func open(_ items: [ThemedMenu.MenuItem], title: String,
                     titleTint: ListTint = .primary,
                     at scr: NSPoint, in host: NSWindow,
                     palette: ResolvedPalette, filterable: Bool = false) {
        close()
        let m = ThemedMenu(palette: palette)
        m.density = .comfortable
        m.level = level
        m.title = title
        m.titleTint = titleTint
        m.showsCheckColumn = true
        m.highlightLook = .tinted
        m.highlightsCheckedOnOpen = true
        m.wrapsHighlight = false
        m.widthRange = 180...360
        m.filtersByTyping = filterable
        m.ownsKeyboard = true
        m.dismissesFromOtherApps = true
        m.dismissesOnHostFrameChange = false
        m.items = items
        m.onOpenChange = { open in
            isOpen = open
            log.debug("contextMenu \"\(title)\" \(open ? "open, \(items.count) rows" : "closed")")
        }
        menu = m
        m.present(at: host.convertPoint(fromScreen: scr), in: host)
    }

    // MARK: - Rows

    /// One menu row before sectioning. `section` groups rows under a header ("" =
    /// no header); `icon` is an `IconResolver` spec (`SF:<name>`, "" = none).
    /// `checked` marks the current value. `run` fires on pick, once the menu has
    /// closed.
    struct Entry {
        let label: String
        let icon: String
        let section: String
        var checked: Bool = false
        /// Instead of the section's colour (the destructive Close: `.error`).
        var tint: ListTint?
        let run: () -> Void
    }

    /// item 10 colour scheme: layout rows in `primary`, tag rows and the rows of a
    /// header menu's own section (§E) in `secondary`, the others neutral.
    private static func sectionTint(_ section: String) -> ListTint {
        switch section {
        case "Layout":          return .primary
        case "Tags", "Section": return .secondary
        default:                return .none
        }
    }

    /// The menu rows of `entries`, a header ahead of each section.
    static func rows(_ entries: [Entry]) -> [ThemedMenu.MenuItem] {
        var rows: [ThemedMenu.MenuItem] = []
        var last = ""
        for e in entries {
            if e.section != last, !e.section.isEmpty {
                rows.append(.header(e.section, id: "header:\(rows.count)")
                    .tinted(sectionTint(e.section)))
            }
            last = e.section
            rows.append(ThemedMenu.MenuItem(
                id: "row:\(rows.count)", title: e.label,
                icon: IconResolver.menuIcon(e.icon),
                isChecked: e.checked, action: e.run)
                .tinted(e.tint ?? sectionTint(e.section)))
        }
        return rows
    }

    // MARK: - Menus

    /// Layout-engine picker for a workspace header. `ws` is the 0-based
    /// workspace index; `workspaces` the view's current snapshot (for the
    /// checkmark on the active mode). `header` is the §D `index (label)`
    /// caption composed by the caller.
    public static func showLayout(
        at scr: NSPoint,
        in host: NSWindow,
        backend: any WindowBackend,
        workspaceIndex ws: Int,
        workspaces: [Workspace],
        header: String,
        palette: ResolvedPalette,
        filterable: Bool = false,
        onRename: (() -> Void)? = nil
    ) {
        let entries = layoutEntries(
            modes: backend.layoutModes,
            current: workspaces.first { $0.index == ws }?.layoutMode,
            onRename: onRename) { mode in
                cliQueue.async { backend.setLayoutMode(workspaceIndex: ws, mode: mode) }
            }
        open(rows(entries), title: header, at: scr, in: host,
             palette: palette, filterable: filterable)
    }

    /// §E: SECTION ▸ Rename above LAYOUT ▸ … (settled item #1).
    static func layoutEntries(modes: [String], current: String?,
                              onRename: (() -> Void)?,
                              pick: @escaping (String) -> Void) -> [Entry] {
        var entries: [Entry] = []
        if let onRename {
            entries.append(Entry(label: "Rename", icon: "SF:pencil",
                                 section: "Section", run: onRename))
        }
        return entries + modes.map { mode in
            Entry(label: mode, icon: layoutModeIcon(mode),
                  section: "Layout", checked: mode == current) { pick(mode) }
        }
    }

    /// Rename-only header menu for an isolate desktop's synthesized sections
    /// (matched / holding). Neither owns a layout to pick: an isolate desktop's
    /// `layout` is a key on the `[desktop.N]` TABLE, not on a section. So both
    /// offer ONLY `SECTION ▸ Rename` (the same row the workspace `showLayout`
    /// puts above its LAYOUT group). `header` is the §D `index (label)` caption.
    public static func showSectionRenameMenu(
        at scr: NSPoint,
        in host: NSWindow,
        header: String,
        palette: ResolvedPalette,
        filterable: Bool = false,
        onRename: @escaping () -> Void,
        onEditMatch: (() -> Void)? = nil
    ) {
        // §E: SECTION ▸ Rename, as in the layout picker.
        var entries: [Entry] = [
            Entry(label: "Rename", icon: "SF:pencil",
                  section: "Section", run: onRename),
        ]
        // t-0020: the MATCHED header also offers "Edit match" (live-tune the
        // isolate desktop's filter). No trailing ellipsis — it matches the
        // sibling "Rename" row (both open the same inline editor). A section
        // with no match of its own passes nil and gets Rename alone.
        if let onEditMatch {
            entries.append(Entry(label: "Edit match",
                                 icon: "SF:line.3.horizontal.decrease.circle",
                                 section: "Section", run: onEditMatch))
        }
        open(rows(entries), title: header, at: scr, in: host,
             palette: palette, filterable: filterable)
    }

    /// Panel-level menu for the pinned "Desktop N" band — the third
    /// right-click surface (scope hierarchy: panel ▸ workspace ▸ window).
    /// Exposes the tree-wide keyboard modes that are otherwise reachable
    /// only by entering keyboard nav: Search (the `s` key). Picking an item
    /// runs its callback, which self-activates facet — no window is focused,
    /// so the #66 same-app-focus invariant and the never-steal-focus contract
    /// both hold (contrast a window-row click, which must NOT grab key).
    public static func showDesktop(
        at scr: NSPoint,
        in host: NSWindow,
        palette: ResolvedPalette,
        ordinal: Int? = nil,
        onSearch: @escaping () -> Void
    ) {
        let entries: [Entry] = [
            Entry(label: "Search", icon: "SF:magnifyingglass",
                  section: "Find", run: onSearch),
        ]
        // Title carries the mac-desktop number (matching the pinned
        // "Desktop N" band the menu pops from); bare "Desktop" if unknown.
        let header = ordinal.map { "Desktop \($0)" } ?? "Desktop"
        open(rows(entries), title: header, at: scr, in: host, palette: palette)
    }

    /// The tag editor's menu for the tag `name` (manage mode): Rename / Delete.
    static func showTag(
        at scr: NSPoint,
        in host: NSWindow,
        name: String,
        palette: ResolvedPalette,
        onRename: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        let entries = [
            Entry(label: "Rename", icon: "", section: "", tint: .secondary, run: onRename),
            Entry(label: "Delete", icon: "", section: "", tint: .secondary, run: onDelete),
        ]
        open(rows(entries), title: "#\(name)", titleTint: .secondary,
             at: scr, in: host, palette: palette)
    }

    /// Window-ops menu for a window (close / float / master / stack /
    /// sticky, gated by the window's state). `runOps` runs the chosen
    /// non-close ops against the window — the caller threads it to the
    /// controller's `runWindowOps` (close goes straight to the backend).
    public static func showWindow(
        at scr: NSPoint,
        in host: NSWindow,
        backend: any WindowBackend,
        workspaceIndex ws: Int,
        workspaces: [Workspace],
        pid: Int,
        windowID id: WindowID,
        title: String,
        palette: ResolvedPalette,
        filterable: Bool = false,
        onEditTags: ((_ pid: Int, _ id: WindowID, _ title: String, _ anchor: NSPoint) -> Void)? = nil,
        runOps: @escaping (_ ops: [WindowAction], _ window: Window) -> Void
    ) {
        let wsModel = workspaces.first { $0.index == ws }
        let mode = wsModel?.layoutMode ?? ""
        let win = wsModel?.windows.first { $0.id == id }
        let floating = win?.isFloating ?? false
        let isMaster = win?.isMaster ?? false
        let isSticky = win?.isSticky ?? false
        // Non-floating tiled members — what stack cycling rotates over.
        let windowCount = wsModel?.windows.filter { !$0.isFloating }.count ?? 0
        let items = backend.windowMenu(mode: mode, floating: floating,
                                       isMaster: isMaster,
                                       windowCount: windowCount,
                                       isSticky: isSticky)
        // Open the tag panel at the SAME anchor the menu used (`scr` = level with
        // the row, the `m` height), not beside the tree top.
        let entries = windowEntries(
            items, onTag: onEditTags.map { edit in { edit(pid, id, title, scr) } }
        ) { item in
            if item.isClose {
                cliQueue.async { backend.closeWindow(id) }
            } else {
                let window = Window(id: id, pid: pid, appName: "",
                                    title: title, isFocused: false,
                                    isFloating: floating, frame: nil)
                runOps(item.ops, window)
            }
        }
        open(rows(entries), title: "Window", at: scr, in: host,
             palette: palette, filterable: filterable)
    }

    /// The backend's items, each with its own icon and section, ordered LAYOUT →
    /// TAGS → ACTION (item 12): tiling ops first, then the window's tags, then its
    /// state and the destructive ops. `onTag` opens the tag editor on the window
    /// (R10); the grid and the rail have none, so no `Tag` row. Close is `error`,
    /// the one row of its section with a colour (item 10).
    static func windowEntries(_ items: [WindowMenuItem],
                              onTag: (() -> Void)?,
                              pick: @escaping (WindowMenuItem) -> Void) -> [Entry] {
        func entry(_ item: WindowMenuItem) -> Entry {
            Entry(label: item.label, icon: item.icon, section: item.section,
                  tint: item.isClose ? .error : nil) { pick(item) }
        }
        let tag = onTag.map { Entry(label: "Tag", icon: "SF:tag", section: "Tags", run: $0) }
        return items.filter { $0.section == "Layout" }.map(entry)
            + [tag].compactMap { $0 }
            + items.filter { $0.section != "Layout" }.map(entry)
    }
}
