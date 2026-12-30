// Active mode (tree keyboard navigation) — key-focus entry /
// exit, the local keyDown handler (full nav + type-to-filter
// sub-mode), and search begin / end. Extracted unchanged from
// Controller.swift (#182 phase 3) — same-module extension, no logic
// change. Stored state stays on the primary declaration
// (Controller.swift).

import AppKit
import FacetCore
import FacetView
import FacetViewTree
import ListCore            // DragContext/DropTarget (treeDrop — facet-2)

extension Controller {

    // MARK: - Active mode (tree keyboard navigation)
    //
    // The tree opens directly in this mode (no `--active` flag — it
    // was folded into `view --open tree`): enterActive makes the app/panel
    // key so a plain local NSEvent monitor receives ↑↓/Enter/Esc — no
    // Input Monitoring, no CGEventTap (those paths fail silently when
    // permissions are not granted, which is too easy a footgun).
    // Acting on a window (click / Enter) calls exitActive FIRST so
    // facet drops key before focusing — that's what keeps same-app
    // focus working (#66). The panel then settles back to passive.

    func enterActive() {
        log.debug("enterActive")
        setHidden(false)                           // ensure visible
        // kbMonitor was already installed by setHidden(false); its own
        // `panel.isKeyWindow` guard keeps it inert until we take key
        // just below. enterActive turns keyboard nav on to unlock the full nav
        // set (↑↓/Enter/Esc/etc) and takes key.
        prevApp = NSWorkspace.shared.frontmostApplication
        // A .accessory + .nonactivatingPanel app can't reliably
        // become key, so the local keyDown monitor wouldn't fire
        // and keys leaked to the window behind. Become a regular
        // app for the duration of keyboard mode so we actually
        // take key focus; revert on exit.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        panelHost.makeKey()
        treeKbNav = true
        panelHost.treeVM.seedCursor()      // SwiftUI cursor (Task 10)
        previewTargetChanged()             // popover follows the seeded cursor
    }

    func exitActive(restore: Bool) {
        log.debug("exitActive restore=\(restore) wasKbNav=\(treeKbNav)")
        // Don't remove kbMonitor here — it stays installed for the whole
        // session so `s` / nav fire the moment facet is key again (a new
        // `view --open tree` show, or the Desktop-header menu's
        // enterSearchFromMenu). Its own `panel.isKeyWindow` guard makes
        // it a no-op while the panel isn't key, so leaving it installed
        // is harmless. (Acting on a row drops key via exitActive — #66 —
        // so a focused window never has to fight facet for the keys.)
        guard treeKbNav else { return }
        treeKbNav = false
        panelHost.isSearching = false              // search dies with nav
        panelHost.treeVM.clearCursor()             // SwiftUI cursor (Task 10)
        panelHost.treeVM.cancelDrag()              // drop a lift with the mode
        panelHost.treeVM.setQuery("")              // un-filter (search died with nav)
        previewTargetChanged()                     // cursor gone → popovers down
        panelHost.resignKey()
        panelHost.layout()
        NSApp.setActivationPolicy(.accessory)      // back to LSUIElement
        if restore, let p = prevApp { p.activate() }
        prevApp = nil
    }

