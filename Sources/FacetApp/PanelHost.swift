// Panel scaffolding for the tree view. Owns the panel (sill's window shell,
// `ShellPanel`), the `NSVisualEffectView` backdrop, the `NSHostingView` rendering the
// SwiftUI `TreeContentView` (on sill's `ThemedListView`), and the
// search bar above the list. Provides show / hide / move / resize /
// persist + the single-source-of-truth `layout()` — every
// geometry change inside the panel funnels through it. Auto height is
// summed from the tree's `ListMetrics` (see `autoContentHeight`), since
// the greedy SwiftUI ScrollView never self-reports a fitting size.
//
// #18/F1 render-swap (t-tsxg Task 8): the SwiftUI tree replaced the old
// AppKit tree's `NSScrollView` stack; t-67th retired the last of that
// AppKit tree, so the search-band state lives here now (`isSearching`).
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
    private let effect: NSVisualEffectView
    /// Hosts the SwiftUI `TreeContentView` (render-swap, Task 8). Replaces the
    /// old `NSScrollView` — sill's `ThemedListView` owns its own scrolling.
    private let treeHost: TreeHostingView
    private let bgView = NSView()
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
    var isSearching = false
    /// The mac-desktop ordinal the "Desktop N" band shows, fed by the
    /// Controller on every `apply()`. The band's right-click menu titles
    /// itself from the same value, so the two can never disagree.
    private(set) var handleOrdinal: Int?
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
    /// Right-click on a tree row (point = the event's, in SCREEN coords).
    /// Caught at the HOST because SwiftUI has no secondary-click gesture: the
    /// hosting view routes the AppKit event here and the live row rects (#175)
    /// resolve which row was hit — and it works on a PASSIVE panel (AppKit
    /// delivers right-clicks to a non-key window; no focus steal).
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
    /// Pinned "Desktop N" grab band at the panel top — a sibling of the
    /// tree (never scrolls). The SwiftUI `DesktopBandView` draws it; its
    /// hosting view routes the gestures (`bandMouseDown`, `onDesktopMenu`)
    /// and the hover (`setBandHot`). Sized in `applySubviewLayout`.
    private let bandHost: DesktopBandHostingView
    /// The pointer is over the band (the grip's accent + the open hand).
    private var bandHot = false

    /// Outer panel border. Drawn as a layer (never a view) so it can't
    /// intercept clicks; sits above the chrome via `zPosition`, tracks
    /// the panel size in `applySubviewLayout`. The look (effect color /
    /// glow / width / flash / breath) is driven by `borderFX`, shared
    /// with the grid + rail borders; `borderFX.apply(to:)` paints it.
    /// When the effect is off, `borderFX.color` falls back to
    /// `pal.primary`, so the panel keeps its plain accent border.
    private let borderLayer = CALayer()
    private let borderFX = BorderFX()
    /// Pre-dispatch left-mouse router for the tree body (⌘/blank panel
    /// move + blank wake) — see the init comment for why a monitor.
    private var treeMouseMonitor: Any?
    /// The edge cursor held for the duration of an OS live resize (t-xrkr):
    /// picked from the mouse's grab edge at `windowWillStartLiveResize`,
    /// re-asserted every `windowDidResize` tick (the OS resize loop resets
    /// to arrow between ticks), cleared at `windowDidEndLiveResize`.
    private var liveResizeCursor: NSCursor?

    /// Line-pets overlay — sill's click-through `OverlayShell` riding the
    /// panel as a child window `petPad` LARGER than it on every side
    /// (`ChildOverlayGlue`), with sill's `LinePetsView` walking the panel's
    /// outer border (inset `petPad`). A separate window because the panel's
    /// own `effect` view rounds + `masksToBounds`-clips at the edge, which
    /// would cut a border-centred sprite in half. Attached only while a pet
    /// is configured (`setPets`); the glue follows every move and resize,
    /// and the panel's own show / hide carries it.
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
    private let searchRowH: CGFloat = 38           // band when searching
    private let minWidth: CGFloat = 160
    private let minHeight: CGFloat = 140
    private let cornerRadius: CGFloat = 12
    /// Width of the edge sliver the tree mouse monitor leaves to the OS:
    /// clicks this close to the panel's left/right/bottom edge fall through
    /// to normal window dispatch so `.resizable`'s theme-frame edge handling
    /// can start a resize (t-yr1j). Slightly over AppKit's own band so a
    /// resize-cursor click never lands in `performDrag`.
    fileprivate static let resizeBand: CGFloat = 6

    init(paletteBox: PaletteBox) {
        self.paletteBox = paletteBox
        borderFX.paletteBox = paletteBox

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

        // Render-swap (Task 8): the SwiftUI `TreeContentView` on sill's
        // `ThemedListView` renders the tree. `ThemedListView` owns its own
        // vertical + horizontal (title-overflow) scrolling, so the old
        // NSScrollView / FlippedClipView / ThemedScroller stack is retired
        // here (those types stay in the module for other consumers). Real
        // callbacks are wired after `super.init` (they capture `self`).
        treeVM = TreeViewModel(palette: paletteBox.pal)
        treeHost = TreeHostingView(rootView: TreeContentView(model: treeVM))
        treeHost.autoresizingMask = [.width, .height]
        skeletonView.isHidden = true

        effect = NSVisualEffectView()
        // Shown only when pal.background == nil (the `system` theme; every
        // concrete theme paints an opaque bgView over it). Honor the
        // resolved material — `system` asks for `.menu` (native context-menu
        // look); `.sidebar` is the fallback for any other vibrancy theme.
        effect.material = paletteBox.pal.vibrancyMaterial ?? .sidebar
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        effect.autoresizingMask = [.width, .height]
        // Vibrancy isn't clipped by cornerRadius alone (faint square
        // edge); a rounded mask image actually clips the backdrop.
        effect.maskImage = Self.roundedMaskImage(12)

        // Opaque backdrop for the terminal theme; clear keeps vibrancy.
        bgView.wantsLayer = true
        bgView.layer?.cornerRadius = 12
        bgView.layer?.cornerCurve = .continuous
        bgView.layer?.masksToBounds = true
        bgView.layer?.backgroundColor = (paletteBox.pal.background ?? .clear).cgColor
        bgView.autoresizingMask = [.width, .height]

        searchBar = ThemedTextField(palette: paletteBox.pal)
        searchBar.variant = .standard                 // spec §4.4: placeholder-only
        searchBar.placeholder = "type to filter…"
        searchBar.leadingSymbol = "magnifying-glass"
        searchBar.isHidden = true
        searchBar.autoresizingMask = [.width, .minYMargin]
        // The clear-×: appears with text (Controller's onChange syncs the
        // symbol), tap clears + fires onChange("") → the live filter resets.
        searchBar.onTrailingTap = { [weak searchBar] in searchBar?.clearText() }

        effect.addSubview(bgView)
        effect.addSubview(treeHost)
        effect.addSubview(skeletonView)   // loading ghost, over the tree (Task 11)
        effect.addSubview(searchBar)
        bandHost = DesktopBandHostingView(rootView: DesktopBandView(
            ordinal: nil, palette: paletteBox.pal))
        bandHost.sizingOptions = []
        effect.addSubview(bandHost)

        // Outer accent border, on top of the chrome. A layer (not a
        // view) can't intercept clicks; `zPosition` keeps it above the
        // subviews' layers and `cornerCurve = .continuous` matches the
        // panel's squircle. Frame is set in `applySubviewLayout`, color
        // in `applyTheme`. The border draws inside the layer bounds, so
        // it stays within `effect`'s masksToBounds clip.
        borderLayer.borderWidth = 1.5
        borderLayer.borderColor = paletteBox.pal.primary.cgColor
        borderLayer.cornerRadius = cornerRadius
        borderLayer.cornerCurve = .continuous
        borderLayer.zPosition = 100
        effect.layer?.addSublayer(borderLayer)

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
        panel.contentView = effect
        super.init()
        panel.delegate = self
        // Now that `self` exists, give the SwiftUI tree its real callbacks —
        // they forward to the Controller-wired hooks (empty until Task 10/12).
        treeHost.rootView = TreeContentView(
            model: treeVM,
            onActivate: { [weak self] in self?.onActivateRow?($0) },
            onToggleSection: { [weak self] in self?.onToggleSectionRow?($0) },
            onHover: { [weak self] in self?.onHoverRow?($0) },
            onDrop: { [weak self] in self?.onDropRow?($0, $1) },
            onRowRects: { [weak self] in self?.treeRowRects = $0 },
            dropIsValid: { [weak self] in self?.dropIsValidRow?($0, $1) ?? true },
            dragSourceIsValid: { [weak self] in self?.dragSourceIsValidRow?($0) ?? true },
            dropBand: { [weak self] in self?.dropBandRow?($0) ?? [] })
        treeHost.onRightMouseDown = { [weak self] ev in self?.routeTreeRightClick(ev) }
        treeHost.rowProbe = { [weak self] scr in
            self?.rowID(atScreenPoint: scr) != nil
        }
        // The ⌘/blank panel-move + blank wake ride a LOCAL MONITOR, not a
        // mouseDown override: the hit view under a click is a SwiftUI
        // internal view, so on a PASSIVE panel the first click is swallowed
        // by ITS acceptsFirstMouse=false before any override up the
        // responder chain runs (measured in the capsule VM: key panel
        // reached the override, passive panel never did). The monitor sees
        // the event before window dispatch, so key and passive behave the
        // same. Row hits return the event untouched — SwiftUI's own
        // first-mouse handling keeps the R12 row wake working.
        treeMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .leftMouseDown
        ) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            // The OS resize band along the panel's left/right/bottom edges
            // must reach normal dispatch: `.resizable`'s theme-frame edge
            // handling wins over content views there, but only for
            // DISPATCHED events — a click this monitor consumes never
            // resizes, it moves (the cursor still flips to resize because
            // tracking needs no click; measured on the host, t-yr1j). The
            // top edge sits above the "Desktop N" band, outside treeHost, so
            // it already passes through.
            let loc = event.locationInWindow
            let b = self.effect.bounds
            if loc.x < Self.resizeBand || loc.x > b.width - Self.resizeBand
                || loc.y < Self.resizeBand {
                return event
            }
            let p = self.treeHost.convert(event.locationInWindow, from: nil)
            guard self.treeHost.bounds.contains(p) else { return event }
            return self.routeTreeMouseDown(event) ? nil : event
        }
        // Every border tick / config / flash repaints the panel border.
        borderFX.onRepaint = { [weak self] in
            guard let self else { return }
            self.borderFX.apply(to: self.borderLayer)
        }

        // The "Desktop N" band's gestures and hover (see DesktopBandHostingView).
        bandHost.onMouseDown = { [weak self] in self?.bandMouseDown($0) }
        bandHost.onRightMouseDown = { [weak self] ev in
            guard let self, let win = ev.window else { return }
            self.onDesktopMenu?(win.convertPoint(toScreen: ev.locationInWindow))
        }
        bandHost.onHoverChanged = { [weak self] in self?.setBandHot($0) }
    }

    /// Left mouse-down on the "Desktop N" band. A double-click resets the
    /// panel geometry; otherwise a drag moves the panel via the window server
    /// (the same native path as the tree's blank area). A bare click is a
    /// harmless no-op (performDrag with no motion just returns). The event
    /// was dispatched normally, so the transient surfaces' own outside-click
    /// monitors (menu, editors) have already seen it.
    private func bandMouseDown(_ event: NSEvent) {
        if event.clickCount == 2 { onResetGeometry?(); return }
        log.debug("bandMouseDown → performDrag")
        // Closed hand for the grab; `windowDidMove` re-asserts it every tick
        // of the drag loop (which resets to arrow otherwise), and the open
        // hand returns with the release — the pointer rides the panel, so it
        // is still over the band (t-xrkr).
        NSCursor.closedHand.set()
        panel.performDrag(with: event)
        NSCursor.openHand.set()
    }

    /// The pointer entered / left the "Desktop N" band: the grip's accent and
    /// the open-hand cursor.
    private func setBandHot(_ hot: Bool) {
        bandHot = hot
        (hot ? NSCursor.openHand : NSCursor.arrow).set()
        renderBand()
    }

    /// Re-render the band from its inputs (ordinal, palette, hover).
    private func renderBand() {
        bandHost.rootView = DesktopBandView(ordinal: handleOrdinal, palette: pal,
                                            hot: bandHot)
    }

    var isVisible: Bool { panel.isVisible }

    func show() {
        layout()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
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
        let sh: CGFloat = isSearching ? searchRowH : 0
        // While the loading ghost is up the tree is empty (or stale) — size to
        // the skeleton's fixed three-section shape instead of the rows
        // (Task 11; pre-overlay this collapsed the `--loading` panel to
        // min-height).
        let body = skeletonVisible ? TreeViewModel.skeletonContentHeight
                                   : treeVM.rowContentHeight
        return body + sh + DesktopBandView.height
    }

    // MARK: - Loading skeleton (t-tsxg Task 11)

    /// The host-side loading ghost painted over the SwiftUI tree while
    /// `--loading` masks a mac-desktop switch. The Controller's
    /// `LoadingSkeleton` decides when content is ready; the Controller
    /// mirrors it here from `showLoading` and every `apply()`.
    private let skeletonView = TreeSkeletonView()
    private(set) var skeletonVisible = false

    func setSkeletonVisible(_ on: Bool) {
        guard skeletonVisible != on else { return }
        skeletonVisible = on
        skeletonView.isHidden = !on
    }

    /// LIVE per-row viewport frames streamed by the list (top-left origin,
    /// y-down, scroll-true — `RowRectPreference`). The preview overlays and
    /// the `m`-menu anchor from these.
    private(set) var treeRowRects: [TreeItemID: CGRect] = [:]

    /// The row's frame in SCREEN coordinates, or nil while it isn't laid out
    /// (scrolled out, or the panel has no window yet).
    func rowScreenRect(_ id: TreeItemID) -> NSRect? {
        guard let r = treeRowRects[id], let win = treeHost.window else { return nil }
        let host = win.convertToScreen(treeHost.convert(treeHost.bounds, to: nil))
        return NSRect(x: host.minX + r.minX, y: host.maxY - r.maxY,
                      width: r.width, height: r.height)
    }

    /// The laid-out row under a SCREEN point — `rowScreenRect` run backwards
    /// (rects never overlap, so first match is the match).
    func rowID(atScreenPoint p: NSPoint) -> TreeItemID? {
        treeRowRects.keys.first { rowScreenRect($0)?.contains(p) == true }
    }

    /// The hosting view's right-click, resolved to a row for `onRowRightClick`.
    /// A click on empty space below the last row resolves to no row and stays
    /// a no-op, matching the retired surface.
    private func routeTreeRightClick(_ event: NSEvent) {
        guard let win = treeHost.window else { return }
        let scr = win.convertPoint(toScreen: event.locationInWindow)
        guard let id = rowID(atScreenPoint: scr) else { return }
        onRowRightClick?(id, scr)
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
        guard let win = treeHost.window else { return false }
        let scr = win.convertPoint(toScreen: event.locationInWindow)
        let row = rowID(atScreenPoint: scr)
        let isCommand = event.modifierFlags.contains(.command)
        if row != nil, !isCommand { return false }
        // What moves the panel: the ⌘ drag past the threshold, or the blank
        // press itself. nil = a ⌘-click, which moves nothing.
        let mover = isCommand ? commandDrag(from: event, in: win) : event
        // This mousedown is CONSUMED below (the monitor returns nil), so the
        // transient surfaces' own "a click anywhere but my panel closes me"
        // local monitors never see it — a menu opened from the tree outlived
        // every blank/⌘ click inside the tree (t-ytrf). Run their dismissal
        // contract here, mirroring each monitor's semantics: TagEdit defers
        // wholly to an open menu; Rename cancels on any outside click.
        let menuWasOpen = PopupMenu.shared.isOpen
        if menuWasOpen { PopupMenu.shared.close() } else { TagEditPanel.shared.close() }
        SectionRenamePanel.shared.close()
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
        // Grab feedback for the whole move: closed hand now (the modal drag
        // loop resets to arrow otherwise — t-xrkr), re-asserted every
        // `windowDidMove` tick, open hand when the loop returns (the pointer
        // rides the panel, so it lands where it grabbed).
        NSCursor.closedHand.set()
        panel.performDrag(with: mover)
        NSCursor.openHand.set()
        return true
    }

    /// Follow a ⌘ press on the tree: the drag event that takes it past the drag
    /// threshold, or nil once it is released short of that. Blocks in the
    /// event-tracking mode, as the `performDrag` it may lead to does.
    private func commandDrag(from down: NSEvent, in win: NSWindow) -> NSEvent? {
        let start = down.locationInWindow
        while let ev = win.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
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
    func menuAnchorBesideTreeRow(contentOffset: CGFloat) -> NSPoint? {
        guard let win = treeHost.window else { return nil }
        let hostOnScreen = win.convertToScreen(
            treeHost.convert(treeHost.bounds, to: nil))
        return NSPoint(x: win.frame.maxX + 8,
                       y: hostOnScreen.maxY - contentOffset)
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

    /// Position the subviews to the panel's *current* size. Called
    /// from layout() and from windowDidResize (OS-driven resize).
    private func applySubviewLayout() {
        let f = effect.bounds
        bgView.frame = f
        // The search-bar band shows only while filtering.
        let sh: CGFloat = isSearching ? searchRowH : 0
        searchBar.isHidden = !isSearching
        // 8pt top inset (matching the side insets) keeps the box clear
        // of the panel's radius-12 accent-border curve — at 4pt the two
        // borders crowded into one blob at the top corners (#186).
        // Bottom gap stays 5; box height = sh - 13 = 25 as before.
        searchBar.frame = NSRect(x: 8, y: f.height - sh + 5,
                                 width: f.width - 16,
                                 height: max(sh - 13, 0))
        searchBar.needsLayout = true
        // Pinned grab band sits just below the search bar (or at the very
        // top when not searching); the scroll view fills the rest below
        // it. The band never scrolls, so a long list can't carry the
        // panel-move handle off-screen.
        let hb = DesktopBandView.height
        bandHost.frame = NSRect(x: 0, y: f.height - sh - hb,
                                width: f.width, height: hb)
        // The SwiftUI tree fills the body region below the pinned bands.
        // `ThemedListView` owns its own vertical scroll (content taller than
        // this) + horizontal title-overflow scroll — no NSScrollView / manual
        // documentView width.
        let bodyH = max(f.height - sh - hb, 0)
        treeHost.frame = NSRect(x: 0, y: 0, width: f.width, height: bodyH)
        skeletonView.frame = treeHost.frame
        // Border tracks the panel size. Disable the implicit layer
        // animation so it doesn't lag a frame behind a live resize.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        borderLayer.frame = f
        CATransaction.commit()
    }

    /// Re-apply the current `pal` to the panel chrome. Call after
    /// `paletteFor(...)` changes `pal`. This is also the SINGLE per-frame write
    /// into the SwiftUI tree's palette: the Controller calls it on both theme
    /// paths — hot-reload (`reapplyThemes`) and the 30 Hz animator tick — so
    /// repointing `treeVM.palette` here re-colours the tree WITHOUT rebuilding
    /// its memoized `listItems` (spec §4.6/§7.7).
    func applyTheme() {
        bgView.layer?.backgroundColor = (pal.background ?? .clear).cgColor
        // Re-honor the material on every theme switch, so toggling TO
        // `system` at runtime swaps the backdrop to `.menu` (and back to
        // `.sidebar` for another vibrancy theme). Harmless for concrete
        // themes — their opaque bgView hides the effect entirely.
        effect.material = pal.vibrancyMaterial ?? .sidebar
        borderFX.apply(to: borderLayer)   // re-reads pal.primary when off
        searchBar.palette = pal
        renderBand()
        skeletonView.barColor = pal.muted.withAlphaComponent(0.22)
        // Opaque even for vibrancy themes: masking the switch is the whole
        // job (`--loading` fires to HIDE the previous desktop's tree).
        skeletonView.backdropColor = pal.background ?? .windowBackgroundColor
        treeVM.palette = pal      // re-colour the SwiftUI tree (no re-flatten)
    }

    /// Feed the mac-desktop ordinal that labels the "Desktop N" band. Set by
    /// the Controller from its live `macDesktopOrdinal` on every `apply()`.
    func setHandleOrdinal(_ ordinal: Int?) {
        guard ordinal != handleOrdinal else { return }
        handleOrdinal = ordinal
        renderBand()
    }

    /// Apply the `[border]` config (shared `BorderFX`). The panel border
    /// shows the effect color when on, or `pal.primary` when off. Called
    /// by the Controller at startup + on hot-reload.
    func applyBorder(effectName: String, glow: Bool, width: CGFloat,
                     cycleSeconds: CGFloat, cycleColors: Bool,
                     minWidth: CGFloat?, maxWidth: CGFloat?) {
        borderFX.configure(effectName: effectName, glow: glow, width: width,
                           cycleSeconds: cycleSeconds, cycleColors: cycleColors,
                           minWidth: minWidth, maxWidth: maxWidth)
    }

    /// WS-switch flash burst (no-op when the effect is off).
    func flashBorder() { borderFX.flash() }

    /// Install the `[tree] line-pets` config onto the overlay. Called by
    /// the Controller at startup + on hot-reload. Names are validated here
    /// — an unknown name is silently dropped (lenient, matching the config
    /// layer's clamp-don't-reject policy). No pet left ⇒ the overlay leaves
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

    /// Resizable rounded-rect mask (cap insets keep corners crisp
    /// at any panel size).
    private static func roundedMaskImage(_ r: CGFloat) -> NSImage {
        let d = r * 2 + 1
        let img = NSImage(size: NSSize(width: d, height: d))
        img.lockFocus()
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: d, height: d),
                     xRadius: r, yRadius: r).fill()
        img.unlockFocus()
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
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
            // The SwiftUI tree reflows itself inside the resized `treeHost`
            // (autoresizingMask + `ThemedListView`'s own scroll) — no manual
            // documentView relayout.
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
        let t = Self.resizeBand + 4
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

// MARK: - TreeSkeletonView (t-tsxg Task 11)

/// The loading ghost painted over the SwiftUI tree while `--loading` masks a
/// mac-desktop switch: three placeholder sections — a short header bar + two
/// full row bars each — in the theme's muted ink. Host-side AppKit chrome
/// (FacetApp is not sill's widget layer, so no floor policy applies); shown /
/// hidden by `PanelHost.setSkeletonVisible`.
final class TreeSkeletonView: NSView {
    var barColor: NSColor = .secondaryLabelColor.withAlphaComponent(0.22) {
        didSet { needsDisplay = true }
    }
    /// Opaque backdrop under the ghost bars. The AppKit tree's skeleton
    /// REPLACED the tree wholesale; the host-side ghost was see-through, so
    /// the live tree kept showing (and updating) beneath it — ledger M9,
    /// measured in the capsule VM 2026-08-11. nil = clear (never desired,
    /// but keeps a missing palette from painting black).
    var backdropColor: NSColor? {
        didSet { needsDisplay = true }
    }
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        if let backdropColor {
            backdropColor.setFill()
            bounds.fill()
        }
        let w = bounds.width - 24
        guard w > 0 else { return }
        barColor.setFill()
        var y: CGFloat = 10
        for _ in 0..<3 {
            NSBezierPath(roundedRect:
                NSRect(x: 12, y: y, width: w * 0.45, height: 12),
                xRadius: 4, yRadius: 4).fill()
            y += 26
            for _ in 0..<2 {
                NSBezierPath(roundedRect:
                    NSRect(x: 12, y: y, width: w, height: 18),
                    xRadius: 5, yRadius: 5).fill()
                y += 28
            }
            y += 8
        }
    }
}

