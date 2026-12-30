// Panel scaffolding for the tree view. Owns the panel (sill's window shell,
// `ShellPanel`), the hosting view of its SwiftUI content (`TreePanelView`:
// backdrop, "Desktop N" band, list, border) and the search field above it.
// Provides show / hide / move / resize / persist + the single-source-of-truth
// `layout()` — every geometry change inside the panel funnels through it. Auto
// height is summed from the tree's `ListMetrics` (see `autoContentHeight`),
// since the greedy SwiftUI ScrollView never self-reports a fitting size.
//
// Resize is delegated to AppKit via `.resizable` in the styleMask;
// drag from any edge / corner of the panel chrome triggers an OS
// resize, which we mirror into our persisted geometry via
// `windowDidResize`. No custom grip view — sandbox A/B testing
// (sandbox/panel-resize-tester) showed the OS path is reliable on
// .borderless + .nonactivatingPanel once .resizable is set.
//
// Knows nothing about backends, AX, refresh ticks, or the
// distributed-notification IPC. Those live one layer up in
// `Controller`.

import AppKit
import SwiftUI
import FacetCore
import FacetView
import FacetViewTree
import ListCore            // DragContext/DropTarget (the tree drop seam)
import ThemeKit            // ThemedTextField (the search field, facet-3) · the window shell
import ThemeKitUI          // OverlayShell + LinePetsView — the line-pets overlay

@MainActor
final class PanelHost: NSObject {

    /// sill's window shell (t-yv9m; was facet's own `KeyablePanel`). Its
    /// `keyMode` is the key gate: `.never` while passive, `.onDemand` in
    /// keyboard navigation — see `makeKey` / `resignKey`.
    let panel: ShellPanel
    /// The panel's content: the SwiftUI view, with the search field on top of it.
    private let content = NSView()
    private let contentHost: NSHostingView<TreePanelView>
    /// What the panel shows around the list: the band's ordinal, the search
    /// band's space, the loading ghost and the `[border]`. The Controller writes
    /// the ordinal and the border.
    let chrome = TreePanelModel()
    /// facet-3: the type-to-filter field is sill's AppKit `ThemedTextField`
    /// (the floor-1 edit core — IME marked-text detection + key-seam
    /// suppression built in), replacing the hand-drawn `SearchBar`. The
    /// AppKit widget (not the `ThemedTextFieldView` bridge) because the
    /// host's key monitor needs the live handles the bridge can't expose —
    /// `isComposing` (the monitor's IME gate), `focus()`, silent
    /// `stringValue` — and the band lives inside this AppKit chrome anyway.
    let searchBar: ThemedTextField
    /// The `@Observable` box the SwiftUI tree binds to. Controller feeds it via
    /// `apply(sections:)`; `applyTheme()` repoints its `palette` every tick.
    let treeVM: TreeViewModel
    /// The type-to-filter band is open (the `s` sub-mode). Every `layout()`
    /// reads it — the band's height and the field's visibility; the
    /// Controller flips it (entering / leaving search, leaving keyboard nav)
    /// and then lays the panel out.
    var isSearching: Bool {
        get { chrome.isSearching }
        set { chrome.isSearching = newValue }
    }
    /// Double-click on the "Desktop N" band → reset the panel to its `[tree]`
    /// config geometry. Wired by the Controller (PanelHost has no config).
    var onResetGeometry: (() -> Void)?
    /// Right-click on the "Desktop N" band (point in SCREEN coords) → the
    /// panel-level context menu, the third right-click surface alongside the
    /// workspace-header and window-row menus. The Controller builds it.
    var onDesktopMenu: ((NSPoint) -> Void)?
    /// Row-activation / header-collapse / hover hooks the Controller wires (like
    /// `onKeyChanged`). `TreeContentView`'s callbacks forward here. Real #66
    /// activation lands in Task 12; keyboard nav in Task 10.
    var onActivateRow: ((TreeItemID) -> Void)?
    var onToggleSectionRow: ((TreeItemID) -> Void)?
    var onHoverRow: ((TreeItemID?) -> Void)?
    var onDropRow: ((ListCore.DragContext<TreeItemID>,
                     ListCore.DropTarget<TreeItemID>) -> Void)?
    /// Pre-validation for the SAME placements `onDropRow` commits (sill's
    /// `dropTargetValidator`): rejected ⇒ no affordance, no keyboard aim, no drop.
    var dropIsValidRow: ((ListCore.DragContext<TreeItemID>,
                          ListCore.DropTarget<TreeItemID>) -> Bool)?
    /// Lift veto (sill's `dragSourceValidator`): a holding row never becomes
    /// a drag source — no ghost, no dim — while its click / hover stay alive.
    var dragSourceIsValidRow: ((TreeItemID) -> Bool)?
    /// The rows a resolved drop affects (sill's `dropBand`): the destination
    /// section as an AREA for the section-granular commits; `[]` ⇒ line/ring.
    var dropBandRow: ((ListCore.DropTarget<TreeItemID>) -> [TreeItemID])?
    /// Right-click on a tree row (point = the event's, in SCREEN coords). It works
    /// on a PASSIVE panel (AppKit delivers right-clicks to a non-key window; no
    /// focus steal).
    var onRowRightClick: ((TreeItemID, NSPoint) -> Void)?
    /// Blank-space (below the last row) mouseDown, BEFORE the panel-move
    /// drag loop runs: a blank click wakes keyboard nav too (R12), as it did
    /// in the AppKit tree — rows wake via `onActivateRow`, this is the
    /// no-row counterpart.
    var onBlankMouseDown: (() -> Void)?
    /// Per-surface palette (PR-B) — the tree box, shared with every piece
    /// of tree chrome (tree, search bar, handle bar, border)
    /// so a re-theme / cycle updates all of it at once.
    let paletteBox: PaletteBox
    private var pal: ResolvedPalette { paletteBox.pal }
    /// Pre-dispatch mouse router for the band and the tree body (panel moves,
    /// band double-click and right-click, blank wake) — see the init comment for
    /// why a monitor.
    private var mouseMonitor: Any?
    /// Brings the hover back after another app's window is dropped on the panel.
    private var pointerReentry: PanelPointerReentry?
    /// The edge cursor held for the duration of an OS live resize (t-xrkr):
    /// picked from the mouse's grab edge at `windowWillStartLiveResize`,
    /// re-asserted every `windowDidResize` tick (the OS resize loop resets
    /// to arrow between ticks), cleared at `windowDidEndLiveResize`.
    private var liveResizeCursor: NSCursor?