    /// Returns true if the key was consumed (swallowed so it doesn't
    /// beep or fall through to whatever is behind the panel).
    func handleKbKey(_ e: NSEvent) -> Bool {
        // Only intercept keys when our panel actually has focus.
        // Without this, the local monitor would catch keys while
        // a different window is key and silently swallow them.
        guard panelHost.panel.isKeyWindow else { return false }

        let ctrl = e.modifierFlags.contains(.control)
        let shift = e.modifierFlags.contains(.shift)

        // A context menu is up: its keys are its own monitor's. Don't run nav
        // or the search field's keys here.
        if ViewContextMenu.isOpen { return false }

        // -- Type-to-filter sub-mode --
        // Nav/commit keys consumed here; everything else returns
        // false so the event reaches the NSTextField (text + IME
        // work natively).
        if panelHost.isSearching {
            // While the IME has uncommitted text, intercept nothing:
            // Enter commits the conversion, arrows move candidates,
            // Esc cancels — all must reach the input.
            if panelHost.searchBar.isComposing { return false }
            switch e.keyCode {
            case 53:                                            // Esc
                if panelHost.searchBar.stringValue.isEmpty {
                    leaveSearchKeepingNav()   // back to nav, stay in tree
                } else {
                    panelHost.searchBar.clearText()   // fires onChange("") → live filter resets
                }
                return true
            // Arrows ride `treeMove` (not bare `moveCursor`) so the hover /
            // thumbnail preview follows the cursor here too — typing already
            // re-aims via the filter rebuild, but the arrow path used to
            // leave the preview frozen on the pre-arrow row (ledger L3).
            // Tab stays `treeMove` — `treeJump` would ADD a section-jump
            // this sub-mode never had.
            case 36, 76:  activateTreeCursor();               return true
            case 125:     treeMove(1);                        return true
            case 126:     treeMove(-1);                       return true
            case 48:      treeMove(shift ? -1 : 1);           return true
            default:      break
            }
            if ctrl, e.charactersIgnoringModifiers?.lowercased() == "n" {
                treeMove(1);  return true
            }
            if ctrl, e.charactersIgnoringModifiers?.lowercased() == "p" {
                treeMove(-1); return true
            }
            return false           // → NSTextField (typing, IME, ⌫)
        }

        // panel.isKeyWindow already implies keyboard nav was enabled by
        // `handlePanelKeyChange` — fall through to the full nav.

        // -- Normal keyboard nav --
        // t-tsxg Task 10: the cursor now lives in the SwiftUI view-model
        // (`treeVM.highlight` — sill's outline; `selection` stays the focus
        // fill, cursor ≠ selection). sill's `ThemedListView` binds ↑/↓/Return/
        // Esc/Space too, but the tree's list takes no focus
        // (`takesKeyboardFocus`), so only this monitor acts on them.
        //
        // facet-2 keyboard DnD (Theme A): Space lifts the cursor row (window
        // = move, header = whole-section chunk); while lifted every movement
        // key AIMS the drop target (sill draws the lift through the preview
        // seam), Return / second Space commits via the same `treeDrop` the
        // mouse gesture uses, Esc cancels the lift and stays in nav.
        switch e.keyCode {
        case 53:      // ESC backs out of a sub-mode but never leaves the
                      // tree: cancel an in-progress lift, otherwise stay in
                      // nav. (You leave nav by clicking another app or
                      // pressing Enter on a window — both resign key, and
                      // handlePanelKeyChange reverts the activation policy.)
                      panelHost.treeVM.cancelDrag()
                      return true
        case 36, 76:  if commitTreeLift() { return true }
                      activateTreeCursor();               return true
        case 125:     treeMove(1);                        return true
        case 126:     treeMove(-1);                       return true
        case 124:     treeJump(1);                        return true
        case 123:     treeJump(-1);                       return true
        case 48:      treeJump(shift ? -1 : 1);           return true
        case 49:      if commitTreeLift() { return true }   // second Space commits
                      panelHost.treeVM.liftCursor();      return true
        default:      break
        }
        switch e.charactersIgnoringModifiers?.lowercased() {
        case "n" where ctrl: treeMove(1);                 return true
        case "p" where ctrl: treeMove(-1);                return true
        case "j":            treeMove(1);                 return true
        case "k":            treeMove(-1);                return true
        case "l":            treeJump(1);                 return true
        case "h":            treeJump(-1);                return true
        case "m":            showTreeCursorMenu();             return true
        case "s":            enterSearch();              return true
        case "t" where config.desktopRenderMode(
            ordinal: currentMacDesktopOrdinal()).rendersSections:
                             enterTagManage();           return true
        default:             return false
        }
    }

    /// Cursor move / drag aim + the preview reconcile the old `setSel` used
    /// to fire (the thumbnail popover follows the keyboard cursor). The
    /// arrow RECLAIMS the preview from a resting pointer ("most recent input
    /// wins"): without the hover clear, a mouse parked over the list pinned
    /// the preview to its row while the cursor walked away (ledger, t-ak5e).
    private func treeMove(_ d: Int) {
        let vm = panelHost.treeVM
        vm.isKbDragging ? vm.aimDrag(d) : vm.moveCursor(d)
        treeHoverID = nil
        previewTargetChanged()
    }

    private func treeJump(_ d: Int) {
        let vm = panelHost.treeVM
        vm.isKbDragging ? vm.aimDrag(d) : vm.jumpSection(d)
        treeHoverID = nil
        previewTargetChanged()
    }

    /// facet-3: the ONE live-filter entry — the field's `onChange` (typing,
    /// an IME commit, the clear-×) funnels here. Re-projects the tree,
    /// re-lands the cursor on the first match (per keystroke), syncs the
    /// clear-×, and resizes the panel (dropped sections shrink it).
    ///
    /// A search that `exitActive` ends during an IME composition reports one more
    /// change: taking first responder away from the field commits the marked text,
    /// after the filter was cleared. Filtering here would then hide rows with no
    /// search band on screen to say why, and `activateTreeRow` could not find the
    /// clicked row.
    func setTreeQuery(_ q: String) {
        guard panelHost.isSearching else { return }
        panelHost.treeVM.setQuery(q)
        panelHost.treeVM.clearCursor()
        panelHost.treeVM.seedCursor()              // land on the first match
        panelHost.searchBar.trailingSymbol = q.isEmpty ? nil : "x-circle"
        panelHost.layout()
        previewTargetChanged()             // follow the re-landed cursor
    }

    /// Return/Space with a keyboard lift up: commit it through the shared
    /// drop route. False when nothing was lifted (the caller then activates).
    private func commitTreeLift() -> Bool {
        guard panelHost.treeVM.isKbDragging else { return false }
        if let (ctx, target) = panelHost.treeVM.commitDrag() {
            treeDrop(ctx, target)
        }
        return true
    }

    // MARK: - Tree row activation (t-tsxg Tasks 10/12)
    //
    // The ONE routing helper for acting on a tree row — a list click
    // (`PanelHost.onActivateRow`) and Enter (`activateTreeCursor`) both land
    // here. #66: drop key FIRST (`exitActive(restore: false)`), then act, so
    // a same-app focus isn't fought by facet being the active app.

    /// Enter on the cursor row — the keyboard twin of a row click.
    private func activateTreeCursor() {
        guard let id = panelHost.treeVM.activateCursor() else { return }
        activateTreeRow(id)
    }