/// The tree's hosting view + the host-side right-click seam (see
/// `PanelHost.onRowRightClick`): SwiftUI has no secondary-click gesture, so the
/// AppKit event is caught here — left-click, hover and drag stay SwiftUI's.
@MainActor private final class TreeHostingView: NSHostingView<TreeContentView> {
    var onRightMouseDown: ((NSEvent) -> Void)?
    /// Is there a tree row under this SCREEN point? (PanelHost's live
    /// row-rect reverse lookup.) nil-safe: no probe = treat as row.
    var rowProbe: ((NSPoint) -> Bool)?
    /// First-mouse delivery for the BLANK area below the last row.
    ///
    /// AppKit asks the HIT view's `acceptsFirstMouse` before delivering a
    /// click to a non-key window of an inactive app; SwiftUI's rows answer
    /// yes (row clicks reach the passive panel — the R12 wake), but the
    /// internal scroll view under the blank area answers no, so a blank
    /// click on a passive panel was dropped BEFORE `sendEvent` — even a
    /// local monitor never saw it (measured in the capsule VM, 2026-08-11).
    /// Claiming the blank hit makes AppKit ask US, and we say yes.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let winPt = superview?.convert(point, to: nil)
        if let winPt, let window,
           let probe = rowProbe,
           !probe(window.convertPoint(toScreen: winPt)),
           super.hitTest(point) != nil {
            return self
        }
        return super.hitTest(point)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func rightMouseDown(with event: NSEvent) {
        guard let onRightMouseDown else { return super.rightMouseDown(with: event) }
        onRightMouseDown(event)
    }