    /// Line-pets overlay — sill's click-through `OverlayShell` riding the
    /// panel as a child window `petPad` LARGER than it on every side
    /// (`ChildOverlayGlue`), with sill's `LinePetsView` walking the panel's
    /// outer border (inset `petPad`). A separate window because the panel's
    /// own content is clipped to its rounded shape, which would cut a
    /// border-centred sprite in half. Attached only while a pet is configured
    /// (`setPets`); the glue follows every move and resize, and the panel's own
    /// show / hide carries it.
    private let petPad: CGFloat = 24
    private let petShell: OverlayShell<LinePetsView>
    private let petGlue = ChildOverlayGlue()

    /// Notified when the panel becomes / resigns key. Controller wires
    /// kbNav on/off here so a plain click on the tree panel still
    /// enables keyboard navigation while the panel is
    /// focused.
    var onKeyChanged: ((Bool) -> Void)?

    private(set) var anchorTL: NSPoint      // top-left in screen coords
    private(set) var userWidth: CGFloat = defaultTreePanelWidth
    private(set) var userHeight: CGFloat?   // nil = auto (content height)

    // MARK: - Tunables

    private let screenMargin: CGFloat = 8
    private let minWidth: CGFloat = 160
    private let minHeight: CGFloat = 140

    init(paletteBox: PaletteBox) {
        self.paletteBox = paletteBox

        // Built-in default: top-left of the main screen, auto height.
        // The Controller seeds `[tree]` config geometry over this (via
        // setExplicitFrame) right after init; drags / resizes / CLI geom
        // are session-only — config.toml is the single place a panel
        // position / size persists (no UserDefaults store).
        //
        // `NSScreen.main` is the screen with the *key window*, which is
        // nil for this accessory app before the run loop starts (and
        // until a panel takes key). So every screen-dependent geometry
        // call here falls back to `NSScreen.screens.first` (the primary
        // display), not `.main`. Without that fallback the init-time
        // `[tree]` config seed no-ops and the panel ignores its
        // pos/size on launch (only a header double-click — which runs
        // post-run-loop when `.main` is valid — would honour it).
        let scr = (NSScreen.main ?? NSScreen.screens.first)?.frame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        anchorTL = NSPoint(x: scr.minX + screenMargin,
                           y: scr.maxY - screenMargin)

        // Real callbacks are wired after `super.init` (they capture `self`).
        treeVM = TreeViewModel(palette: paletteBox.pal)
        contentHost = NSHostingView(rootView: TreePanelView(
            panel: chrome, tree: TreeContentView(model: treeVM)))
        contentHost.sizingOptions = []
        contentHost.safeAreaRegions = []
        contentHost.autoresizingMask = [.width, .height]

        searchBar = ThemedTextField(palette: paletteBox.pal)
        searchBar.variant = .standard                 // spec §4.4: placeholder-only
        searchBar.placeholder = "type to filter…"
        searchBar.leadingSymbol = "magnifying-glass"
        searchBar.isHidden = true
        searchBar.autoresizingMask = [.width, .minYMargin]
        // The clear-×: appears with text (Controller's onChange syncs the
        // symbol), tap clears + fires onChange("") → the live filter resets.
        searchBar.onTrailingTap = { [weak searchBar] in searchBar?.clearText() }

        content.addSubview(contentHost)
        content.addSubview(searchBar)

        // The tree panel is sill's window shell: borderless, non-activating,
        // shadowed, clear, on every Space, surviving deactivation. Built with
        // `.onDemand` so `becomesKeyOnlyIfNeeded` is on (a click on a passive
        // control does not take key), then gated to `.never` until keyboard
        // navigation asks for key (`makeKey`). `resizable` gives the OS edge /
        // corner resize on a borderless + non-activating panel; the sandbox
        // (sandbox/panel-resize-tester branch) confirmed it needs no custom
        // grip. One level above the overlays (`.statusBar`) so the panel stays
        // operable on top of any preview.
        var spec = WindowShellSpec(
            keyMode: .onDemand,
            level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1),
            collectionBehavior: [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary],
            hasShadow: true)
        spec.resizable = true
        panel = makeWindowShell(spec)
        panel.keyMode = .never
        petShell = OverlayShell(level: panel.level,
                                rootView: LinePetsView(pets: [], inset: petPad,
                                                       lapSeconds: 8))
        panel.setContentSize(NSSize(width: userWidth,
                                    height: userHeight ?? 400))
        panel.minSize = NSSize(width: minWidth, height: minHeight)
        panel.contentView = content
        super.init()
        panel.delegate = self
        pointerReentry = PanelPointerReentry(panel: panel, content: content)
        // Now that `self` exists, give the SwiftUI tree its real callbacks —
        // they forward to the Controller-wired hooks (empty until Task 10/12).
        contentHost.rootView = TreePanelView(panel: chrome, tree: TreeContentView(
            model: treeVM,
            onActivate: { [weak self] in self?.onActivateRow?($0) },
            onToggleSection: { [weak self] in self?.onToggleSectionRow?($0) },
            onHover: { [weak self] in self?.onHoverRow?($0) },
            onDrop: { [weak self] in self?.onDropRow?($0, $1) },
            onRowRects: { [weak self] in self?.rowRectsChanged($0) },
            onSecondaryClick: { [weak self] row, point in
                self?.openMenu { $0.onRowRightClick?(row, point) }
            },
            dropIsValid: { [weak self] in self?.dropIsValidRow?($0, $1) ?? true },
            dragSourceIsValid: { [weak self] in self?.dragSourceIsValidRow?($0) ?? true },
            dropBand: { [weak self] in self?.dropBandRow?($0) ?? [] }))
        // The panel moves and the blank wake ride a LOCAL MONITOR, not a
        // mouseDown override: the hit view under a click is a SwiftUI
        // internal view, so on a PASSIVE panel the first click is swallowed
        // by ITS acceptsFirstMouse=false before any override up the
        // responder chain runs (measured in the capsule VM: key panel
        // reached the override, passive panel never did). The monitor sees
        // the event before window dispatch, so key and passive behave the
        // same. Row hits return the event untouched — SwiftUI's own
        // first-mouse handling keeps the R12 row wake working.
        mouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            let p = event.locationInWindow
            if event.type == .rightMouseDown {
                if self.bandFrame.contains(p) {
                    let point = self.panel.convertPoint(toScreen: p)
                    self.openMenu { $0.onDesktopMenu?(point) }
                }
                return event
            }
            // The OS resize band along the panel's edges must reach normal
            // dispatch: `.resizable`'s theme-frame edge handling wins over
            // content views there, but only for DISPATCHED events — a click this
            // monitor consumes never resizes, it moves (the cursor still flips to
            // resize because tracking needs no click; measured on the host,
            // t-yr1j).
            guard self.content.bounds.insetBy(dx: treePanelResizeBand, dy: treePanelResizeBand)
                .contains(p) else { return event }
            if self.bandFrame.contains(p) {
                self.bandMouseDown(event)
                return nil
            }
            guard self.listFrame.contains(p) else { return event }
            return self.routeTreeMouseDown(event) ? nil : event
        }
    }

    /// Left mouse-down on the "Desktop N" band. A double-click resets the
    /// panel geometry; otherwise a drag moves the panel via the window server
    /// (the same native path as the tree's blank area). A bare click is a
    /// harmless no-op (performDrag with no motion just returns).
    private func bandMouseDown(_ event: NSEvent) {
        dismissTransients()
        if event.clickCount == 2 { onResetGeometry?(); return }
        log.debug("bandMouseDown → performDrag")
        movePanel(with: event)
    }

    /// Hand a mouse-down to the window server as a panel move. Closed hand for the
    /// grab; `windowDidMove` re-asserts it every tick of the drag loop (which
    /// resets to arrow otherwise), and the open hand returns with the release —
    /// the pointer rides the panel, so it lands where it grabbed (t-xrkr).
    private func movePanel(with event: NSEvent) {
        NSCursor.closedHand.set()
        panel.performDrag(with: event)
        NSCursor.openHand.set()
    }

    /// The mouse monitor CONSUMES the clicks that move the panel, so the
    /// transient surfaces' own "a click anywhere but my panel closes me" local
    /// monitors never see them — a menu opened from the tree outlived every
    /// blank/⌘ click inside the tree (t-ytrf). Run their dismissal contract
    /// here, mirroring each monitor's semantics: TagEdit defers wholly to an open
    /// menu; Rename cancels on any outside click.
    private func dismissTransients() {
        if ViewContextMenu.isOpen { ViewContextMenu.close() } else { TagEditPanel.shared.close() }
        SectionRenamePanel.shared.close()
    }

    /// Open a context menu for a right-click that a local monitor saw, once every
    /// other monitor has seen it too. An open editor closes itself in a monitor of
    /// its own, and AppKit runs local monitors in no fixed order (it changed between
    /// 40 runs of one program, 2026-12-23). A menu opened at once keeps the tag
    /// editor up, which takes the menu for its own (seen in the capsule VM).
    private func openMenu(_ open: @escaping @MainActor (PanelHost) -> Void) {
        DispatchQueue.main.async { [weak self] in
            if let self { open(self) }
        }
    }

    // MARK: - Regions (window coordinates, from the same constants the SwiftUI
    // content lays out with)

    private var bandFrame: NSRect {
        let b = content.bounds
        return NSRect(x: 0, y: b.maxY - chrome.searchHeight - DesktopBandView.height,
                      width: b.width, height: DesktopBandView.height)
    }

    private var listFrame: NSRect {
        NSRect(x: 0, y: 0, width: content.bounds.width, height: max(bandFrame.minY, 0))
    }

    var isVisible: Bool { panel.isVisible }

    func show() {
        layout()
        panel.orderFrontRegardless()
    }

    func hide() {
        // A menu closes with a window that closes, and `orderOut` closes none.
        // Not while the panel is hidden already: the menu is the grid's or the
        // rail's then.
        if panel.isVisible { ViewContextMenu.close() }
        panel.orderOut(nil)
        pointerReentry?.panelDidHide()
    }

    /// Make the panel key (used by the tree's keyboard-nav mode).
    /// Controller handles NSApp activation policy around this call.
    /// `keyMode` gates `canBecomeKey` (`.never` ⇒ false), so this is the
    /// ONLY path that lets the panel take key — a plain click never does.
    func makeKey() {
        panel.keyMode = .onDemand
        panel.makeKeyAndOrderFront(nil)
    }

    func resignKey() {
        panel.keyMode = .never
        panel.makeFirstResponder(nil)
    }

    /// Give the search field the keys back after the panel lost key and took it again:
    /// `NSPanel` takes first responder away from its field when it loses key. The caret
    /// goes to the end, because `focus()` alone selects the whole query and the next key
    /// would replace it.
    func resumeSearchField() {
        guard !searchBar.isFirstResponderNow, searchBar.focus(),
              let editor = panel.firstResponder as? NSTextView else { return }
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    }

    /// Pin the panel to an exact rect in **TOP-LEFT origin** — `x`
    /// right from the main screen's left edge, `y` DOWN from its top
    /// (0,0 = top-left corner), `w`/`h` in screen points. Session-only —
    /// used by both the `[tree]` config geometry seed (Controller, at
    /// startup + reload) and the CLI `--pos-x/--pos-y/--width/--height`
    /// flags. Not persisted; config.toml is the only place geometry
    /// sticks.
    func setExplicitFrame(_ frame: NSRect) {
        guard let scr = (NSScreen.main ?? NSScreen.screens.first)?.frame
        else { return }
        userWidth = frame.width
        userHeight = frame.height
        // Convert top-left input → the AppKit (bottom-left-screen)
        // top-left anchor the panel stores: x offset from the screen
        // left, y measured down from the screen top.
        anchorTL = NSPoint(x: scr.minX + frame.minX,
                           y: scr.maxY - frame.minY)
        layout()
    }

    /// Reset to the built-in default geometry: top-left of the main
    /// screen (with margin), default width, auto height. Used by the
    /// header double-click when no `[tree]` config geometry is set.
    func resetGeometryToDefault() {
        guard let scr = (NSScreen.main ?? NSScreen.screens.first)?.frame
        else { return }
        userWidth = defaultTreePanelWidth
        userHeight = nil                     // auto = content height
        anchorTL = NSPoint(x: scr.minX + screenMargin,
                           y: scr.maxY - screenMargin)
        layout()
    }

    /// Phase δ: respond to a display reconfiguration. When the
    /// persisted anchor / size no longer overlaps any visible
    /// display (external monitor unplugged, resolution change
    /// shrank a screen, etc.), snap the anchor to the nearest
    /// surviving display's centre (size preserved). Otherwise
    /// just re-run layout against the fresh NSScreen state —
    /// `layout()` already clamps to the main display, which
    /// re-validates against any updated bounds.
    @MainActor
    func handleDisplayReconfigure() {
        let h = (userHeight ?? autoContentHeight())
        // Convert anchorTL (top-left) → NSScreen-coord rect
        // (bottom-left origin: y = topY - height).
        let panelRect = NSRect(x: anchorTL.x,
                               y: anchorTL.y - h,
                               width: userWidth,
                               height: h)
        let displays = NSScreen.screens.map(\.frame)
        if !DisplayGeometry.isVisible(panelRect, in: displays),
           let dest = DisplayGeometry.nearestDisplay(
            to: panelRect, in: displays)
        {
            // Snap anchor to dest centre, preserving size (session-only;
            // a restart re-seeds from `[tree]` config).
            let newX = dest.midX - userWidth / 2
            let newTopY = dest.midY + h / 2
            anchorTL = NSPoint(x: newX, y: newTopY)
        }
        layout()
    }

    /// Intended auto-height for the panel = the tree's summed sill row heights
    /// (`TreeViewModel.rowContentHeight`, the memoized `listItems` × `ListMetrics`)
    /// + the pinned chrome bands (search + handle). sill's `ThemedListView` root
    /// is a greedy SwiftUI `ScrollView` that fills its axis and never self-reports
    /// a fitting height, so `NSHostingView.fittingSize` would collapse this
    /// shrink-to-content panel (spec §4.1 / Task 8.2) — we derive geometry from
    /// the row metrics instead. `layout()` clamps the result to the screen; past
    /// the clamp the list scrolls internally. Adding the chrome bands (which the
    /// AppKit tree's content height did NOT) means the tree body fits
    /// without the old auto-height's ~handle-band clip.
    private func autoContentHeight() -> CGFloat {
        // While the loading ghost is up the tree is empty (or stale) — size to
        // the skeleton's fixed three-section shape instead of the rows
        // (Task 11; pre-overlay this collapsed the `--loading` panel to
        // min-height).
        let body = chrome.skeletonVisible ? TreeViewModel.skeletonContentHeight
                                   : treeVM.rowContentHeight
        return body + chrome.searchHeight + DesktopBandView.height
    }

    /// LIVE per-row viewport frames streamed by the list (top-left origin,
    /// y-down, scroll-true — `RowRectPreference`). The preview overlays and
    /// the `m`-menu anchor from these.
    private(set) var treeRowRects: [TreeItemID: CGRect] = [:]

    private func rowRectsChanged(_ rects: [TreeItemID: CGRect]) {
        treeRowRects = rects
        chrome.rowsBottom = rects.values.map(\.maxY).max() ?? 0
    }

    /// The row's frame in SCREEN coordinates, or nil while it isn't laid out
    /// (scrolled out).
    func rowScreenRect(_ id: TreeItemID) -> NSRect? {
        guard let r = treeRowRects[id] else { return nil }
        let host = panel.convertToScreen(listFrame)
        return NSRect(x: host.minX + r.minX, y: host.maxY - r.maxY,
                      width: r.width, height: r.height)
    }

    /// The laid-out row under a SCREEN point — `rowScreenRect` run backwards
    /// (rects never overlap, so first match is the match).
    func rowID(atScreenPoint p: NSPoint) -> TreeItemID? {
        treeRowRects.keys.first { rowScreenRect($0)?.contains(p) == true }
    }

    /// ⌘+drag anywhere on the tree, or a plain drag on EMPTY space (no row
    /// under the click), moves the PANEL — the two panel-move handles the
    /// AppKit tree had: ⌘ overrides a row hit, and the blank area below the
    /// last row was always panel chrome. Routed BEFORE SwiftUI
    /// sees the event, because sill's row drag gesture reads no modifier
    /// flags — without this gate a ⌘+drag silently committed a real
    /// cross-workspace window move. `performDrag` is the native window-server
    /// move (the "Desktop N" band's path); `windowDidMove` keeps `anchorTL` synced, and
    /// a bare click is a harmless no-op. A ⌘ press is a panel move only once
    /// it travels: a ⌘-click that stays put is the same click without ⌘.
    /// Returns false to fall through to SwiftUI (row tap / row drag).
    private func routeTreeMouseDown(_ event: NSEvent) -> Bool {
        let scr = panel.convertPoint(toScreen: event.locationInWindow)
        let row = rowID(atScreenPoint: scr)
        let isCommand = event.modifierFlags.contains(.command)
        if row != nil, !isCommand { return false }
        // What moves the panel: the ⌘ drag past the threshold, or the blank
        // press itself. nil = a ⌘-click, which moves nothing.
        let mover = isCommand ? commandDrag(from: event) : event
        dismissTransients()
        if row == nil, !isCommand || mover == nil {
            // Wake BEFORE the (blocking) drag loop: a bare blank click is
            // then the R12 wake, and a blank drag both wakes and moves.
            onBlankMouseDown?()
        }
        guard let mover else {
            // The release is already read, so SwiftUI cannot see this click:
            // it ignored one re-sent to it (measured in the capsule VM).
            if let row { onActivateRow?(row) }
            return true
        }
        log.debug("treeMouseDown: \(isCommand ? "⌘" : "blank") → performDrag")
        movePanel(with: mover)
        return true
    }

    /// Follow a ⌘ press on the tree: the drag event that takes it past the drag
    /// threshold, or nil once it is released short of that. Blocks in the
    /// event-tracking mode, as the `performDrag` it may lead to does.
    private func commandDrag(from down: NSEvent) -> NSEvent? {
        let start = down.locationInWindow
        while let ev = panel.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if ev.type == .leftMouseUp { return nil }
            let p = ev.locationInWindow
            if hypot(p.x - start.x, p.y - start.y) >= pointerDragThreshold {
                return ev
            }
        }
        return down     // not reached: the call waits without a limit
    }

    /// Screen point just past the panel's right edge, level with the tree row
    /// whose TOP sits `contentOffset` below the tree's top — the keyboard
    /// context menu (`m`) anchor fallback when the live rect isn't available
    /// (the offset comes from `TreeViewModel.rowTop(of:)`, summed sill
    /// metrics); flip-agnostic via the screen-rect conversion.
    func menuAnchorBesideTreeRow(contentOffset: CGFloat) -> NSPoint {
        NSPoint(x: panel.frame.maxX + 8,
                y: panel.convertToScreen(listFrame).maxY - contentOffset)
    }

    /// Single source of truth for panel + subview frames. Called
    /// from `show`, `enterSearch` / `leaveSearchKeepingNav`, and the
    /// refresh tick. (Live OS resize is handled by autoresizingMask + the
    /// `windowDidResize` callback, not by re-running layout per
    /// drag event.)
    func layout() {
        guard let scr = (NSScreen.main ?? NSScreen.screens.first)?.frame
        else { return }
        let maxH = scr.height - 2 * screenMargin
        let h = min(userHeight ?? autoContentHeight(), maxH)
        let w = userWidth
        var x = anchorTL.x, topY = anchorTL.y
        x = min(max(x, scr.minX), scr.maxX - w)
        topY = min(max(topY, scr.minY + h), scr.maxY)
        let frame = NSRect(x: x, y: topY - h, width: w, height: h)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        applySubviewLayout()
        panel.invalidateShadow()
    }

    /// Position the search field in the space the SwiftUI content keeps for it.
    /// Called from layout() and from windowDidResize (OS-driven resize).
    private func applySubviewLayout() {
        let f = content.bounds
        let sh = chrome.searchHeight
        searchBar.isHidden = !isSearching
        // 8pt top inset (matching the side insets) keeps the box clear
        // of the panel's radius-12 accent-border curve — at 4pt the two
        // borders crowded into one blob at the top corners (#186).
        // Bottom gap stays 5; box height = sh - 13 = 25 as before.
        searchBar.frame = NSRect(x: 8, y: f.height - sh + 5,
                                 width: f.width - 16,
                                 height: max(sh - 13, 0))
        searchBar.needsLayout = true
    }

    /// Re-apply the current `pal` to the panel. Call after
    /// `paletteFor(...)` changes `pal`. This is also the SINGLE per-frame write
    /// into the SwiftUI content's palette: the Controller calls it on both theme
    /// paths — hot-reload (`reapplyThemes`) and the 30 Hz animator tick — so
    /// repointing `treeVM.palette` here re-colours the panel WITHOUT rebuilding
    /// the tree's memoized `listItems` (spec §4.6/§7.7).
    func applyTheme() {
        searchBar.palette = pal
        treeVM.palette = pal
    }

    /// Install the `[tree] line-pets` config onto the overlay. Called by
    /// the Controller at startup + on hot-reload. No pet ⇒ the overlay leaves
    /// the panel and goes off screen; the first pet attaches it again.
    /// `lapSeconds` is one lap of the panel's border, whatever its size
    /// (the panel's height follows its rows). The pets animate on sill's
    /// display-synced clock and stand still under Reduce Motion.
    func setPets(names: [String], scale: CGFloat, lapSeconds: CGFloat) {
        let pets = names.compactMap { LinePet(rawValue: $0) }
        petShell.rootView = LinePetsView(pets: pets, inset: petPad, scale: scale,
                                         lapSeconds: lapSeconds)
        let attached = petShell.panel.parent === panel
        if pets.isEmpty {
            guard attached else { return }
            petGlue.detach()
            petShell.hide()
            log.debug("pets: detached")
        } else if !attached {
            petGlue.attach(petShell.panel, to: panel, outset: petPad)
            log.debug("pets: \(pets.map(\.rawValue)) attached, outset \(Int(petPad))")
        }
    }
}