    func activateTreeRow(_ id: TreeItemID) {
        // R12: the first click on a PASSIVE tree (keyboard nav off — after a
        // mac-desktop switch, or after acting dropped key via exitActive)
        // WAKES keyboard nav and parks the cursor on the clicked row instead
        // of acting; the second click (or Enter) acts. A deliberate two-step
        // recovery — a stray click on the visible-but-passive panel must not
        // yank the user to another workspace. This runs BEFORE the inert
        // guard: a holding-row click wakes too (only the ACT is inert), and
        // the guard-first order killed the wake outright (t-beqn).
        if !treeKbNav {
            enterActive()                          // seeds the cursor…
            panelHost.treeVM.parkCursor(on: id)    // …then park on the CLICKED row
            previewTargetChanged()
            return
        }
        // t-63h2: an isolate desktop's holding row is inert — checked BEFORE
        // `exitActive` so acting on it doesn't silently drop keyboard nav for
        // a no-op.
        guard !panelHost.treeVM.isHoldingRow(id) else { return }
        // Ends the search filter too, which re-projects the tree.
        exitActive(restore: false)
        guard let sec = panelHost.treeVM.renderedSections
            .first(where: { $0.id == id.sectionID }) else { return }
        // Next nav entry resumes on the acted-on row (t-beqn).
        panelHost.treeVM.rememberCursor(id)
        switch id {
        case .header:
            if let i = sec.sourceWorkspaceIndex {
                // Workspace header: claim the workspace's predicted focus AND
                // the active-workspace paint optimistically — an EMPTY
                // workspace has no row to fill, and its header going active
                // (the emphasis) was the old tree's only immediate feedback
                // (`optActiveWS`, t-beqn). `i` is 0-based;
                // `ActiveSection.workspace` is 1-based → +1.
                let pred = lastWorkspaces.first(where: { $0.index == i })?
                    .windows.predictedFocus()?.id
                panelHost.treeVM.setOptimistic(
                    pred.map { .window(section: sec.id, $0) }, activeWorkspace: i)
                activateSection(.workspace(i + 1), autoFocus: true)
            } else {
                // An isolate desktop's matched / holding header: nothing to
                // activate (`ActiveSection` is single-case since t-ec9s) —
                // focus the section's FIRST window, the unified §G helper.
                focusFirstWindow(inSectionID: sec.id)
            }
        case .window(_, let wid):
            // The row's REAL workspace (a matched-section row lives in its
            // real ws — the `realWS` resolution), else the section's source,
            // else the active ws.
            let activeIdx = lastWorkspaces.first(where: { $0.isActive })?.index
            let i = lastWorkspaces
                .first { $0.windows.contains { $0.id == wid } }?.index
                ?? sec.sourceWorkspaceIndex ?? activeIdx ?? 0
            guard let winModel = lastWorkspaces
                .first(where: { $0.index == i })?
                .windows.first(where: { $0.id == wid })
                ?? sec.windows.first(where: { $0.id == wid })
            else { return }
            let needSwitch = (i != activeIdx)
            // Claim the fill AND the target workspace's active paint (the old
            // `setOptimistic(windowID:workspaceIndex:)` carried both).
            panelHost.treeVM.setOptimistic(id, activeWorkspace: i)
            // A HIDDEN row (Cmd+H'd / minimized — hide-reclaim pulled its
            // tile slot) is restored on activation; a normal row just
            // focuses. Off main so the click never hitches (handleClick
            // parity).
            let hidden = winModel.isOnscreen == false
            cliQueue.async { [bk = backend] in
                if needSwitch {
                    bk.switchWorkspace(toIndex: i, autoFocus: false)
                }
                if hidden {
                    bk.revealWindow(wid)
                } else {
                    Task { @MainActor [weak self] in
                        self?.focusWindow(winModel, postSwitch: needSwitch)
                    }
                }
            }
        }
    }

    /// `m` in keyboard nav: the cursor row's context menu, anchored just past
    /// the panel's right edge, level with the row — `kbContextMenu` parity
    /// for the SwiftUI tree. Anchor: the live viewport rect (sill 7.0.0
    /// publishes rects for laid-out rows), falling back to the scroll-blind
    /// summed-`ListMetrics` offset when the row is culled out of the viewport.
    private func showTreeCursorMenu() {
        let vm = panelHost.treeVM
        guard let row = vm.cursorRow() else { return }
        // Anchor beside the panel, level with the row's TOP: the LIVE viewport
        // rect when the row is laid out, else the metric-summed fallback.
        let anchorY: CGFloat? = panelHost.rowScreenRect(row.id).map(\.maxY)
            ?? vm.rowTop(of: row.id).flatMap {
                panelHost.menuAnchorBesideTreeRow(contentOffset: $0).y
            }
        guard let y = anchorY else { return }
        showTreeRowMenu(row, at: NSPoint(x: panelHost.panel.frame.maxX + 8, y: y))
    }