    // The blank area below the last row is a panel-move handle (see
    // `routeTreeMouseDown`), so it shows the band's open-hand cursor
    // (t-yr1j follow-up). Division of authority: rows belong to sill's
    // pointer affordances (link / grab — never touched here, not even to
    // reset, or every mouseMoved would fight sill's hover cursor), the
    // `PanelHost.resizeBand` edge sliver belongs to the OS resize cursor,
    // and only the remaining blank gets the hand. Exit restores the arrow.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited,
                      .inVisibleRect],
            owner: self))
    }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard let window, let probe = rowProbe else { return }
        let loc = event.locationInWindow
        guard let content = window.contentView?.bounds else { return }
        let band = PanelHost.resizeBand
        let inResizeBand = loc.x < band || loc.x > content.width - band
            || loc.y < band
        if !inResizeBand, !probe(window.convertPoint(toScreen: loc)) {
            NSCursor.openHand.set()
        }
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        NSCursor.arrow.set()
    }
}

/// The "Desktop N" band's hosting view and the band's gestures (see
/// `PanelHost.bandMouseDown`). The whole band is ONE handle with no SwiftUI
/// control inside it, so it claims every hit in its frame and accepts first
/// mouse: a click on a PASSIVE panel of an inactive facet must reach it, and
/// AppKit asks the HIT view first (the `TreeHostingView` lesson, measured in
/// the capsule VM 2026-08-11). The gestures stay AppKit events because they
/// hand off to AppKit: `performDrag(with:)` needs the mouse-down event, and
/// SwiftUI has no secondary click. Hover is a tracking area here, because it
/// also sets the cursor (`.activeAlways`: the panel is usually passive).
@MainActor private final class DesktopBandHostingView: NSHostingView<DesktopBandView> {
    var onMouseDown: ((NSEvent) -> Void)?
    var onRightMouseDown: ((NSEvent) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onMouseDown?(event) }
    override func rightMouseDown(with event: NSEvent) { onRightMouseDown?(event) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if event.trackingArea === hoverArea { onHoverChanged?(true) }
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if event.trackingArea === hoverArea { onHoverChanged?(false) }
    }
}
