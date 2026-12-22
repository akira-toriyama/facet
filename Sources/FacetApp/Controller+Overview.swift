// Wiring shared by the two overview surfaces — the full-screen grid
// (`Controller+Grid`) and the workspace rail (`Controller+Rail`): the
// pointer monitor, the cold-start fetch, the move / swap backend round-trips
// and the thumbnail capture feeds. Both
// surfaces are SwiftUI VMs now, so what remains here is exactly the part
// with no per-surface shape. Same-module extension — stored state lives
// on the primary `Controller` declaration.

import AppKit
import FacetCore
import FacetAccessibility
import FacetView

/// Which overview surface a shared helper is serving. Grid and rail are
/// mutually exclusive, but each keeps its own overlay, view model and menus.
enum OverviewSurface {
    case grid, rail
}

extension Controller {

    // MARK: - Pointer monitor (one body for both surfaces)

    /// Install the overview's mouse monitor: `pointerBusy` across any press in
    /// the overlay, and the right-click catch for the shared context menus
    /// SwiftUI cannot raise. What each event does is the pure
    /// `overviewPointerAction`; this only carries it out. One body for the
    /// grid and the rail, because the release-before-the-menu-guard order once
    /// reached the rail only and the grid latched (t-67hz ①).
    func installOverviewMouseMonitor(_ surface: OverviewSurface) -> Any? {
        NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown]
        ) { [weak self] e in
            guard let self, let parts = self.overviewPointerParts(surface),
                  e.window === parts.panel else { return e }
            let event: OverviewPointerEvent
            switch e.type {
            case .leftMouseDown: event = .leftDown
            case .leftMouseUp:   event = .leftUp
            case .rightMouseDown: event = .rightDown
            default: return e
            }
            switch overviewPointerAction(for: event,
                                         menuOpen: PopupMenu.shared.isOpen) {
            case .press:
                parts.vm.pointerBusy = true
            case .release:
                // After SwiftUI finishes this turn's gesture handling, so the
                // flush can't reshuffle cells under the drop; re-read the
                // surface, since the overlay may have closed in between.
                DispatchQueue.main.async { [weak self] in
                    guard let vm = self?.overviewPointerParts(surface)?.vm
                    else { return }
                    vm.pointerDragEndFallback()
                    vm.pointerBusy = false
                }
                NSCursor.arrow.set()      // a drag left it a closed hand
            case .contextMenu:
                switch surface {
                case .grid: self.gridRightClick(e)
                case .rail: self.railRightClick(e)
                }
                return nil
            case .pass:
                break
            }
            return e
        }
    }

    /// The live view model and overlay of `surface`, nil once it has closed.
    private func overviewPointerParts(_ surface: OverviewSurface)
        -> (vm: any OverviewPointerModel, panel: NSWindow)? {
        switch surface {
        case .grid:
            guard let vm = gridVM, let panel = gridOverlay else { return nil }
            return (vm, panel)
        case .rail:
            guard let vm = railVM, let panel = railOverlay else { return nil }
            return (vm, panel)
        }
    }

    // MARK: - Cold start (no snapshot yet)

    /// A summon that lands before the first snapshot (right after launch)
    /// fetches one off-main, runs it through `apply` and re-enters through
    /// `reenter`. Returns true when the caller must stop and wait for that.
    ///
    /// The snapshot goes through `apply`, the one reconcile path, so the
    /// section projection (`lastSections`), the query files and the thumbnail
    /// warm-up see it like any other. Setting `lastWorkspaces` directly, as the
    /// grid and the rail each used to, showed the first overview with no
    /// sections and left `facet query` at the launch state (t-67hz ⑨). An empty
    /// fetch (an unmanaged mac desktop under opt-in config) does not re-enter,
    /// so the summon can't spin.
    func overviewNeedsColdStart(reenter: @escaping @MainActor @Sendable () -> Void) -> Bool {
        guard lastWorkspaces.isEmpty else { return false }
        log.debug("overview cold start: no snapshot yet, fetching one")
        let bk = backend
        cliQueue.async {
            let wss = bk.workspaces()
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    log.debug("overview cold start: applying \(wss.count) workspaces")
                    self.apply(wss)
                    if !wss.isEmpty { reenter() }
                }
            }
        }
        return true
    }

    // MARK: - Move / swap commits (backend round-trip)

    /// Move `id` to `dst` off-main, re-query, apply, then refresh the
    /// affected cells' thumbnails. Shared by the grid's drop and the
    /// rail's window-drag (`onMoveWindow`).
    func overviewMoveWindow(_ id: WindowID, from src: Int, to dst: Int) {
        guard src != dst else { return }
        let bk = backend
        cliQueue.async { [weak self] in
            bk.moveWindow(id, toWorkspaceIndex: dst)
            let wss = bk.workspaces()
            let titles = AXTitles.resolve(wss)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.apply(wss, titles)
                    self?.refreshOverviewThumbnails(forWSIndices: [src, dst], in: wss)
                }
            }
        }
    }

    /// Trade the contents of `src` ↔ `dst`: fire N+M `moveWindow` calls
    /// (srcIDs → dst, then dstIDs → src) off-main, then a single apply.
    /// The WM's workspace index is never touched, so each cell's grid
    /// position (= the user's bound hotkey) stays put — only windows
    /// move. Shared by the grid + rail `onSwap`.
    func overviewSwap(from src: Int, to dst: Int,
                      srcIDs: [WindowID], dstIDs: [WindowID]) {
        guard src != dst else { return }
        let bk = backend
        cliQueue.async { [weak self] in
            for id in srcIDs { bk.moveWindow(id, toWorkspaceIndex: dst) }
            for id in dstIDs { bk.moveWindow(id, toWorkspaceIndex: src) }
            let wss = bk.workspaces()
            let titles = AXTitles.resolve(wss)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.apply(wss, titles)
                    self?.refreshOverviewThumbnails(forWSIndices: [src, dst], in: wss)
                }
            }
        }
    }

    /// Snapshot-on-show capture kick-off: request every window in every
    /// workspace once. Cells paint app icons / placeholders first and
    /// swap to real thumbnails as captures land. Feeds whichever
    /// overview is on screen (the other ref is `nil` → skipped); grid
    /// and rail are mutually exclusive, so this matches feeding the one
    /// shown — same shape as `pushFreshThumbnails`.
    func startOverviewCaptures() {
        let wp = winPreview
        for ws in lastWorkspaces {
            for win in ws.windows {
                captureAndPushToOverview(win.id, wp)
            }
        }
    }

    /// Force a re-capture for every window in the listed workspace
    /// indices and feed the fresh images into whichever overview is up.
    /// Called after a DnD / swap so the cached thumbnails (stale crop /
    /// size after a BSP / stack reflow) refresh instead of waiting for
    /// the 5 s TTL. Pre-invalidates so a refresh tick firing before the
    /// 50 ms delay can't paint the stale cache. 50 ms is the empirical
    /// floor where the WM's reflow has committed but the drop still
    /// feels "right after"; under 30 ms grabs the pre-move frame on BSP.
    func refreshOverviewThumbnails(forWSIndices indices: [Int],
                                   in wss: [Workspace]) {
        guard gridVM != nil || railVM != nil else { return }
        let wp = winPreview
        let want = Set(indices)
        let ids: [WindowID] = wss
            .filter { want.contains($0.index) }
            .flatMap { $0.windows.map(\.id) }
        for id in ids { wp.invalidate(id) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            for id in ids { self.captureAndPushToOverview(id, wp) }
        }
    }
}