    /// The row's context menu at a screen point — shared by the `m` key (which
    /// anchors beside the panel) and the host's right-click (which anchors at
    /// the event, `PanelHost.onRowRightClick`): window row → ops menu,
    /// workspace header → layout + rename, matched header → rename + edit
    /// match, holding header → none (t-63h2). The menus themselves are the
    /// `ViewContextMenu` builders grid and rail share, so all three views show
    /// the identical themed popup (③).
    func showTreeRowMenu(_ row: TreeRowSpec, at scr: NSPoint) {
        let vm = panelHost.treeVM
        let secs = vm.renderedSections
        // The menu's type-to-filter needs KEYS: on a passive panel (right-
        // click without keyboard nav — AppKit delivers those without focus)
        // not one keystroke reaches the popup, so the ⌕ box would be dead
        // chrome. Offer it only while the panel holds key; the passive menu
        // keeps mouse picking (and j/k row-walk stays a filterable-off
        // affordance).
        let filterable = panelHost.panel.isKeyWindow
        let palette = treePaletteBox.pal
        switch row.id {
        case .header(let sectionID):
            // Resolve the SECTION from the stable id, never from the emitted
            // ordinal: under a search filter the ordinal indexes the filtered
            // list (S2). The §D caption's index is the section's UNFILTERED
            // position — `--focus index:N`'s address space — in BOTH render
            // modes (t-67hz ④: the degrade caption used to read a stale list).
            guard let sec = secs.first(where: { $0.id == sectionID }),
                  let index = vm.captionIndex(ofSection: sec.id) else { return }
            let caption = sectionDisplayLabel(index: index, label: sec.label)
            // `scr` = the header's screen point, so an editor opens at the
            // clicked header's height.
            if let ws = sec.sourceWorkspaceIndex {
                ViewContextMenu.showLayout(
                    at: scr, in: panelHost.panel, backend: backend, workspaceIndex: ws,
                    workspaces: lastWorkspaces, header: caption,
                    palette: palette, filterable: filterable,
                    onRename: { [weak self] in
                        self?.beginSectionRename(sec, caption: caption, at: scr)
                    })
            } else if sec.sectionType == .matched {
                // No layout picker: an isolate desktop's `layout` is a key on
                // the `[desktop.N]` TABLE, not on a section, so the matched
                // section has no layout of its own to pick.
                ViewContextMenu.showSectionRenameMenu(
                    at: scr, in: panelHost.panel, header: caption,
                    palette: palette, filterable: filterable,
                    onRename: { [weak self] in
                        self?.beginSectionRename(sec, caption: caption, at: scr)
                    },
                    // t-0020: live-tune the isolate desktop's filter — the GUI
                    // twin of `facet section --match`.
                    onEditMatch: { [weak self] in
                        self?.beginSectionMatchEdit(sec, caption: caption, at: scr)
                    })
            }
            // Holding header: deliberately no menu (t-63h2). It is synthesized
            // by subtraction from the `match`, so it has no label to rename and
            // no layout of its own; the CLI carries the loud reject.
        case .window(let sectionID, let wid):
            guard case .window(let pid) = row.kind else { return }
            let i = lastWorkspaces
                .first { $0.windows.contains { $0.id == wid } }?.index
                ?? secs.first(where: { $0.id == sectionID })?.sourceWorkspaceIndex
                ?? lastWorkspaces.first(where: { $0.isActive })?.index ?? 0
            // Per-window tag editing (R10): the "Tag…" item opens the tag
            // checklist panel. Section model only.
            let onEditTags: ((Int, WindowID, String, NSPoint) -> Void)? =
                treeRenderIsSectionMode
                ? { [weak self] pid, id, title, anchor in
                      self?.openTagEditor(pid: pid, windowID: id,
                                          title: title, at: anchor)
                  }
                : nil
            ViewContextMenu.showWindow(
                at: scr, in: panelHost.panel, backend: backend, workspaceIndex: i,
                workspaces: lastWorkspaces, pid: pid, windowID: wid,
                title: row.secondary ?? row.primary,
                palette: palette, filterable: filterable,
                onEditTags: onEditTags
            ) { [weak self] ops, w in
                self?.runWindowOps(ops, on: w)
            }
        }
    }

    // MARK: - Tree DnD commits (facet-2)