// MARK: - NSWindowDelegate (mirror OS resize → our persisted state)

extension PanelHost: NSWindowDelegate {
    nonisolated func windowDidResize(_ notification: Notification) {
        MainActor.assumeIsolated {
            let f = panel.frame
            // Pin the session geometry ONLY for a USER-driven (live) resize.
            // This delegate fires for `layout()`'s programmatic setFrame too
            // (see windowDidMove's note), so pinning unconditionally froze
            // auto-height at the FIRST layout's content: the panel never
            // grew when rows arrived, and a search's shrink re-pinned the
            // smaller value (the t-84t6 auto-height freeze — trigger now
            // isolated to exactly this line).
            if panel.inLiveResize {
                userWidth = f.width
                userHeight = f.height
                // Hold the grab-edge cursor across the whole resize —
                // the OS loop resets to arrow between ticks (t-xrkr).
                liveResizeCursor?.set()
            }
            anchorTL = NSPoint(x: f.minX, y: f.maxY)
            applySubviewLayout()
        }
    }

    // A live resize updates the in-memory geometry (windowDidResize)
    // but is NOT persisted — geometry sticks only via `[tree]` config.

    nonisolated func windowDidMove(_ notification: Notification) {
        MainActor.assumeIsolated {
            // Keep the persisted top-left anchor synced to the panel's
            // LIVE position. Critical during a performDrag panel move
            // (the tree mouse monitor, the "Desktop N" band): that runs its own modal
            // tracking loop in which
            // facet's refresh timers still fire, so layout() can run
            // mid-drag — and layout() reconstructs the frame from anchorTL,
            // so a STALE anchor would yank the panel back toward its
            // pre-drag spot ("tree returns to its original position" mid-
            // drag). Updating here every move keeps layout()'s
            // `panel.frame != frame` guard a no-op during the drag. Fires
            // for programmatic layout() setFrame too — harmless, anchorTL
            // just re-asserts the value layout() derived it from.
            anchorTL = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
            // Hold the grab cursor for the WHOLE panel move (t-xrkr): the
            // window-server drag loop resets to arrow, but it also fires
            // this delegate every tick, so re-asserting here covers every
            // move path (band / blank / ⌘) with no state. Left button
            // down + a moving window IS a live panel drag; programmatic
            // setFrame runs with no button down and stays untouched.
            if NSEvent.pressedMouseButtons & 1 == 1 {
                NSCursor.closedHand.set()
            }
        }
    }