    /// The ONE drop route: the sill mouse drag gesture (`PanelHost.onDropRow`)
    /// and the host-driven keyboard lift (`handleKbKey` → `treeVM.commitDrag`)
    /// both land here. Maps the `resolveTreeDrop` verdict onto facet's commits
    /// — applyMove for a window row (section model), the background
    /// `moveWindow` for a window row in the by-workspace degrade,
    /// reorderSection for a section chunk, and the whole-workspace swap for a
    /// degrade header drag. The same resolver backs sill's
    /// `dropTargetValidator` (`treeDropIsValid`), so a placement refused here
    /// never drew an affordance.
    func treeDrop(_ ctx: ListCore.DragContext<TreeItemID>,
                  _ target: ListCore.DropTarget<TreeItemID>) {
        let secs = panelHost.treeVM.renderedSections
        // ONE rule set for the commit and the pre-validation seam — see
        // `resolveTreeDrop`. A placement this rejects never drew an affordance
        // and never joined the keyboard aim, so reaching here with nil means
        // a stale target (a refresh landed mid-drag): drop it silently.
        guard let resolution = resolveTreeDrop(
            ctx, target, sections: secs,
            sectionMode: treeRenderIsSectionMode,
            isolateDesktop: treeRenderIsIsolateDesktop) else { return }
        switch resolution {
        case .chunk(let boundary):
            guard case .header(let sid) = ctx.sourceID else { return }
            // The boundary is measured against the RENDERED list; a search
            // filter drops zero-match sections from it, while `reorderSection`
            // mutates the UNFILTERED display list — translate first, or the
            // commit lands the chunk against the wrong neighbour and the
            // session order keeps the error (t-65nf T1). Chunk reorder is a
            // section-mode gesture, so `lastSections` is the full list.
            reorderSection(move: sid, toBoundary: SectionOrder.translateBoundary(
                boundary, rendered: secs.map(\.id),
                all: lastSections.map(\.id)))
        case .window(let wid, let g, let t):
            if treeRenderIsSectionMode {
                applyMove(windowID: wid, fromSectionID: secs[g].id,
                          toSectionID: secs[t].id,
                          destSourceWorkspaceIndex: secs[t].sourceWorkspaceIndex)
            } else {
                // Degrade: a background "file it there" move — no switch, no
                // focus-follow (M9-1 parity with the retired AppKit drop).
                guard let ws = secs[t].sourceWorkspaceIndex else { return }
                cliQueue.async { [bk = backend] in
                    bk.moveWindow(wid, toWorkspaceIndex: ws)
                }
                scheduleReconcile(after: 0.05)
            }
        case .swap(let from, let to):
            // Degrade header drag / kb header lift: TRADE the two
            // workspaces' contents (t-fp94 rated losing this gesture a
            // feature loss).
            guard let s = secs[from].sourceWorkspaceIndex,
                  let t = secs[to].sourceWorkspaceIndex else { return }
            performSwap(sourceWS: s, targetWS: t)
        }
    }

    /// Swap the entire window membership of two workspaces. The WS indices
    /// never change (hotkey mapping preserved) — only the windows inside
    /// trade places. IDs are captured up-front so the two halves don't
    /// interfere mid-flight; N+M `moveWindow` calls run on the serial backend
    /// queue, then a reconcile reflects the result. Active WS / focus are
    /// intentionally left unchanged.
    func performSwap(sourceWS: Int, targetWS: Int) {
        guard sourceWS != targetWS else { return }
        let srcIDs = lastWorkspaces.first { $0.index == sourceWS }?
            .windows.map(\.id) ?? []
        let dstIDs = lastWorkspaces.first { $0.index == targetWS }?
            .windows.map(\.id) ?? []
        guard !(srcIDs.isEmpty && dstIDs.isEmpty) else { return }
        cliQueue.async { [bk = backend] in
            for id in srcIDs { bk.moveWindow(id, toWorkspaceIndex: targetWS) }
            for id in dstIDs { bk.moveWindow(id, toWorkspaceIndex: sourceWS) }
        }
        scheduleReconcile(after: 0.05)
    }

    /// sill's `dropTargetValidator` seam: the SAME resolver, so a placement the
    /// commit would refuse draws no affordance and joins no keyboard aim. Also
    /// caches the pointer drag's source for `treeDropBand` (the band callback
    /// receives only the target).
    func treeDropIsValid(_ ctx: ListCore.DragContext<TreeItemID>,
                         _ target: ListCore.DropTarget<TreeItemID>) -> Bool {
        treePointerDragSource = ctx.sourceID
        return resolveTreeDrop(ctx, target,
                               sections: panelHost.treeVM.renderedSections,
                               sectionMode: treeRenderIsSectionMode,
                               isolateDesktop: treeRenderIsIsolateDesktop) != nil
    }

    /// sill's `dropBand` seam: a drop whose commit is section-granular
    /// (window move / workspace swap) paints its destination SECTION as an
    /// area; a chunk reorder returns [] and keeps the insertion line. The
    /// source is the kb lift when one is up, else the cached pointer source.
    func treeDropBand(_ target: ListCore.DropTarget<TreeItemID>) -> [TreeItemID] {
        let vm = panelHost.treeVM
        guard let source = vm.kbDragSource ?? treePointerDragSource else { return [] }
        let ctx = ListCore.DragContext(sourceID: source, memberIDs: [source])
        guard let res = resolveTreeDrop(ctx, target,
                                        sections: vm.renderedSections,
                                        sectionMode: treeRenderIsSectionMode,
                                        isolateDesktop: treeRenderIsIsolateDesktop)
        else { return [] }
        switch res {
        case .chunk:
            return []
        case .window(_, _, let t), .swap(_, let t):
            return vm.sectionMemberIDs(ordinal: t)
        }
    }


    private func enterSearch() {
        panelHost.isSearching = true
        panelHost.searchBar.stringValue = ""          // silent — no onChange echo
        panelHost.searchBar.trailingSymbol = nil      // clear-× waits for text
        panelHost.treeVM.setQuery("")
        panelHost.layout()
        _ = panelHost.searchBar.focus()               // IME input goes to the field
    }

    /// ESC out of search back to normal nav WITHOUT leaving the tree:
    /// end the filter and drop the field's first responder, but keep the
    /// panel key so keyboard nav continues. ESC never exits the tree — you leave
    /// by clicking another app or pressing Enter on a window, which resign
    /// key and let `handlePanelKeyChange` revert the activation policy.
    private func leaveSearchKeepingNav() {
        panelHost.isSearching = false
        panelHost.treeVM.setQuery("")                 // un-filter the tree
        panelHost.panel.makeFirstResponder(nil)
        panelHost.layout()
    }

    /// Open search from the "Desktop N" right-click menu when facet is
    /// passive. The `s`-key path (`handleKbKey` → `enterSearch`) assumes
    /// facet is already key — the local keyDown monitor only fires when
    /// facet is active — so a menu pick must self-activate first, then open
    /// search. No window is focused here, so this neither trips #66 nor
    /// steals focus unprompted. ESC backs search out to normal nav (it no
    /// longer leaves the tree); you leave by clicking another app or
    /// activating a window, which reverts the activation policy via
    /// `handlePanelKeyChange`.
    func enterSearchFromMenu() {
        if !treeKbNav { enterActive() }
        enterSearch()
    }

    /// Build + show the panel-level ("Desktop N") right-click menu — the
    /// third context-menu surface (panel ▸ workspace ▸ window). Search is
    /// always offered. Each entry self-activates facet via its callback.
    func showDesktopMenu(at scr: NSPoint) {
        log.debug("desktopMenu at (\(Int(scr.x)),\(Int(scr.y)))")
        ViewContextMenu.showDesktop(
            at: scr,
            in: panelHost.panel,
            palette: treePaletteBox.pal,
            ordinal: panelHost.chrome.ordinal,
            onSearch: { [weak self] in self?.enterSearchFromMenu() })
    }

    /// R10: open the per-window tag checklist for `windowID`
    /// (the ops-menu "Tag…" item). Everything the panel needs is derived from
    /// the live snapshot on main — `allTags` is the union of every window's
    /// tags (the implicit vocabulary; no backend call), `checkedTags` is this
    /// window's own tags, and the header reads the window's app name. Toggling
    /// maps to `backend.addTag` / `removeTag`; "+ Create" auto-vivifies via
    /// addTag. The panel is a key-taking `EditPopover` shell (IME): the tree is
    /// already in keyboard nav when shown (so we don't flip the activation
    /// policy — `presentEditor` sees the tree in keyboard nav), and `finishEditor`
    /// re-keys the tree on close. The `handlePanelKeyChange` guard keeps the
    /// tree's keyboard nav alive while the panel holds key.
    func openTagEditor(pid: Int, windowID id: WindowID, title: String, at anchor: CGPoint) {
        guard config.desktopRenderMode(
                  ordinal: currentMacDesktopOrdinal()).rendersSections,
              let (win, _) = findRenderedWindow(id) else { return }
        // The implicit tag vocabulary = the union of every rendered window's
        // tags. `Window.tags` is already in the snapshot, so this is a pure
        // main-side read (no backend round-trip).
        var all = Set<String>()
        for ws in lastWorkspaces { for w in ws.windows { all.formUnion(w.tags) } }
        all.formUnion(config.effectiveDefinedTags)   // t-hdxb B5: config vocabulary
        let bk = backend
        presentEditor { onClose in TagEditPanel.shared.show(
            at: anchor,
            appName: win.appName,
            title: title,
            pid: pid,
            allTags: all.sorted(),
            checkedTags: Set(win.tags),
            palette: treePaletteBox.pal,
            onToggle: { [weak self] name, on in
                cliQueue.async {
                    if on { _ = bk.addTag(name, toWindow: id) }
                    else  { _ = bk.removeTag(name, fromWindow: id) }
                }
                self?.scheduleReconcile(after: 0.05)
                self?.markConfigDirty()   // t-hdxb: persist the tag vocabulary
            },
            onCreate: { [weak self] name in
                // addTag(_:toWindow:) auto-vivifies, so create == add.
                cliQueue.async { _ = bk.addTag(name, toWindow: id) }
                self?.scheduleReconcile(after: 0.05)
                self?.markConfigDirty()   // t-hdxb: persist the tag vocabulary
            },
            onClose: onClose
        ) }
    }

    /// Tag-manage mode (`t`, R11/C1): open the tag-VOCABULARY editor — rename /
    /// delete a tag across ALL windows, not tied to one. The tag list is the
    /// union of every snapshot window's tags (same main-side derivation as
    /// `openTagEditor`); rename / delete map to `backend.renameTag` /
    /// `removeTag` (the global verbs). Anchored beside the tree panel (it's a
    /// tree-panel-level mode, the `s` twin — vocabulary-wide, not row-specific).
    /// Opens in the shared editor slot (`presentEditor`), like `openTagEditor`.
    func enterTagManage() {
        guard config.desktopRenderMode(
            ordinal: currentMacDesktopOrdinal()).rendersSections
        else { return }
        var all = Set<String>()
        for ws in lastWorkspaces { for w in ws.windows { all.formUnion(w.tags) } }
        all.formUnion(config.effectiveDefinedTags)   // t-hdxb B5: config vocabulary
        let bk = backend
        let f = panelHost.panel.frame
        presentEditor { onClose in TagEditPanel.shared.showManage(
            at: NSPoint(x: f.maxX + 8, y: f.maxY),
            allTags: all.sorted(),
            palette: treePaletteBox.pal,
            onRename: { [weak self] old, new in
                cliQueue.async { _ = bk.renameTag(old, to: new) }
                self?.scheduleReconcile(after: 0.05)
                self?.markConfigDirty()   // t-hdxb: persist the tag vocabulary
            },
            onDelete: { [weak self] name in
                cliQueue.async { _ = bk.removeTag(name) }
                self?.scheduleReconcile(after: 0.05)
                self?.markConfigDirty()   // t-hdxb: persist the tag vocabulary
            },
            onClose: onClose
        ) }
    }