    nonisolated func windowWillStartLiveResize(_ notification: Notification) {
        MainActor.assumeIsolated {
            liveResizeCursor = resizeCursorForCurrentMouse()
            liveResizeCursor?.set()
        }
    }

    nonisolated func windowDidEndLiveResize(_ notification: Notification) {
        MainActor.assumeIsolated {
            liveResizeCursor = nil
            // Back to neutral; the tracking areas (sill hover / blank
            // mouseMoved / OS edge band) re-establish the context cursor
            // on the next pointer move.
            NSCursor.arrow.set()
        }
    }

    /// The frame-resize cursor matching the edge the mouse grabbed, read at
    /// live-resize start (the theme frame never hands us the mouseDown, so
    /// the grab edge is inferred from the current mouse position vs the
    /// panel frame; tolerance straddles the border since the OS band
    /// extends a little to both sides).
    private func resizeCursorForCurrentMouse() -> NSCursor {
        let m = NSEvent.mouseLocation
        let f = panel.frame
        let t = treePanelResizeBand + 4
        let left = m.x <= f.minX + t
        let right = m.x >= f.maxX - t
        let bottom = m.y <= f.minY + t
        let top = m.y >= f.maxY - t
        let pos: NSCursor.FrameResizePosition
        switch (left, right, bottom, top) {
        case (true, _, true, _): pos = .bottomLeft
        case (_, true, true, _): pos = .bottomRight
        case (true, _, _, true): pos = .topLeft
        case (_, true, _, true): pos = .topRight
        case (true, _, _, _): pos = .left
        case (_, true, _, _): pos = .right
        case (_, _, true, _): pos = .bottom
        default: pos = .top
        }
        return .frameResize(position: pos, directions: .all)
    }

    nonisolated func windowDidBecomeKey(_ notification: Notification) {
        MainActor.assumeIsolated { onKeyChanged?(true) }
    }

    nonisolated func windowDidResignKey(_ notification: Notification) {
        MainActor.assumeIsolated { onKeyChanged?(false) }
    }
}