    /// Section rename (§E): the user picked a header menu's `SECTION ▸ Rename`
    /// row (a workspace header, or an isolate desktop's matched header). `sec`
    /// is the section the menu was opened on, resolved from its stable id, and
    /// `caption` the menu's own §D header — so the editor's caption can never
    /// disagree with the menu it came from. Opens in the shared editor slot
    /// (`presentEditor`), like `enterTagManage` (the panel is keyable).
    ///
    /// The inline editor is long-lived (the user types), so `lastSections` /
    /// the workspace list can reorder — or be swapped wholesale by a mac-desktop
    /// change — between open and commit. Routing the commit by a positional
    /// index would then rename a SHIFTED slot (review E2 LOW/MEDIUM). Instead
    /// capture the stable identity (section `sec.id` / the degrade workspace's
    /// `Workspace.index`) plus the current mac-desktop ordinal, and have the
    /// id-keyed `renameSection` overloads re-resolve to the live position at
    /// commit (mirrors the isolate desktop-layout path; identity = id, campaign rule).
    func beginSectionRename(_ sec: ProjectedSection, caption: String, at anchor: CGPoint) {
        let capturedOrdinal = currentMacDesktopOrdinal()
        let commit: (String) -> Void
        if !lastSections.isEmpty {
            // Section model: workspace / matched rename by the same stable-id
            // path — `renameSection(sectionID:…)` routes by kind (workspace →
            // catalog; matched → the `[desktop.N] label` override).
            let secID = sec.id
            commit = { [weak self] newLabel in
                self?.renameSection(sectionID: secID,
                                    capturedOrdinal: capturedOrdinal, to: newLabel)
            }
        } else if let wsIndex = sec.sourceWorkspaceIndex {
            // Degrade: the section IS a workspace; commit by its stable
            // 0-based `Workspace.index`.
            commit = { [weak self] newLabel in
                self?.renameSection(workspaceIndex: wsIndex,
                                    capturedOrdinal: capturedOrdinal, to: newLabel)
            }
        } else {
            return
        }

        // Anchor the editor at the clicked header's height (`anchor.y`), to the
        // RIGHT of the tree (`f.maxX + 8`) — not pinned to the tree top — so it
        // lines up with the section being renamed.
        let f = panelHost.panel.frame
        presentEditor { onClose in SectionRenamePanel.shared.show(
            at: NSPoint(x: f.maxX + 8, y: anchor.y),
            header: caption,
            initialText: sec.label,
            palette: treePaletteBox.pal,
            onCommit: commit,
            onClose: onClose) }
    }

    /// t-0020: the GUI twin of `facet section --match` — the user picked a MATCHED
    /// header's `SECTION ▸ Edit match` row. Opens the SAME inline editor as
    /// `beginSectionRename`, but pre-filled with the isolate desktop's CURRENT
    /// effective predicate and wired for live filter-tuning:
    ///   • ISOLATE-ONLY — only an isolate desktop's matched header offers the
    ///     row; guard anyway.
    ///   • PREFILL = the session override if set, else the desktop's config
    ///     `match`.
    ///   • COMMIT routes by the STABLE `sec.id` (the editor is long-lived; the
    ///     section can reorder / a mac-desktop swap can intervene) →
    ///     `setSectionMatch(sectionID:…)` re-resolves to the live position.
    ///   • VALIDATE (Option B) keeps the panel open on a malformed predicate so
    ///     a typo never closes the editor or clobbers the working match (an empty
    ///     predicate is the always-allowed revert gesture).
    func beginSectionMatchEdit(_ sec: ProjectedSection, caption: String, at anchor: CGPoint) {
        guard sec.sectionType == .matched else { return }
        let secID = sec.id
        let capturedOrdinal = currentMacDesktopOrdinal()

        // Prefill = the CURRENT effective predicate: the session override if set,
        // else the desktop's config `match`. A transient nil ordinal prefills
        // empty.
        // The CONFIG match doubles as the picker's revert floor (uncheck-all
        // drops the override → this is what takes over, so the panel re-syncs
        // its display to it).
        let configMatch: String = {
            guard let ordinal = capturedOrdinal else { return "" }
            return config.desktopIsolate(ordinal: ordinal)?.match ?? ""
        }()
        let prefill: String = {
            guard let ordinal = capturedOrdinal else { return "" }
            // A matched section only ever comes from an ISOLATE DESKTOP now (t-ec9s),
            // which carries its `match` on the `[desktop.N]` table. The effective
            // predicate is the single ordinal-keyed session override (D6) over
            // the config `match` off `desktopIsolate`.
            guard !configMatch.isEmpty else { return "" }
            return isolateMatchOverride[ordinal] ?? configMatch
        }()

        let commit: (String) -> Void = { [weak self] newPredicate in
            self?.setSectionMatch(sectionID: secID,
                                  capturedOrdinal: capturedOrdinal, to: newPredicate)
        }
        // Option B: classify live + on commit (shares the pure
        // `classifyMatchPredicate` the projection acts on). Malformed syntax →
        // `.error` (red, blocks commit); an unknown FIELD / an unresolvable
        // filter ALIAS (t-5312) → `.warn` (tertiary, non-blocking in the LIVE
        // feedback — the commit path `setSectionMatch` still loud-rejects the
        // alias verdicts, same as the CLI); empty / all-known → `.ok`.
        let aliases = config.filterAliasConfigs
        let validate: (String) -> SectionEditValidation = { text in
            switch classifyMatchPredicate(text, aliases: aliases) {
            case .ok:
                return .ok
            case .unknownField(let fields):
                return .warn("unknown field: \(fields.joined(separator: ", ")) "
                    + "— matches nothing")
            case .undefinedAlias(let names):
                return .warn("undefined filter alias: "
                    + names.map { "@\($0)" }.joined(separator: ", ")
                    + " — matches nothing")
            case .aliasCycle(let chains):
                return .warn("filter alias cycle: " + chains.joined(separator: "; "))
            case .malformed(let error):
                return .error(error.message)
            }
        }

        let f = panelHost.panel.frame
        presentEditor { onClose in SectionRenamePanel.shared.show(
            at: NSPoint(x: f.maxX + 8, y: anchor.y),
            header: caption,
            initialText: prefill,
            palette: treePaletteBox.pal,
            onCommit: commit,
            onClose: onClose,
            validate: validate,
            // t-kywh: the filter-alias picker — every defined `[alias]` name
            // as a checkbox row toggling a top-level OR term, applied live
            // (CLI-first: the notation is the canon, the picker just types
            // it). Match-edit only; the rename panel above passes nothing.
            aliases: aliases.keys.sorted(),
            configMatch: configMatch) }
    }

    /// Open an editor in the one slot the tag editor and the section editor
    /// share (t-67hz ⑩): whichever is open closes first, so the two never
    /// stand together. `show` presents the editor with the close callback it
    /// must fire. A keyable editor needs facet regular + active to take key:
    /// when the slot was empty and the tree was passive, flip that here; when
    /// the tree was in keyboard nav, facet already is, and the close re-keys
    /// the tree instead. A replacing editor keeps the activation the replaced
    /// one set — the replaced editor's close is stale (`EditorSlot`), so it
    /// cannot undo it under the new one.
    private func presentEditor(_ show: (_ onClose: @escaping (_ leavingFacet: Bool) -> Void) -> Void) {
        let (generation, plan) = editorSlot.open(treeKbNav: treeKbNav)
        switch plan {
        case .handover:
            TagEditPanel.shared.close()
            SectionRenamePanel.shared.close()
        case .fresh(let selfActivate):
            if selfActivate {
                prevApp = NSWorkspace.shared.frontmostApplication
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        // Shut the tree's key gate (`makeKey` opens it): an editor closed behind another
        // app would hand the tree key, and with it the keys typed into that app.
        panelHost.panel.keyMode = .never
        show { [weak self] in self?.finishEditor(generation: generation, leavingFacet: $0) }
    }

    /// Called once on EVERY editor close path (Esc / outside-click / commit /
    /// the tree hiding). Undoes exactly what `presentEditor` did for the slot:
    /// if it flipped to `.regular`, revert to `.accessory` and hand focus back
    /// to the previous app; otherwise re-key the tree panel so keyboard nav
    /// resumes (the tree resigned key when the editor took it, but the
    /// `handlePanelKeyChange` guard kept keyboard nav alive). A stale close (an
    /// editor replaced by another) does nothing.
    ///
    /// With the user in another app, or on the way there (`leavingFacet`), neither
    /// happens, and the tree goes passive (`goPassive`). The app that was in front
    /// before the editor stays where it is: activating it would take the user away from
    /// the one just clicked.
    ///
    /// macOS activates a clicked app when the button comes UP, and the editor closes
    /// when it goes down. In between, `NSApp` and `NSRunningApplication` both say that
    /// facet is active, so only the click tells that the user is leaving. And facet must
    /// not go `.accessory` yet: macOS then activates the app that was in front before
    /// facet, and the click no longer activates its own (VMs of macOS 27.3 and 26.5,
    /// 2026-12-31). `NSApplication.didResignActiveNotification` calls `goPassive` then.
    func finishEditor(generation: Int, leavingFacet: Bool) {
        let staysInFacet = !leavingFacet && NSRunningApplication.current.isActive
        switch editorSlot.close(generation: generation, staysInFacet: staysInFacet) {
        case .revertActivation?:
            NSApp.setActivationPolicy(.accessory)
            if let p = prevApp { p.activate() }
            prevApp = nil
        case .rekeyTree?:
            panelHost.makeKey()
        case .yield?:
            if !NSApp.isActive { goPassive() }
        case nil:
            break
        }
    }

    /// The user is in another app: end keyboard nav and turn facet back into an
    /// `.accessory` app. A menu opened by a `.regular` app does not show while the app
    /// is inactive. An open editor keeps facet as it is, for it comes back with facet
    /// (`hidesOnDeactivate`).
    func goPassive() {
        guard !editorSlot.isOpen else { return }
        handlePanelKeyChange(isKey: false)
        if NSApp.activationPolicy() == .regular { NSApp.setActivationPolicy(.accessory) }
        prevApp = nil
    }
}
