// Top-level orchestrator. Wires:
//   - a ``WindowBackend`` (``FacetAdapterNative``, sole backend since v2.0.0)
//   - the tree view (the SwiftUI ``TreeContentView`` on its
//     ``TreeViewModel``) + its panel chrome (``PanelHost``)
//   - the grid view + its overlay lifecycle
//   - the event stream (``backend.events`` → AsyncStream Task →
//     debounced refresh) and a periodic poll fallback for backends
//     that don't emit
//   - ``AXTitles`` resolve to fill in titles the backend left blank
//   - the focus retry state machine (``Focus.withRetry`` /
//     ``Focus.assert``)
//   - keyboard-nav + search
//   - distributed-notification CLI IPC

import AppKit
import FacetCore
import FacetAccessibility
import FacetCapture
import FacetView
import ThemeKit
import FacetViewTree
import FacetViewGrid
import FacetViewRail

@MainActor
final class Controller: NSObject {

    let backend: any WindowBackend
    /// Mutable so `reloadConfig()` can swap in fresh values when
    /// the user edits config.toml (file watcher) or sends
    /// `facet --reload`. Always read through `effective*`
    /// accessors so clamping survives a typo'd reload.
    var config: FacetConfig
    /// The config.toml path this Controller reads (default install location,
    /// or an injected path in tests). `internal` so the config-persistence
    /// extension (Controller+ConfigPersistence.swift) can resolve the snapshot
    /// target against its directory.
    let configPath: String
    private var configWatcher: ConfigWatcher?
    let panelHost: PanelHost

    /// Phase δ: panel-side response to display reconfigure
    /// (resolution / hot-plug / lid / sleep wake). Lives here
    /// — not on the backend — because the panel is a view-layer
    /// concern; the backend has its OWN `DisplayChangeObserver`
    /// for the tile / anchor-rescue side. Two observers, each
    /// scoped to its layer.
    private var displayObserver: DisplayChangeObserver?

    /// t-s6qk: fast-path hide on a switch onto an UNMANAGED mac desktop.
    /// Controller-side twin of the adapter's `activeSpaceDidChange`
    /// observer — same two-observer layering as `displayObserver` (the
    /// adapter's drives the catalog swap; this one is view-only).
    private var spaceChangeToken: NSObjectProtocol?

    /// Latest workspaces snapshot, index-ascending (the backend's order — the
    /// one routing reads). Written only by ``apply``.
    var lastWorkspaces: [Workspace] = []
    /// `lastWorkspaces` in this mac desktop's session display order
    /// (`SectionOrder.applyWorkspaces`) — the grid's and the rail's input,
    /// one workspace cell each; the snapshot-on-show seed. The overview takes
    /// `[Workspace]`, not `[ProjectedSection]`: an isolate desktop's
    /// synthesized sections are tree-only, and on a workspace desktop
    /// `FilterProjection.project` maps the workspaces 1:1, so this list and
    /// `lastSections` keep the same order (t-rxke).
    private(set) var lastDisplayWorkspaces: [Workspace] = []
    /// EX-2: the last projected sections, refreshed every ``apply`` — the
    /// ordered `[ProjectedSection]` the tree renders and `facet section`
    /// addresses. Empty ⇒ section model off here ⇒ the tree degrades to the
    /// workspaces.
    var lastSections: [ProjectedSection] = []
    /// Whether the tree's last feed rendered config sections (vs the
    /// by-workspace degrade) — `treeDrop` gates the section-only commits
    /// (applyMove / reorderSection) on this. Set in `renderTree()`. The section
    /// LIST itself is resolved via `treeVM.renderedSections` (the emitted
    /// array aligned with the rows' group ordinals — query-safe by
    /// construction, which is what killed the facet-3 ordinal bug).
    var treeRenderIsSectionMode = false
    /// Whether the tree is rendering an ISOLATE desktop's synthesized sections
    /// (matched + optional holding). Their order is fixed, so chunk reorder is
    /// refused there — the AppKit tree refused it too, and the render swap had
    /// dropped that gate on the pointer path.
    var treeRenderIsIsolateDesktop = false
    /// The SwiftUI tree row under the pointer (sill `onHover` edge; nil on
    /// exit) — the preview overlays' hover source.
    var treeHoverID: TreeItemID?
    /// The live POINTER drag's source row, cached by `treeDropIsValid` (sill
    /// resolves every placement through it while a drag is up). `dropBand`
    /// hands the host only the TARGET, but the band's membership depends on
    /// what is being dragged — this is the missing half. Never cleared
    /// eagerly: sill stops consulting the band the moment the drag ends, so a
    /// stale value is unread.
    var treePointerDragSource: TreeItemID?
    /// Session-only, per-mac-desktop DISPLAY-ORDER override for the section
    /// list (the drag-to-reorder feature). Keyed by mac-desktop ordinal
    /// (`currentMacDesktopOrdinal() ?? -1`), value = ordered stable section
    /// ids (`"ws:<index>"` / `"section:<declOrder>:<label>"`). Applied to the
    /// PROJECTED result in `apply()` via `SectionOrder` so tree/grid/rail all
    /// reflect it; NEVER written to disk (config.toml stays read-only) and
    /// NEVER touches the backend (display-only — windows don't move). A
    /// relaunch resets to config order. See `SectionOrder` for the why
    /// (reorder the OUTPUT, not the input `[DesktopSection]`).
    var macDesktopSectionOrder: [Int: [String]] = [:]
    /// §E / t-j7ps: the session-only DISPLAY-LABEL override for an ISOLATE
    /// DESKTOP's matched section — keyed by mac-desktop ORDINAL alone, exactly
    /// like `isolateMatchOverride` below (an isolate desktop has exactly one
    /// matched section, so there is no id to key on).
    ///
    /// ⚠️ Ordinal-keyed is not a style choice, it is the fix. It USED to be
    /// keyed by the section's stable id — and the matched section's id is
    /// `"section:0:\(label)"`, with the CONFIG label baked in. Rename the label
    /// and the id changes; the id-keyed override stops matching itself; the
    /// rename evaporates on the next reconcile. That desync ALREADY happened
    /// once (see `isolateMatchOverride`'s note — it was born from exactly this).
    /// The ordinal is the one handle a rename cannot move.
    ///
    /// Applied to the PROJECTED OUTPUT at the single seam in `apply()` (via
    /// `applyIsolateLabelOverride`), never fed into the projection's input — the
    /// same reason. Never touches the backend: a label moves no windows, so
    /// unlike `match` there is no `setIsolateLabel` and there must not be one.
    ///
    /// Persisted via the snapshot (`ConfigSnapshot.Overrides.isolateLabel` →
    /// `[desktop.N] label`) on the SAME terms as `match`: only with `[config]
    /// export-path` set, and only promoted onto config.toml at the next launch
    /// with `auto-promote`. Session-only otherwise. Reset on relaunch, NOT on
    /// `facet reload` — but a config edit to that desktop's `label` DOES drop it
    /// (see `reloadConfig`), or the snapshot would re-bake the forgotten override
    /// and auto-promote would revert the user's hand edit.
    ///
    /// A workspace label lives in the catalog (`workspaceNames`), so a workspace
    /// rename routes to `renameWorkspace` and never lands here.
    var isolateLabelOverride: [Int: String] = [:]
    /// t-ec9s (D6): the session-only runtime `match` override for a ISOLATE DESKTOP,
    /// keyed by mac-desktop ORDINAL alone (an isolate desktop holds exactly one lens,
    /// so there is no section id to key on). This is the SINGLE effective-match
    /// source for the isolate desktop: `setSectionMatch` writes it here AND pushes
    /// the SAME value to the adapter (`bk.setIsolateMatch`, also ordinal-
    /// keyed), so the tree projection (`override ?? config.desktopIsolate.match`)
    /// and the physical park (`applyIsolatePark`) can never diverge — the earlier
    /// desync (id-keyed display override vs ordinal-keyed adapter override) came
    /// from editing the desktop `label`, which changed the id but not the ordinal.
    /// SESSION-ONLY: not persisted to the snapshot (an isolate desktop is a single
    /// `[desktop.N]` table, and the snapshot writer only edits `[[desktop.N.
    /// section]]` array elements — the `[desktop.N] match=` write path is a
    /// follow-up, t-ec9s). Reset on relaunch, NOT on `facet reload`.
    var isolateMatchOverride: [Int: String] = [:]
    /// The mac desktop's declared sections for `ordinal`. EVERY Controller-side
    /// section read goes through this ONE seam so the section-id `declOrder`
    /// agrees with what the `apply()` projection minted (`FilterProjection`
    /// enumerates the SAME list) — the guard against a second, stale section
    /// SSOT. `nil` ordinal → empty (the config selector keys off the ordinal).
    func desktopSections(forOrdinal ordinal: Int?) -> [DesktopSection] {
        config.desktopSections(forMacDesktopOrdinal: ordinal)
    }
    /// Active-WS index at the previous ``apply`` — lets the
    /// event-driven preview refresh spot a workspace switch (the
    /// snapshot frame is switch-stable by design, so an index change is
    /// the only reliable signal that windows were parked / unparked).
    private var prevActiveWSIndex: Int?
    /// The TREE panel is user-hidden (`--hide tree` / `--toggle tree`, and
    /// the agent-only boot state). Says nothing about the grid or the rail,
    /// and gates only the tree render in `apply()` — never the `facet query`
    /// files (t-qwn7).
    var userHidden = false
    // MARK: - Per-surface palettes (PR-B)

    /// Each painted surface owns its resolved palette, driven by the
    /// config keys `[tree]/[grid]/[rail].theme` (`""` / unset = inherit
    /// `[theme]`). The box is the shared, mutable handle so that surface's
    /// whole chrome reads one palette and updates together on a re-theme
    /// (hot-reload, `--theme`) or a 30 Hz animator tick.
    let treePaletteBox = PaletteBox(resolve(.terminal))
    let gridPaletteBox = PaletteBox(resolve(.terminal))
    let railPaletteBox = PaletteBox(resolve(.terminal))
    /// Concrete theme name per surface — `random` is resolved to a real
    /// theme ONCE per config load (not per frame); drives the animator.
    var treeThemeName = "terminal"
    var gridThemeName = "terminal"
    var railThemeName = "terminal"
    /// The pre-random-roll SOURCE each surface last resolved from (the
    /// `--theme` override, or its per-view effective theme). A hot-reload
    /// re-resolves only the surfaces whose source changed, so saving an
    /// unrelated key never re-rolls a `random` surface or snaps a running
    /// color-cycle back to phase 0.
    var treeSource = ""
    var gridSource = ""
    var railSource = ""
    /// Active `facet --theme` session override (nil = follow config).
    /// Persists across hot-reloads until the user edits a theme key (then
    /// config wins) or issues another `--theme`.
    var themeOverride: String?
    private var themeFXTimer: Timer?
    /// Per-surface theme-cycle phase (0…1). Only animatable surfaces
    /// (rainbow / chomp + `[theme].color-cycle-ms`) advance theirs.
    var treeFXPhase: CGFloat = 0
    var gridFXPhase: CGFloat = 0
    var railFXPhase: CGFloat = 0
    /// Whether `[tree] line-pets` is active (after typo validation). The
    /// theme-FX timer keeps running while this is true so the tree can
    /// animate its pets even on a non-cycling theme.
    private var petsActive = false

    /// Last surfaced operational error (e.g. out-of-range workspace
    /// switch, no-focused-window window move). Held in-memory and
    /// folded into the next `writeStatus()` snapshot so `facet
    /// status` can surface it to the user. Single-slot — newest
    /// overwrites — keeps the status output bounded.
    private var lastError: String?
    /// Last `FilterProjection` diagnostics logged for the section/lens
    /// model (PR5). `apply()` runs the projection every refresh, but the
    /// diagnostics (malformed lens `match`, surplus workspace section) depend
    /// only on the static config — so log them once per change, not once per
    /// frame.
    private var loggedSectionDiagnostics: [String] = []

    /// Whether `apply()` has rendered at least once, and the mac-desktop
    /// ordinal it last rendered — together they detect a mac-desktop swap. The
    /// first render only records the ordinal (no reset).
    var hasRenderedMacDesktop = false
    var lastRenderedMacDesktopOrdinal: Int?
    /// Leading-edge debounce flag for `requestRefresh`: coalesces a
    /// burst of backend events into a single `refresh()` within
    /// `refreshDebounce`. Set on the first event, cleared when the
    /// debounced refresh fires. Main-actor confined. (Grip-drag
    /// protection is separate — it lives in `refresh()` via the
    /// `realWindowDrag?.inProgress` gate.)
    private var refreshPending = false
    /// t-hdxb B3: leading-edge debounce flag for `markConfigDirty` —
    /// coalesces a burst of session edits (rename → match → layout → tag)
    /// into one snapshot export within `configExportDebounce`. Main-actor
    /// confined, mirrors `refreshPending`. The wider window (vs `refreshDebounce`)
    /// also lets an async backend rename / layout round-trip settle into
    /// `lastWorkspaces` before the snapshot reads it.
    var configDirtyPending = false
    /// t-hdxb B3: set when a `markConfigDirty` arrives while an export is
    /// already armed. The armed export, instead of firing, RE-ARMS one more
    /// debounce cycle — so the snapshot is read only AFTER the trailing edit's
    /// async backend round-trip has reconciled into `lastWorkspaces`. Without
    /// this, a rename/layout/tag edit landing late in the window would be
    /// snapshotted stale (and, being the last edit, never re-exported).
    var configDirtyRedo = false
    /// `--view tree --loading MS` skeleton hold timer (see
    /// `showLoading` in Controller+CLIDispatch.swift). Lives here —
    /// extensions can't hold stored properties.
    var loadingTimer: Timer?
    /// A `--loading` show wants to enter keyboard nav once the skeleton
    /// gives way to real content. `--view tree` (no loading) calls
    /// `enterActive` synchronously, but the `--loading` branch returns
    /// before it so the skeleton never steals key mid-mac-desktop-switch
    /// (#311). Deferring the activate to the skeleton→content transition
    /// (= the switch has settled) restores keyboard nav for the chord
    /// `--view tree --loading` path without the mid-switch focus grab the
    /// old `--active`+`--loading` loud-error guarded against. Consumed
    /// once in `apply()`. Memory: [[facet-per-native-space-ws]].
    var loadingWantsActive = false
    /// The `--loading` skeleton's hold: up from `showLoading` until an
    /// `apply()` shows the tree something new (or the timer above caps it).
    /// `PanelHost` paints whatever this says.
    var loadingSkeleton = LoadingSkeleton()

    // MARK: - Preview (hover overlay + grid thumbnails)

    let previewPool = PreviewOverlayPool()
    /// The capture port (`WindowCapturing`, FacetCore) — always present.
    /// The sole implementation (`SCKWindowCapture`, ScreenCaptureKit) is
    /// built once in `init`; capture call sites use it unconditionally.
    let winPreview: any WindowCapturing
    var previewTimer: Timer?
    var thumbnailTimer: Timer?
    var thumbnailTimerInterval: TimeInterval?

    // MARK: - Real-window DnD (Frame C)

    /// Global mouse monitor that turns a drag of a tiled window onto
    /// another into a swap / insert. Installed once at start, lives the
    /// whole session. See `installRealWindowDrag` (RealWindowDrag.swift).
    var realWindowDrag: RealWindowDragMonitor?
    /// Live prediction overlay shown during a real-window drag (PR-3).
    let dndOverlay = DndPredictionOverlay()
    /// One prediction round-trip at a time — throttles the per-move
    /// `predictedDropFrames` requests to the backend's response rate.
    var dndPredictionInFlight = false

    /// Live real-window RESIZE follow (Frame C feature 2). The gesture shares the
    /// DnD monitor; these track the resize half. `liveGestureIsResize`
    /// latches once a tick classifies the drag as a resize, so the move
    /// drop-overlay stays hidden for the rest of the gesture;
    /// `liveResizeLastFrame` feeds the per-tick dead-zone; the in-flight
    /// flag gates one neighbour-write at a time (self-regulating the
    /// cadence to the apply rate). See `liveDragTick` /
    /// `resolveLiveDragEnd` (RealWindowDrag.swift).
    var liveGestureIsResize = false
    var liveResizeLastFrame: CGRect?
    var liveResizeInFlight = false
    /// Was the PREVIOUS tick classified as a resize? A drag is only
    /// latched to resize once TWO consecutive ticks see the size changed,
    /// so a single-frame OS size blip during a title-bar move (display
    /// clamp / app self-resize) can't latch resize or write a stray ratio.
    /// The in-flight gate serialises ticks, so this reads consistently.
    var liveResizePrevResized = false

    var gridOverlay: ShellPanel?
    var gridVM: GridViewModel?
    /// The `NSHostingView` rendering the SwiftUI grid — kept as a plain
    /// `NSView` for coordinate conversion + `snapshotRegion` (commit zoom).
    var gridHosting: NSView?
    var gridKbMonitor: Any?
    var gridMouseMonitor: Any?
    /// Remembered while the grid is up so we can restore exactly the
    /// pre-show visibility state on dismiss.
    var treeWasHidden = false
    var isGridVisible: Bool { gridOverlay != nil }

    // MARK: - Workspace rail (bottom overview bar)

    var railOverlay: ShellPanel?
    var railVM: RailViewModel?
    /// The `NSHostingView` rendering the SwiftUI rail — kept as a plain
    /// `NSView` for coordinate conversion + `snapshotRegion` (commit zoom
    /// + the browse crossfade).
    var railHosting: NSView?
    /// Local key monitor for the rail's browse / overview verbs while it's up.
    var railKbMonitor: Any?
    /// Local scroll-wheel monitor (⑦) — rotates the carousel while the
    /// rail is up. A monitor (not an NSView override) so it fires for the
    /// nonactivating panel, exactly like `railKbMonitor`.
    var railScrollMonitor: Any?
    /// Pointer bookkeeping + right-click catch (mirrors `gridMouseMonitor`).
    var railMouseMonitor: Any?
    var isRailVisible: Bool { railOverlay != nil }

    // MARK: - Active mode (kb-nav)

    /// The tree is in keyboard nav (active mode): `enterActive` turns it on;
    /// `exitActive`, or a key loss nobody asked for (a mac-desktop switch),
    /// turns it off. While off, a click on the tree wakes nav instead of
    /// acting (R12), and the tag / rename editors activate facet themselves.
    var treeKbNav = false
    private var kbMonitor: Any?
    /// Frontmost app at the moment ``enterActive`` was called, so
    /// ``exitActive(restore: true)`` can hand focus back.
    var prevApp: NSRunningApplication?
    /// The tag editor and the section editor share one slot (`presentEditor`):
    /// which editor generation owns it, and whether opening it flipped facet
    /// to a regular, active app (the tree was passive), so `finishEditor`
    /// knows what to undo.
    var editorSlot = EditorSlot()

    // MARK: - Subscription / polling

    private var eventTask: Task<Void, Never>?
    private var errorTask: Task<Void, Never>?
    private var pollTimer: Timer?
    /// One-shot guard so the graceful restore (mechanism ①) runs once
    /// even if `applicationShouldTerminate` is entered more than once.
    private var isQuitting = false
    /// Catches backends that don't emit events for some changes
    /// (workspace renames, layout-mode switches via external CLI).
    private let pollInterval: TimeInterval = 2.0
    /// Debounce window for event-driven refreshes — coalesces a
    /// burst of events into a single backend query.
    private let refreshDebounce: TimeInterval = 0.05
    /// t-hdxb B3: debounce window for the config auto-export snapshot.
    /// Wide enough to coalesce a rename→match→layout burst AND to let an
    /// async backend round-trip land in `lastWorkspaces` first.
    let configExportDebounce: TimeInterval = 0.75

    init(backend: any WindowBackend,
         config: FacetConfig,
         configPath: String = FacetConfig.defaultPath)
    {
        self.backend = backend
        self.config = config
        self.configPath = configPath
        self.panelHost = PanelHost(paletteBox: treePaletteBox)
        self.winPreview = SCKWindowCapture()
        super.init()
        // PR-B: each surface's chrome shares its box. Tree chrome is wired
        // inside PanelHost.init; the Controller-owned tree overlays get the
        // tree box here. Grid / rail views get their boxes at build time.
        dndOverlay.paletteBox = treePaletteBox
        previewPool.paletteBox = treePaletteBox
        panelHost.handleBar.onResetGeometry = { [weak self] in
            self?.resetPanelGeometry()
        }
        panelHost.handleBar.onContextMenu = { [weak self] scr in
            self?.showDesktopMenu(at: scr)
        }
        // facet-3: the sill field's onChange IS the live filter (fires per
        // keystroke, IME composition included — marked text live-filters like
        // the old NSTextField delegate did).
        panelHost.searchBar.onChange = { [weak self] q in
            self?.setTreeQuery(q)
        }
        // Keep kbNav in sync with the panel's key status. The panel
        // only becomes key via explicit kb-nav entry (`enterActive` →
        // makeKey); a plain tree-row click no longer grabs key (that
        // would break same-app focus — see KeyablePanel). So this now
        // fires on the kb-nav enter/exit, not on every click.
        panelHost.onKeyChanged = { [weak self] isKey in
            self?.handlePanelKeyChange(isKey: isKey)
        }
        // #66 activation for the SwiftUI tree (t-tsxg Task 12): a row click
        // routes through the ONE helper (Enter shares it — Task 10).
        panelHost.onActivateRow = { [weak self] id in
            self?.activateTreeRow(id)
        }
        // facet-2: mouse drops from the sill drag gesture; the host-driven
        // keyboard lift commits through the SAME route (handleKbKey).
        panelHost.onDropRow = { [weak self] ctx, target in
            self?.treeDrop(ctx, target)
        }
        // …and the pre-validation twin, so sill only ever OFFERS placements the
        // commit accepts (t-6r5m / ledger M4: illegal drops used to advertise
        // themselves as legal and then no-op silently).
        panelHost.dropIsValidRow = { [weak self] ctx, target in
            self?.treeDropIsValid(ctx, target) ?? false
        }
        // Lift veto (t-63h2 / t-jzbf): a holding row is display-only — the
        // old tree bailed before the ghost ever showed; sill's seam restores
        // exactly that (click / hover stay alive, unlike `isDisabled`).
        panelHost.dragSourceIsValidRow = { [weak self] id in
            !(self?.panelHost.treeVM.isHoldingRow(id) ?? false)
        }
        // Section-band drop affordance (t-fp94): the commit is section-
        // granular (window move / workspace swap), so the affordance paints
        // the destination SECTION as an area — a chunk reorder keeps its
        // insertion line ([] falls back).
        panelHost.dropBandRow = { [weak self] target in
            self?.treeDropBand(target) ?? []
        }
        // Blank-space click below the last row: wake keyboard nav when
        // passive (the row-less R12 twin — rows wake in `activateTreeRow`).
        // The cursor seeds from selection-or-first; there is no row to park on.
        panelHost.onBlankMouseDown = { [weak self] in
            guard let self, !self.treeKbNav else { return }
            self.enterActive()
            self.previewTargetChanged()
        }
        // Right-click on a row → the same context menus as `m`, anchored at
        // the click. Works on a PASSIVE panel (no focus steal) — the mouse
        // path the render swap had dropped.
        panelHost.onRowRightClick = { [weak self] id, scr in
            guard let self, let row = self.panelHost.treeVM.row(id) else { return }
            self.showTreeRowMenu(row, at: scr)
        }
        // Hover → thumbnail previews.
        panelHost.onHoverRow = { [weak self] id in
            self?.treeHoverID = id
            self?.previewTargetChanged()
        }
        applyBorderFromConfig()
        resolveSurfacePalettes()      // PR-B: seed all three boxes from config
        // PanelHost.init painted its bg / border / vibrancy layers from the
        // box's terminal seed; re-apply now that the tree box holds the
        // configured theme so the first frame is correct.
        panelHost.applyTheme()
        updateThemeAnimator()
        seedTreeGeometry()
        applyPetsFromConfig()
    }

    /// Seed the tree panel's geometry from `[tree]` config (pos-x /
    /// pos-y / width / height — all four required). Called at startup +
    /// on hot-reload; when set it re-pins the panel (config is
    /// authoritative). Runtime drags / CLI geom are session-only, so a
    /// reload snaps back to the config geometry. No `[tree]` geometry →
    /// no-op (the built-in default, or the current session position,
    /// stands).
    private func seedTreeGeometry() {
        if let g = config.effectiveTreeGeometry {
            panelHost.setExplicitFrame(g)
        }
    }

    /// Push the config's `[border]` effect onto the panel. Called at
    /// startup + on hot-reload. "off" falls back to the theme-accent
    /// border; a named effect paints its steady neon color + glow.
    func applyBorderFromConfig() {
        let e = config.effectiveBorderEffect
        let g = config.effectiveBorderGlow
        let w = config.effectiveBorderWidth
        let cs = config.effectiveBorderCycleSeconds
        // Explicitly setting `[border] cycle-seconds` also opts a
        // non-rainbow effect into a continuous color cycle (⑧).
        let cc = config.borderColorCycleMs != nil
        let mn = config.effectiveBorderMinWidth
        let mx = config.effectiveBorderMaxWidth
        panelHost.applyBorder(effectName: e, glow: g, width: w,
                              cycleSeconds: cs, cycleColors: cc, minWidth: mn, maxWidth: mx)
        // The grid + rail borders (when their overlay is up) —
        // reconfigure on a hot-reload too.
        gridVM?.applyBorder(effectName: e, glow: g, width: w,
                            cycleSeconds: cs, cycleColors: cc, minWidth: mn, maxWidth: mx)
        railVM?.applyBorder(effectName: e, glow: g, width: w,
                            cycleSeconds: cs, cycleColors: cc, minWidth: mn, maxWidth: mx)
    }

    /// True while ANY of facet's own keyable sibling editors holds key (the
    /// tag-edit checklist or the section-rename field). Used by
    /// `handlePanelKeyChange` to distinguish "the tree handed key to our own
    /// editor" (keep kbNav alive — `finishEditor` re-keys on close) from a
    /// genuine involuntary key loss (a mac-desktop switch). Add every future
    /// keyable editor here so the #66 hand-back invariant can't silently
    /// regress.
    private var anyKeyableEditorOpen: Bool {
        TagEditPanel.shared.isOpen || SectionRenamePanel.shared.isOpen
    }

    private func handlePanelKeyChange(isKey: Bool) {
        if isKey {
            Log.debug("panelKey gained (kbNav=\(treeKbNav))")
            if !treeKbNav {
                treeKbNav = true
                previewTargetChanged()
            }
        } else {
            // The tag-edit checklist (R10) — or the section-rename editor (E2)
            // — just took key — its own panel is now key, so the tree resigned.
            // Don't tear down kbNav: it's a hand-off to our own keyable editor,
            // not a focus loss. `finishEditor` re-keys the tree on close,
            // resuming nav. Without this guard the tree would self-destruct nav
            // the moment the editor opened. Every keyable sibling editor must be
            // listed here, so they share one helper (the next one can't silently
            // regress this #66 invariant).
            if anyKeyableEditorOpen { return }
            // Drop kbNav. If we got here via the kb-nav exitActive
            // path, kbNav is already off and there is nothing to do.
            if treeKbNav {
                // Reaching here with kbNav STILL set is an INVOLUNTARY key loss
                // (a deliberate exitActive clears kbNav first — so a row-click /
                // Enter never lands here, #66). A mac-desktop switch is the
                // common trigger: the OS strips key from the shared
                // `.canJoinAllSpaces` panel. Settle CLEANLY to passive (R12 /
                // Tommy: facet must NOT auto-grab focus on a switch).
                Log.debug("panelKey lost (kbNav-active) → passive")
                treeKbNav = false
                panelHost.isSearching = false    // search dies with nav
                // Fold the SwiftUI nav state like `exitActive` does — this
                // branch used to drop only kbNav, so an involuntary loss
                // mid-search left the tree FILTERED with the band gone
                // (S1, measured in the capsule VM 2026-08-11: no hint the
                // filter was active) and kept a live lift / cursor around.
                panelHost.treeVM.clearCursor()
                panelHost.treeVM.cancelDrag()
                panelHost.treeVM.setQuery("")
                previewTargetChanged()
                panelHost.layout()
                // Fully relinquish key, not just kbNav: otherwise `wantsKey`
                // lingers true and the passive panel re-grabs key on the next OS
                // activation cycle (e.g. switching desktops back), thrashing key
                // on/off. A later explicit summon (`--view tree` → enterActive →
                // makeKey) re-arms `wantsKey`. (R12: removing the lingering
                // wantsKey is what stopped the post-switch focus storm.)
                panelHost.resignKey()
                // You leave nav by losing key — clicking another app or
                // pressing Enter on a window (ESC no longer exits; it stays
                // in the tree). So this is now the sole revert path for that
                // case: drop facet back to .accessory so no Dock icon /
                // Cmd-Tab entry lingers after a click-away / window-activate.
                if NSApp.activationPolicy() == .regular {
                    NSApp.setActivationPolicy(.accessory)
                }
                prevApp = nil
            }
        }
    }

    /// Start the controller: subscribe to backend events, schedule
    /// the fallback poll, run an initial refresh. Idempotent only
    /// in the sense that calling it twice will leak the previous
    /// event task — don't.
    func start() {
        Log.debug("controller start")
        logConfigWarnings()
        eventTask = Task { [weak self] in
            guard let self else { return }
            for await _ in self.backend.events {
                await MainActor.run { self.requestRefresh() }
            }
        }
        // Adapter error stream → lastError slot in facet query.
        // De-dupe against the *Controller's current* lastError so:
        //  - a long stream of identical recurring-fault messages
        //    still collapses (they all match the live slot, skip).
        //  - but if another path (e.g. dispatch setError) has
        //    overwritten the slot in the meantime, a subsequent
        //    identical adapter message gets through and restores
        //    the recurring fault as the visible one.
        //
        // Previous version used a local `var last` here, which
        // kept dedupe-state out of sync with the real lastError
        // — once a dispatch error overwrote the slot, the
        // backend's still-recurring error stayed silenced forever.
        errorTask = Task { [weak self] in
            guard let self else { return }
            for await msg in self.backend.errors {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    if let cur = self.lastError,
                       cur.hasPrefix(msg) { return }
                    self.setError(msg)
                }
            }
        }
        pollTimer = Timer.scheduledTimer(
            withTimeInterval: pollInterval, repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        rescheduleThumbnailTimer()
        installCLIControl()
        writeStatus([])     // touch the files so `facet query` /
        writeQuery()        // `facet query --windows` work even before
                            // the first backend reply
        installConfigWatcher()
        installDisplayObserver()
        installSpaceChangeObserver()
        installRealWindowDrag()
        refresh()
    }

    // NOTE: facet deliberately does NOT intercept SIGTERM / SIGINT. An
    // earlier version SIG_IGN'd them and funnelled to a graceful restore;
    // that made the process UNKILLABLE by SIGTERM whenever the graceful
    // path stalled (`./stop.sh` / `brew services stop` / launchd send
    // SIGTERM with no SIGKILL escalation). Graceful restore (mechanism ①)
    // therefore fires only on `NSApp.terminate` — i.e. `facet --quit`
    // and Cmd+Q (via `FacetAppDelegate.applicationShouldTerminate`).
    // `kill` / crash leave parked windows in the corner; mechanism ②
    // (auto-heal on desktop switch) and `facet --rescue` recover those.

    /// Restore every anchor-parked window to its exact pre-park position,
    /// then hard-exit the process (mechanism ① on `--quit` / Cmd+Q). The
    /// caller (`FacetAppDelegate`) returns `.terminateCancel` and lets
    /// THIS own termination via `exit(0)` — the `.terminateLater` /
    /// `reply(toApplicationShouldTerminate:)` dance proved unreliable for
    /// this `.accessory` app (the reply never terminated it), so we exit
    /// explicitly instead.
    ///
    /// Stops the refresh sources (nothing re-parks mid-restore), runs the
    /// backend restore on `cliQueue` (the catalog serialization point) so
    /// it can't race a poll-reconcile, then `exit(0)`. Restore reads only
    /// recorded origins (no NSScreen), and the main run loop stays free,
    /// so the `cliQueue` hop can't deadlock (window-rescue plan R2). A
    /// global-queue deadman guarantees exit within 2 s even if `cliQueue`
    /// wedges — facet must ALWAYS terminate on quit. Idempotent via
    /// `isQuitting`.
    func restoreParkedThenExit() {
        guard !isQuitting else { return }
        isQuitting = true
        Log.debug("controller: graceful quit — restoring parked windows then exit")
        pollTimer?.invalidate()
        eventTask?.cancel()
        errorTask?.cancel()
        // Deadman on a GLOBAL queue (not main / not cliQueue) so a wedged
        // catalog queue or blocked main run loop can't make facet
        // unkillable on quit.
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { exit(0) }
        let bk = backend
        cliQueue.async {
            bk.restoreAllParked()
            exit(0)
        }
    }

    /// Spin up the FS watcher on ~/.config/facet/config.toml so
    /// edits land without requiring `facet --reload`. Both the
    /// watcher (A path) and the DNC `reload` command (B path)
    /// converge on `reloadConfig()`.
    private func installConfigWatcher() {
        configWatcher = ConfigWatcher(path: configPath) {
            [weak self] in
            MainActor.assumeIsolated { self?.reloadConfig() }
        }
        configWatcher?.start()
    }

    /// Phase δ: panel-side reconfigure handler. Fires once
    /// 0.5 s after the OS settles on a new display layout;
    /// `PanelHost.handleDisplayReconfigure` validates the
    /// persisted panel rect against the new screen state and
    /// snaps if needed.
    private func installDisplayObserver() {
        let obs = DisplayChangeObserver { [weak self] in
            self?.panelHost.handleDisplayReconfigure()
        }
        displayObserver = obs
        obs.start()
    }

    /// t-s6qk: hide the `.canJoinAllSpaces` tree the moment a mac-desktop
    /// switch lands on an UNMANAGED desktop. The regular hide — `apply()`'s
    /// empty guard — waits for the adapter's `.refreshNeeded` → cliQueue AX
    /// re-enumeration round-trip (several hundred ms), during which the
    /// previous desktop's tree sits visible on a desktop facet is hands-off
    /// about. macOS gives no pre-switch hook (memory
    /// facet-per-native-space-ws), so notification time is the earliest
    /// possible hide; the destination ordinal is readable synchronously via
    /// read-only SkyLight. The slow path still runs and re-hides
    /// (idempotent); returning to a managed desktop re-shows via `apply()`.
    /// `userHidden` stays untouched — this is a positional hide, not a user
    /// choice, exactly like the empty guard's.
    private func installSpaceChangeObserver() {
        spaceChangeToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hideTreeIfUnmanagedMacDesktop()
            }
        }
    }

    /// See ``installSpaceChangeObserver``. Grid / rail are deliberately NOT
    /// hidden here — the empty guard they'd mirror doesn't hide them either
    /// (symmetry with the slow path, not a new policy).
    private func hideTreeIfUnmanagedMacDesktop() {
        guard panelHost.isVisible else { return }
        let ordinal = currentMacDesktopOrdinal()
        guard !config.isMacDesktopManaged(ordinal: ordinal) else { return }
        Log.debug("space-switch fast-path: unmanaged mac desktop "
            + "\(ordinal.map(String.init) ?? "nil") → hide tree")
        panelHost.hide()
    }

    /// Re-read config.toml and apply whatever changed. Idempotent:
    /// calling it when nothing has changed is harmless (the
    /// effective-accessor values are equal, the conditional
    /// applyThemeOverride / writeStatus calls become no-ops).
    ///
    /// Reload-on (memory facet-cli-surface N11):
    ///   - theme           → applyThemeOverride live
    ///   - preview-mode    → next hover-preview reads the new value
    ///   - [workspaces]    → reflected in writeStatus (the live
    ///                       data-model overlay onto facet
    ///                       workspaces lands at Phase α impl)
    ///   - backend config  → `backend.updateConfig` pushes the fresh
    ///                       value so gaps / animation / layout-default /
    ///                       exclusion-rules / grouping hot-reload
    /// Reload-off (intentionally — restart required):
    ///   - [[desktop.N.section]] workspace count / layout — the catalog set is
    ///     seed-once / runtime-authoritative (config is the read-only
    ///     seed); a reload won't clobber runtime add/remove/rename.
    /// t-5312: does a live `--match` override still RESOLVE under a fresh
    /// `[alias]` table? Only the alias verdicts count as stale — a `nil`
    /// (no override) trivially passes, and `.malformed` / `.unknownField`
    /// can't newly appear on a config edit (the override was vetted at set
    /// time and the alias table doesn't change field names).
    private func classifiesOK(_ predicate: String?,
                              aliases: [String: String]) -> Bool {
        guard let predicate else { return true }
        switch classifyMatchPredicate(predicate, aliases: aliases) {
        case .undefinedAlias, .aliasCycle: return false
        case .ok, .unknownField, .malformed: return true
        }
    }

    func reloadConfig() {
        let fresh = FacetConfig.load(path: configPath)
        let oldTheme = config.effectiveTheme
        let oldPrev = config.effectiveTreePreviewMode
        // PR-B: snapshot the per-view effective themes so we can tell a
        // deliberate theme edit (→ a live `--theme` override yields to
        // config) from an unrelated save (→ the override survives).
        let oldThemes = [config.effectiveTreeTheme,
                         config.effectiveGridTheme,
                         config.effectiveRailTheme]
        // A config edit to an isolate desktop's `match` (or dropping its lens-ness)
        // drops that ordinal's live `--match` override — config becomes source
        // of truth again, exactly like the theme-key precedent below. An
        // unrelated save keeps the override (a label-only edit must not reset
        // a live retarget). Without this, the snapshot export (t-sgqk) would
        // re-bake the forgotten override into a NEWER snapshot and auto-promote
        // would silently revert the user's hand edit at the next launch.
        // t-5312 adds a second staleness source: an override referencing a
        // filter alias whose `[alias]` entry the edit removed (or broke).
        // Config's own `match` gets the same protection by the DROP at decode
        // (the whole desktop disappears), but an override lives outside the
        // config — left in place it would eval to never-match, and on an
        // isolate desktop never-match means anchor-park EVERYTHING. Reverting
        // to the (freshly re-vetted) config match is the hands-off answer.
        let staleIsolateOrdinals = isolateMatchOverride.keys.filter { ord in
            config.desktopIsolate(ordinal: ord)?.match
                != fresh.desktopIsolate(ordinal: ord)?.match
                || !classifiesOK(isolateMatchOverride[ord],
                                 aliases: fresh.effectiveFilterAliases)
        }
        // …and the same for the LABEL (t-j7ps). REQUIRED, not a nicety: without
        // it a hand-edit to `[desktop.N] label` leaves the old session override
        // live, the snapshot export re-bakes it into a NEWER snapshot, and
        // auto-promote silently reverts the user's edit at the next launch. The
        // hand edit must win — that is the whole contract of the mtime guard.
        let staleIsolateLabelOrdinals = isolateLabelOverride.keys.filter { ord in
            config.desktopIsolate(ordinal: ord)?.label
                != fresh.desktopIsolate(ordinal: ord)?.label
        }
        // A hand-edit that changes a mac desktop's TYPE (workspace ⇄ lens) is
        // OUT OF SCOPE for hot-reload: the per-mac-desktop WorkspaceCatalog is
        // seeded once and never re-seeded (session-authoritative, like the
        // documented "[[desktop.N.section]] workspace count needs a restart"
        // rule). Half-applying just the type gate while the catalog stays stale
        // would strand windows (workspace→lens leaves inactive-workspace windows
        // parked in the corner, unreachable while lens blocks WS switching) or
        // show the wrong set (lens→workspace keeps the isolate desktop's single workspace).
        // Rather than silently half-apply, say so LOUD so the user restarts to
        // pick it up (Fail-Fast; the live layout is left untouched). t-63h2.
        for ord in config.desktopTypeFlips(against: fresh) {
            Log.line("config: [desktop.\(ord)] type changed "
                + "\(config.desktopType(ordinal: ord)?.rawValue ?? "none") → "
                + "\(fresh.desktopType(ordinal: ord)?.rawValue ?? "none") — "
                + "restart facet to apply (hot-reload keeps the current layout)")
        }
        config = fresh
        backend.updateConfig(fresh)   // hot-reload the backend's copy
        for ord in staleIsolateLabelOrdinals {
            isolateLabelOverride.removeValue(forKey: ord)
            Log.debug("reload: dropped stale isolate label override for desktop \(ord)")
        }
        for ord in staleIsolateOrdinals {
            isolateMatchOverride.removeValue(forKey: ord)
            // Revert the adapter's park-side copy through the same seam the
            // set went through, so tree display + physical park/tile stay in
            // lock-step on the (fresh) config match.
            runBackendCommand { bk in
                bk.setIsolateMatch("", ordinal: ord); return nil
            }
            Log.debug("reloadConfig: [desktop.\(ord)] match edited — "
                + "dropped the session --match override")
        }
        logConfigWarnings()
        applyBorderFromConfig()
        seedTreeGeometry()
        applyPetsFromConfig()
        let newTheme = config.effectiveTheme
        let newPrev = config.effectiveTreePreviewMode
        Log.debug("reloadConfig: theme=\(oldTheme)→\(newTheme) "
            + "preview-mode=\(oldPrev)→\(newPrev)")
        // PR-B: re-resolve all three surface palettes. resolveSurfacePalettes
        // re-rolls only the surfaces whose source changed, so an unrelated
        // save won't jump a running color-cycle. A theme-key edit drops any
        // live `--theme` override (config becomes source of truth again).
        let newThemes = [config.effectiveTreeTheme,
                         config.effectiveGridTheme,
                         config.effectiveRailTheme]
        if themeOverride != nil, newThemes != oldThemes { themeOverride = nil }
        applyThemesFromConfig()
        // Always refresh the snapshot — [workspaces] changes need
        // to surface in `facet query` without waiting for the
        // next backend event.
        writeStatus(lastWorkspaces)
    }

    /// The active mac-desktop ordinal via read-only SkyLight (nil = SkyLight
    /// unavailable / single-desktop). `apply()` (section keying) and
    /// `reloadConfig` read through this so they agree on "which mac desktop"
    /// within one main-actor turn. (PR6.)
    func currentMacDesktopOrdinal() -> Int? {
        let id = MacDesktops.activeID()
        return id == 0 ? nil : MacDesktops.ordinal(for: id)
    }

    // The grid/rail don't recompute an isolate desktop `match` view-side. A lens is a pure
    // VIEW: `FilterProjection` builds each section's window list (a matched section
    // lists its matched windows) and the views render that — one display
    // authority, no view-side recompute to drift from it.

    /// Surface any named-enum config value that silently clamped to a
    /// default (e.g. a layout name carried across a breaking rename:
    /// `tall` → `master-left` now degrades to `float`). `Log.line` —
    /// always on, so brew / plain `open Facet.app` users see it too,
    /// not just `FACET_DEBUG` runs. Fired once per load (startup +
    /// hot-reload), never from the per-tick `effective*` accessors.
    private func logConfigWarnings() {
        for warning in config.unknownValueWarnings() { Log.line(warning) }
        for v in config.schemaWarnings { Log.line("config: \(v.message)") }   // A1
        // t-r5yz: the semantic drops (a discarded `[desktop.N]`, a dropped
        // `[[rule]]`, …). The DAEMON logs every severity and boots regardless —
        // a broken config never refuses to start. Only `config --validate`
        // promotes `.error` to a non-zero exit; severity is data, not control
        // flow. (The decoders no longer `Log.line` for themselves, so this is
        // the single place they surface — which also means bootstrap's double
        // `load` no longer double-logs them.)
        for d in config.diagnostics {
            Log.line("config \(d.severity.rawValue): \(d.message)")
        }
    }

    /// Log `diagnostics` once per change, each line carrying `prefix`.
    /// `previous` is the per-call-site state slot it diffs against — the
    /// projection runs every refresh but its diagnostics depend only on the
    /// static config, so this emits only when the set actually changes, not
    /// once per frame. Each caller keeps its OWN slot (overview / section):
    /// folding them into one would let an overview change suppress a tree
    /// change and vice versa.
    private func logDiagnosticsOnChange(_ diagnostics: [String],
                                        prefix: String,
                                        against previous: inout [String]) {
        guard diagnostics != previous else { return }
        previous = diagnostics
        for d in diagnostics { Log.line(prefix + d) }
    }

    // MARK: - Per-surface palette resolution (PR-B)

    /// Resolve all three surface palettes into their boxes. Called at
    /// startup + on hot-reload + after a `--theme` override (via
    /// `applyThemeOverride`). Honors the active `themeOverride` (forces every
    /// surface) else the per-view `[tree]/[grid]/[rail].theme` keys.
    ///
    /// `random` semantics: an APP-WIDE random — a single `--theme random`,
    /// or an inherited `[theme].name = random` — rolls ONE concrete theme
    /// shared by every surface that inherits it (matches the pre-PR-B
    /// single-`pal` behavior). A surface whose OWN key is literally
    /// `theme = "random"` rolls its own. Rolled ONCE per load.
    ///
    /// Each surface only re-resolves when its SOURCE (override / per-view
    /// effective theme) actually changed, so an unrelated config save
    /// neither re-rolls a `random` surface nor restarts a running cycle.
    func resolveSurfacePalettes() {
        let override = themeOverride
        var appRandom: String?
        func sharedRandom() -> String {
            if appRandom == nil { appRandom = randomConcreteTheme() }
            return appRandom!
        }
        func apply(effective: String, rawKey: String?,
                   source: inout String, name: inout String,
                   phase: inout CGFloat, box: PaletteBox) {
            let src = override ?? effective
            // Reload fast-path: an unchanged source keeps the surface's
            // current concrete theme (no random re-roll) AND its cycle
            // phase. The override path always re-resolves so a re-issued
            // `--theme` (incl. a fresh `--theme random` roll) still lands.
            if override == nil, src == source { return }
            let concrete: String
            if src == "random" {
                let ownRandom = override == nil
                    && rawKey?.trimmingCharacters(in: .whitespaces)
                        .lowercased() == "random"
                concrete = ownRandom ? randomConcreteTheme() : sharedRandom()
            } else {
                concrete = src
            }
            if concrete != name { phase = 0 }   // restart cycle only on a real change
            source = src
            name = concrete
            box.pal = resolve(paletteForCanonical(concrete))
        }
        apply(effective: config.effectiveTreeTheme, rawKey: config.treeTheme,
              source: &treeSource, name: &treeThemeName,
              phase: &treeFXPhase, box: treePaletteBox)
        apply(effective: config.effectiveGridTheme, rawKey: config.gridTheme,
              source: &gridSource, name: &gridThemeName,
              phase: &gridFXPhase, box: gridPaletteBox)
        apply(effective: config.effectiveRailTheme, rawKey: config.railTheme,
              source: &railSource, name: &railThemeName,
              phase: &railFXPhase, box: railPaletteBox)
    }

    /// One concrete theme for a `random` surface — the same pool
    /// `paletteFor("random")` draws from (every catalog theme but
    /// `system`), picked once at load so the surface holds steady.
    func randomConcreteTheme() -> String {
        canonicalThemeNames
            .filter { $0 != "random" && $0 != "system" }
            .randomElement() ?? "terminal"
    }

    /// Re-theme every surface + chrome and re-gate the animator. Shared by
    /// the live `--theme` override (`applyThemeOverride`) and the hot-reload path.
    func reapplyThemes() {
        panelHost.applyTheme()
        gridVM?.palette = gridPaletteBox.pal
        railVM?.palette = railPaletteBox.pal
        updateThemeAnimator()
    }

    /// Re-resolve every surface's palette from fresh config (hot-reload).
    /// Honors a live `--theme` override if still active (the caller clears
    /// it when a theme key changed); otherwise follows the per-view keys.
    func applyThemesFromConfig() {
        resolveSurfacePalettes()
        reapplyThemes()
    }

    // MARK: - Theme color animator (⑪)

    /// Is `name` a color-cycling theme with cycling switched on?
    /// (rainbow / chomp + `[theme].color-cycle-ms`.) "Animatable" is
    /// DERIVED from sill's effect catalog (`isAnimatableTheme`), the single
    /// source of truth in `Effects`. `name` is always a CONCRETE theme here
    /// (`random` is resolved once at load), so a random-rolled rainbow /
    /// chomp animates cleanly — no per-tick re-pick, no flicker.
    private func surfaceIsCycling(_ name: String) -> Bool {
        isAnimatableTheme(name) && config.themeColorCycleMs != nil
    }

    /// Any surface needs the cycle clock running.
    private var anySurfaceCycling: Bool {
        surfaceIsCycling(treeThemeName)
            || surfaceIsCycling(gridThemeName)
            || surfaceIsCycling(railThemeName)
    }

    func updateThemeAnimator() {
        // The one 30 Hz timer drives two independent animations: the
        // per-surface theme color cycle AND the tree line-pets. Run it
        // while EITHER is live so pets keep orbiting even on a static theme.
        let on = anySurfaceCycling || petsActive
        if on, themeFXTimer == nil {
            let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tickThemeFX() }
            }
            RunLoop.main.add(t, forMode: .common)
            themeFXTimer = t
        } else if !on {
            themeFXTimer?.invalidate(); themeFXTimer = nil
        }
    }

    /// Advance one surface's cycle phase and fold sill's live accents onto
    /// its steady base. Returns true if the surface was repainted.
    private func tickSurfaceCycle(name: String, phase: inout CGFloat,
                                  box: PaletteBox) -> Bool {
        guard surfaceIsCycling(name) else { return false }
        phase += (1.0 / 30.0) / config.effectiveThemeCycleSeconds
        if phase >= 1 { phase -= 1 }
        // `animatedPalette` returns only the live primary / secondary /
        // selection; fold them onto the steady resolved base so background
        // / foreground / muted / border hold and the UI stays usable.
        guard let f = animatedPalette(theme: name, at: phase) else { return false }
        let base = resolve(paletteForCanonical(name))
        box.pal = ResolvedPalette(
            background: base.background, foreground: base.foreground,
            muted: base.muted, tertiary: base.tertiary,
            primary: f.primary, secondary: f.secondary,
            border: base.border, hover: base.hover,
            selection: f.selection, error: base.error, font: base.font,
            backgroundAlpha: base.backgroundAlpha,
            vibrancyMaterial: base.vibrancyMaterial,
            forceDarkAqua: base.forceDarkAqua)
        return true
    }

    private func tickThemeFX() {
        // Per-surface theme color cycle. Each animatable surface advances
        // its own phase + box; non-cycling surfaces hold their steady
        // palette. Repaint only the surfaces that changed.
        if tickSurfaceCycle(name: treeThemeName, phase: &treeFXPhase,
                            box: treePaletteBox) {
            panelHost.applyTheme()
        }
        if tickSurfaceCycle(name: gridThemeName, phase: &gridFXPhase,
                            box: gridPaletteBox) {
            gridVM?.palette = gridPaletteBox.pal
        }
        if tickSurfaceCycle(name: railThemeName, phase: &railFXPhase,
                            box: railPaletteBox) {
            railVM?.palette = railPaletteBox.pal
        }
        // Line-pets ride a panel-level overlay (above the border); repaint
        // it every tick so they keep orbiting even on a static theme.
        if petsActive { panelHost.redrawPets() }
    }

    /// Push `[tree] line-pets` onto the panel overlay + (re)gate the FX
    /// timer. Called at startup + on hot-reload, mirroring
    /// `applyBorderFromConfig`.
    private func applyPetsFromConfig() {
        panelHost.setPets(names: config.effectiveTreeLinePets,
                          scale: config.effectiveTreePetScale,
                          lapSeconds: config.effectiveTreePetLapSeconds)
        // `hasPets` reflects post-validation names (typos dropped), so a
        // config of only-typos correctly parks the timer.
        petsActive = panelHost.hasPets
        updateThemeAnimator()
        panelHost.redrawPets()
    }

    private func requestRefresh() {
        if refreshPending { return }
        refreshPending = true
        DispatchQueue.main.asyncAfter(
            deadline: .now() + refreshDebounce
        ) { [weak self] in
            self?.refreshPending = false
            self?.refresh()
        }
    }

    func refresh() {
        // Don't re-query (and thus re-tile) while the user is dragging a
        // tiled window — the per-refresh re-tile in the adapter would
        // snap the window back to its slot mid-drag. The drop commit (or
        // the next refresh after release) re-tiles to the final layout.
        if realWindowDrag?.inProgress == true {
            Log.debug("refresh skipped (real-window drag in progress)")
            return
        }
        // P6: don't reconcile mid-slide — a reconcile-triggered re-tile
        // would AX-fight the in-flight cosmetic tween. The slide's settle
        // yields a fresh refresh when it lands.
        if backend.isAnimating {
            Log.debug("refresh skipped (slide animation in progress)")
            return
        }
        Log.debug("refresh dispatch")
        let bk = backend
        cliQueue.async {
            let wss = bk.workspaces()
            // Fill in titles the backend left blank (AX, off-main).
            let titles = AXTitles.resolve(wss)
            Log.debug("refresh fetched wss=\(wss.count) titles=\(titles.count)")
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.apply(wss, titles)
                }
            }
        }
    }

    /// `titles` is nil for a RE-RENDER (a rename / label / filter change that
    /// re-projects the last snapshot): only `refresh()` runs `AXTitles.resolve`,
    /// so a re-render must leave the tree's stored map alone. Passing an empty
    /// dictionary instead would blank every Electron-class row until the next
    /// 2 s refresh tick — the same flicker the AppKit tree had, since its
    /// `if let titles` guard sat behind a non-optional Controller argument.
    func apply(_ wss: [Workspace],
               _ titles: [WindowID: String]? = nil) {
        // First non-empty snapshot? Warm the thumbnail cache one-shot
        // so the very first `--view grid` (especially right after
        // launch) shows screenshots instead of falling back to app
        // icons. The background timer's first tick is `interval` s
        // away — too late if the user opens the grid immediately.
        let firstRealApply = lastWorkspaces.isEmpty && !wss.isEmpty
        // Snapshot the OLD active workspace's live frames before the new
        // snapshot replaces them — the event-driven preview diff below
        // compares against these to spot in-place moves / retiles. Only
        // the active WS reports a live frame (inactive WSs report a
        // would-be tile slot that doesn't track real pixels), so we
        // capture only the active set.
        // Also remember which WS each window lived in, to spot a
        // cross-workspace move (trigger 3 below).
        var prevActiveFrames: [WindowID: CGRect] = [:]
        var prevWSofWindow: [WindowID: Int] = [:]
        var prevOnscreen: [WindowID: Bool] = [:]
        let oldActiveIdx = lastWorkspaces.first(where: { $0.isActive })?.index
        for ws in lastWorkspaces {
            let active = ws.index == oldActiveIdx
            for w in ws.windows {
                prevWSofWindow[w.id] = ws.index
                // Capture for ALL windows (any WS): a hide-reclaim
                // reveal can land on an inactive WS too (trigger 4).
                prevOnscreen[w.id] = w.isOnscreen
                if active, let f = w.frame { prevActiveFrames[w.id] = f }
            }
        }
        let prevActive = prevActiveWSIndex
        // Keep the snapshot fresh even when hidden so the grid can
        // render immediately without a backend round-trip.
        lastWorkspaces = wss
        prevActiveWSIndex = wss.first(where: { $0.isActive })?.index
        // Publish the `facet query` files from the same snapshot, on EVERY
        // reconcile, whichever view is up — including none. They are how an
        // agent reads facet's state without a GUI, so no view gate may sit
        // in front of them. They used to be written last, after the tree's
        // `userHidden` early-return: since the agent-only boot (#325) the
        // tree is hidden by default, so both files stayed at the launch
        // snapshot until the first `--view tree` (t-qwn7).
        writeStatus(wss)
        writeQuery()
        // Neon border flash on a real workspace switch (no-op when
        // `[border] effect` is off). Fires on whichever view is up — the
        // tree panel, the grid overlay, or the rail (`gridVM` /
        // `railVM` != nil iff open). `prevActive == nil` = the first
        // apply (startup): skip so the steady border just appears.
        if let prev = prevActive, prevActiveWSIndex != prev {
            if panelHost.isVisible { panelHost.flashBorder() }
            gridVM?.flashBorder()
            railVM?.flashBorder()
        }
        // Mac desktop ordinal (read-only SkyLight): the tree's top handle
        // band, the display order and the section-model routing below all
        // key off it — read ONCE here so they agree within this main-actor
        // turn. 0 = SkyLight unavailable → no name.
        let macDesktopOrdinal = currentMacDesktopOrdinal()
        // Session-only display-order override for this mac desktop (drag-to-
        // reorder). `displaySectionOrder` permutes the PROJECTED section list
        // (section path) and `displayWss` the degrade-path workspace list —
        // DISPLAY-ONLY (routing/landing key off `ws.index` / `sourceWorkspace
        // Index`, not array position, so windows never move). `lastWorkspaces`
        // (set above) stays index-ascending for routing/snapshot; only the
        // copies handed to the views are reordered. Empty override ⇒ identity.
        let displaySectionOrder = macDesktopSectionOrder[macDesktopOrdinal ?? -1]
        let displayWss = SectionOrder.applyWorkspaces(displaySectionOrder, to: wss)
        lastDisplayWorkspaces = displayWss
        // A mac-desktop swap resets the swap baseline + is logged below. Since
        // the section-lens ACTIVATE concept was retired (t-ec9s), there is no
        // active-section mirror to re-read here — the active workspace comes
        // straight from the snapshot (`wss.first(where: isActive)`), so the tree
        // / grid / rail highlight the active WS directly.
        let macDesktopSwapped = hasRenderedMacDesktop
            && macDesktopOrdinal != nil
            && macDesktopOrdinal != lastRenderedMacDesktopOrdinal
        // Instrument a real mac-desktop ordinal change (read against the OLD
        // baseline so the log shows the transition).
        if macDesktopSwapped {
            Log.debug("apply: mac-desktop swap "
                + "\(lastRenderedMacDesktopOrdinal.map(String.init) ?? "nil")"
                + "→\(macDesktopOrdinal.map(String.init) ?? "nil")")
        }
        hasRenderedMacDesktop = true
        // Advance the baseline only on a real reading so a transient nil can't
        // register as the new baseline (and fire a false swap on recovery).
        if macDesktopOrdinal != nil { lastRenderedMacDesktopOrdinal = macDesktopOrdinal }
        // EX-2: project ONCE here, for the tree render. Section model off ⇒
        // empty sections ⇒ the tree degrades to `wss` (byte-identical).
        // An ISOLATE DESKTOP is tree-only and synthesizes its own 1|2 sections
        // (matched + optional non-matching holding).
        let renderMode = config.desktopRenderMode(ordinal: macDesktopOrdinal)
        let isIsolateDesktop = renderMode == .isolate
        // Two-world gate, arrival half: grid/rail overlays are
        // `.canJoinAllSpaces` panels, so one opened on a workspace desktop
        // FOLLOWS a mac-desktop switch onto an isolate desktop — tear it down
        // here (the dispatch gate only blocks new summons). The tree is the
        // only surface an isolate desktop keeps.
        if isIsolateDesktop {
            if isGridVisible {
                Log.debug("isolate desktop: tearing down the travelling grid")
                hideGrid()
            }
            if isRailVisible {
                Log.debug("isolate desktop: tearing down the travelling rail")
                hideRail()
            }
        }
        if renderMode.rendersSections, let ordinal = macDesktopOrdinal {
            // Read the section list through the SAME `desktopSections` seam
            // every other Controller-side section read uses, so the id
            // `declOrder` minted HERE matches what the isolate desktop/DnD resolvers
            // parse back.
            // A ISOLATE DESKTOP instead synthesizes its sections (t-0sbm).
            // t-0020: overlay the session-only runtime `match` override BEFORE
            // projection (the seam difference from the label override below,
            // which runs AFTER). A changed `match` changes which windows an isolate desktop
            // catches, so it must mutate `project()`'s INPUT. Lens-only +
            // id-preserving (the override key is the isolate desktop id, built from the
            // label, so the projected id is unchanged). No override ⇒ identity.
            // (The `orphans:` feed is gone with the orphan concept — t-6rbc.
            // Every window facet manages is in a workspace, so `wss` IS the
            // universe; there is no second bag of windows to splice in.)
            let projected: FilterProjection.Result
            if isIsolateDesktop, let iso = config.desktopIsolate(ordinal: ordinal) {
                // A ISOLATE DESKTOP rides its dedicated `DesktopSection`-free route
                // (t-ec9s). D6: the effective match is the single ORDINAL-keyed
                // session override (`isolateMatchOverride`) over the config
                // `match` — the SAME value the adapter parks by, so display and
                // park can't diverge when the desktop label is edited.
                let effMatch = isolateMatchOverride[ordinal] ?? iso.match
                projected = FilterProjection.projectIsolateDesktop(
                    workspaces: wss, match: effMatch, label: iso.label,
                    showNonMatching: iso.showNonMatching,
                    aliases: config.effectiveFilterAliases)
            } else {
                projected = FilterProjection.project(
                    workspaces: wss,
                    sections: desktopSections(forOrdinal: ordinal))
            }
            logDiagnosticsOnChange(projected.diagnostics, prefix: "overview: ",
                                   against: &loggedSectionDiagnostics)
            // §E: overlay the isolate desktop's session-only DISPLAY-LABEL
            // override BEFORE the reorder — display-only and id-preserving (so
            // `--focus index:N` identity stays invariant), ORDINAL-keyed (so a
            // rename cannot move its own key), and matched-section-only (a
            // workspace label comes from the catalog; a holding section has no
            // label to rename). Flows into all three views via `lastSections`.
            // t-5312 alias display-name inheritance rides the SAME overlay as
            // the weakest layer: session rename > config `label` (both leave
            // the helper returning nil) > inherited alias name. Computed from
            // the EFFECTIVE match, so a runtime `--match @other` re-inherits.
            let inheritedLabel: String? = {
                guard isIsolateDesktop,
                      let iso = config.desktopIsolate(ordinal: ordinal)
                else { return nil }
                return isolateAliasInheritedLabel(
                    match: isolateMatchOverride[ordinal] ?? iso.match,
                    label: iso.label)
            }()
            let relabeled = applyIsolateLabelOverride(
                projected.sections,
                label: isolateLabelOverride[ordinal] ?? inheritedLabel)
            // Apply the session-only reorder to the PROJECTED result (never
            // the config input — see `SectionOrder`). The same override
            // ordered `displayWss` above, so the tree and the overview agree.
            lastSections = SectionOrder.apply(displaySectionOrder,
                                              to: relabeled)
        } else {
            lastSections = []
        }
        // The open grid/rail show one cell per workspace in display order
        // (`displayWss` — the same order as `lastSections` on a workspace
        // desktop; an isolate desktop tore them down above). The active
        // WORKSPACE cell lights — the only thing that is ever active
        // (t-ec9s). The VM owns the landing gates + mid-gesture suppression
        // the old view kept in `layoutCells`.
        gridVM?.apply(workspaces: displayWss)
        // The rail is a *persistent* bar (unlike the snapshot-on-show
        // grid), so keep it live with every reconcile — the active-WS
        // highlight + window counts track switches and add/close. The VM
        // owns the landing gates, the mid-gesture suppression, AND the
        // external-activate re-centre rule (cursor-on-active follows a CLI
        // switch; a mid-browse cursor is never yanked).
        railVM?.apply(workspaces: displayWss)
        if firstRealApply {
            refreshThumbnailCache()
        }
        // Event-driven preview refresh — the geometry / visibility half
        // that the ~4 s background timer (content freshness) can't react
        // to promptly. Four triggers feed one stale-id set:
        //   (1) WS switch — the snapshot frame is switch-stable by
        //       design and parking keeps a window on a 1×41 on-screen
        //       sliver, so neither a frame nor an isOnscreen delta
        //       fires; the active-WS index changing is the only
        //       reliable signal. Re-warm the now-active mac desktop.
        //   (2) In-place move / resize on the ACTIVE WS (retile, live
        //       drag-resize, external move) — its windows report a live
        //       frame, so an epsilon-gated delta is the real signal.
        //   (3) Cross-WS move — a window whose workspace membership
        //       changed (CLI --move-to without --follow, keyboard
        //       file-into-WS, grid / rail drop). A window that lands on
        //       an INACTIVE WS reports a would-be frame that (2) can't
        //       trust, but the membership change itself is unambiguous.
        //       (A tree DnD lands in (1)+(3): it moves AND switches.)
        //   (4) Reveal — a window whose `isOnscreen` flipped false→true
        //       (hide-reclaim restore: Cmd+H unhide / Cmd+M deminiaturize
        //       / tree-click reveal). It couldn't be captured while
        //       hidden, so its cached thumbnail is stale / blank —
        //       re-capture now. (Tommy's hide-reclaim PR2 requirement.)
        // Invalidate drops the stale cache for every surface (tree
        // re-captures lazily on the next hover); the open grid / rail
        // then gets a fresh capture pushed via `pushFreshThumbnails`.
        let wp = winPreview
        let newActive = wss.first(where: { $0.isActive })
        var stale: [WindowID] = []
        if newActive?.index != prevActive {                  // (1) switch
            stale.append(contentsOf: newActive?.windows.map(\.id) ?? [])
        }
        if let active = newActive {                          // (2) in-place
            for w in active.windows {
                guard let nf = w.frame, let of = prevActiveFrames[w.id]
                else { continue }
                // 2 pt epsilon: ignore sub-pixel / mid-animation
                // jitter, catch real moves (tens of points).
                if abs(of.minX - nf.minX) > 2 || abs(of.minY - nf.minY) > 2
                    || abs(of.width - nf.width) > 2
                    || abs(of.height - nf.height) > 2 {
                    stale.append(w.id)
                }
            }
        }
        for ws in wss {                                      // (3) cross-WS move
            for w in ws.windows where prevWSofWindow[w.id].map({
                $0 != ws.index
            }) == true {
                stale.append(w.id)
            }
        }
        for ws in wss {                                      // (4) reveal
            for w in ws.windows
                where prevOnscreen[w.id] == false && w.isOnscreen {
                stale.append(w.id)
            }
        }
        if !stale.isEmpty {
            let ids = Array(Set(stale))
            for id in ids { wp.invalidate(id) }   // all surfaces; tree = lazy
            pushFreshThumbnails(ids, wp)          // no-op if no overview open
            Log.debug("preview-refresh: \(ids.count) window(s) "
                + "(switch=\(newActive?.index != prevActive))")
        }
        // The tree is the only view `userHidden` speaks for; everything above
        // runs whether or not it is up.
        if !userHidden {
            renderTree(wss, titles, displayWss: displayWss,
                       renderMode: renderMode,
                       macDesktopOrdinal: macDesktopOrdinal)
        }
    }

    /// The tree half of ``apply(_:_:)``: feed the tree VM, settle the
    /// `--loading` skeleton, show the panel. Called only while the tree is not
    /// user-hidden. Its own early return (nothing to show on this mac desktop)
    /// ends the tree render and nothing else — the reason it lives in a
    /// function of its own (t-qwn7).
    private func renderTree(_ wss: [Workspace],
                            _ titles: [WindowID: String]?,
                            displayWss: [Workspace],
                            renderMode: DesktopRenderMode,
                            macDesktopOrdinal: Int?) {
        let isIsolateDesktop = renderMode == .isolate
        guard !wss.isEmpty, NSScreen.main != nil else {
            // The loading show resolved to an empty / screenless mac
            // desktop (panel hidden) — there is nothing to enter keyboard
            // nav on, so disarm the deferred activate (else it would fire
            // spuriously when a window later appears here).
            loadingWantsActive = false
            panelHost.hide(); return
        }
        // `macDesktopOrdinal` + the PR6 mac-desktop swap-reset were computed
        // / applied in `apply()`. Section model (PR5): when this mac desktop is
        // section-managed (≥1 `[[desktop.N.section]]` spatial cell) OR an isolate
        // desktop (whose 1|2 sections `apply()` synthesized into `lastSections`
        // — t-0sbm; without this the ONLY view an isolate desktop permits
        // would never show its sections), the tree renders the ordered
        // sections. Otherwise the by-workspace path (degrade → 1:1 workspace
        // sections, the same shape the section path feeds, minus config
        // sections).
        // EX-2: the projection is HOISTED into `apply()` (see
        // `lastSections`), so the tree consumes it without a second
        // diagnostics log (logged once under "overview: "). Its order is the
        // overview's `displayWss` order (one override orders both).
        let sections = renderMode.rendersSections
            ? lastSections
            : FilterProjection.project(workspaces: displayWss, sections: []).sections
        treeRenderIsSectionMode = renderMode.rendersSections
        treeRenderIsIsolateDesktop = isIsolateDesktop
        panelHost.treeVM.apply(
            sections: sections,
            activeWorkspaceIndex: wss.first(where: { $0.isActive })?.index,
            // AX-resolved titles for the windows the backend left blank —
            // without them Chrome / VS Code / Electron rows render with no
            // title line and the filter cannot find them (ledger M2). nil on a
            // re-render ⇒ the VM keeps its map.
            titles: titles,
            // Header sub-line: the workspace's layout engine (bsp/stack/…) —
            // the header context menu is a layout PICKER, so the tree must
            // show the current value.
            layoutMode: { sec in
                sec.sourceWorkspaceIndex.flatMap { i in
                    wss.first { $0.index == i }?.layoutMode
                }
            },
            // The render mode rides into the VM so the kb drag ladder runs
            // the SAME `resolveTreeDrop` rule set as the pointer + commit.
            sectionMode: renderMode.rendersSections,
            isolateDesktop: isIsolateDesktop)
        // `--loading`: the skeleton holds through applies that show the SAME
        // content it was raised over (the mid-switch applies that still carry
        // the old mac desktop), and gives way to the first different one.
        if loadingSkeleton.settle(
            on: panelHost.treeVM.shownContent(macDesktop: macDesktopOrdinal)) {
            Log.debug("tree: skeleton cleared (new content loaded)")
        }
        panelHost.setSkeletonVisible(loadingSkeleton.isShown)
        panelHost.setHandleOrdinal(macDesktopOrdinal)
        panelHost.layout()
        if !panelHost.isVisible { panelHost.show() }
        // Deferred activate for the `--loading` show: the skeleton has now
        // given way to the new mac desktop's real content (`settle` cleared
        // it on a content change, or the timer-cap path did). This is the
        // settled moment the old `--active`+`--loading` mutual-exclusion was
        // protecting — enter keyboard nav here, never mid-switch. Consume the
        // flag FIRST so the `enterActive` → `setHidden(false)` → `refresh()` →
        // `apply()` bounce (async, so no sync re-entry) can't re-trigger.
        // `isShown` guards the held mid-switch applies.
        if loadingWantsActive, !loadingSkeleton.isShown {
            loadingWantsActive = false
            Log.debug("apply: loading settled → enterActive (deferred kb-nav)")
            enterActive()
        }
    }

    /// Snapshot the current workspace state to
    /// `/tmp/facet-status.json` so `facet query` (client mode)
    /// has something to read. Atomic write — partial-file races
    /// are impossible.
    ///
    /// Called from `apply()` (every reconcile, whichever view is up —
    /// t-qwn7) and once during `start()` so the file exists even before
    /// the first backend event lands. Errors are swallowed (debug-logged):
    /// a failed write must never take the daemon down.
    private func writeStatus(_ wss: [Workspace]) {
        // P6: the catalog reads (stashedScratchpads / definedTagNames)
        // run on `cliQueue` — the single catalog
        // serialization point — alongside the file write. `wss` is an
        // immutable value snapshot, so `entries` is catalog-free. The
        // status file is a debugging convenience, so the tiny
        // eventual-consistency window from deferring the catalog read is
        // fine (it never tears against the cliQueue mutators).
        let bk = backend
        let theme = config.effectiveTheme
        let lastError = self.lastError
        cliQueue.async {
            let entries = wss.map { w in
                WorkspaceStatusEntry(
                    index: w.index + 1,     // 1-indexed for the CLI surface
                    name: w.name,
                    active: w.isActive,
                    windowCount: w.windows.count,
                    stickyCount: w.windows.filter(\.isSticky).count)
            }
            let snap = StatusSnapshot(
                backend: bk.name,
                theme: theme,
                workspaces: entries,
                stashed: bk.stashedScratchpads(),
                tags: bk.definedTagNames(),
                lastError: lastError,
                timestamp: ISO8601DateFormatter().string(from: Date()))
            do { try snap.write() } catch {
                Log.debug("writeStatus failed: \(error)")
            }
        }
    }

    /// Leading-edge throttle for `writeQuery()`. The window-query sweep
    /// (`backend.queryEntries()`) is much heavier than `writeStatus`
    /// (a full CGWindowList + SkyLight + AX-title pass over EVERY mac
    /// desktop), so we cap it: a query file 0.5 s stale is fine for a CLI
    /// read, and the 2 s poll guarantees eventual freshness.
    private static let queryWriteThrottle: TimeInterval = 0.5
    private var lastQueryWriteAt: Date?

    /// Snapshot every window to `/tmp/facet-query.json` for
    /// `facet query --windows` (#223). Runs `backend.queryEntries()` OFF
    /// the main actor on `cliQueue` — the sweep is heavy and AXTitles is
    /// cliQueue-only by contract; the atomic file write is pure I/O.
    /// Throttled (see `queryWriteThrottle`); errors swallowed (debug-logged),
    /// same as `writeStatus`. Hooked to `apply()` (every reconcile,
    /// whichever view is up — t-qwn7) + once at `start()`.
    private func writeQuery() {
        let now = Date()
        if let last = lastQueryWriteAt,
           now.timeIntervalSince(last) < Self.queryWriteThrottle { return }
        lastQueryWriteAt = now
        // P6: read the catalog state (active + parked) AND run the heavy
        // CGWindowList + SkyLight + AX sweep on `cliQueue` — the single
        // catalog serialization point. `queryFacetStates()` is the only
        // place `parkedCatalogs` is read; keeping it on cliQueue (not main)
        // is what stops it tearing against the cliQueue mutators.
        cliQueue.async { [bk = backend] in
            let states = bk.queryFacetStates()
            let entries = bk.queryEntries(facetStates: states)
            do { try WindowQuery.write(entries) }
            catch { Log.debug("writeQuery failed: \(error)") }
        }
    }

    /// Record an operational error so the next `writeStatus()` —
    /// and therefore `facet query` — surfaces it. Single-slot
    /// (newest overwrites): the status file shows the most recent
    /// thing that went wrong, not a history. Re-snapshots
    /// immediately so the file reflects the new error without
    /// waiting for the next reconcile.
    ///
    /// Call sites are intentionally narrow today (dispatch
    /// out-of-range only). Broaden later — AX focus failure,
    /// backend command failure, etc. — as the seam proves out.
    func setError(_ message: String) {
        let ts = ISO8601DateFormatter().string(from: Date())
        lastError = "\(message) at \(ts)"
        Log.line("error: \(lastError ?? "")")
        writeStatus(lastWorkspaces)
    }

    func setHidden(_ hide: Bool) {
        Log.debug("setHidden hide=\(hide)")
        userHidden = hide
        if hide {
            loadingWantsActive = false   // a hide cancels a pending loading-activate
            exitActive(restore: false)
            previewTimer?.invalidate(); previewPool.hideAll()
            panelHost.hide()
            removeKbMonitor()
        } else {
            installKbMonitor()
            refresh()
        }
    }

    private func installKbMonitor() {
        guard kbMonitor == nil else { return }
        kbMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown
        ) { [weak self] e in
            guard let self else { return e }
            return self.handleKbKey(e) ? nil : e
        }
    }

    private func removeKbMonitor() {
        if let m = kbMonitor {
            NSEvent.removeMonitor(m); kbMonitor = nil
        }
    }
}

// MARK: - Tree row actions (the routing the tree's SwiftUI rows + kb nav land in)

extension Controller {

    // -- Panel mechanics → delegate to PanelHost

    /// Header double-click: reset the panel to its `[tree]` config
    /// geometry, or the built-in default when none is configured.
    func resetPanelGeometry() {
        if let g = config.effectiveTreeGeometry {
            panelHost.setExplicitFrame(g)
        } else {
            panelHost.resetGeometryToDefault()
        }
    }

    // -- Refresh

    func scheduleReconcile(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    // -- Focus

    func focusWindow(_ window: Window, postSwitch: Bool) {
        Log.debug("focusWindow id=\(window.id.serverID) "
            + "pid=\(window.pid) postSwitch=\(postSwitch)")
        cliQueue.async { [bk = backend] in
            if postSwitch {
                Focus.assert(window, backend: bk)
            } else {
                Focus.withRetry(window)
            }
        }
    }

    func runWindowOps(_ ops: [WindowAction],
                      on window: Window,
                      workspaceIndex ws: Int) {
        // Switch to the target workspace if needed, then run the ops in
        // sequence with ~120 ms between them so each one's effect is
        // visible before the next lands. The ops act on the FOCUSED
        // window (WindowAction contract, Backend.swift), so CONFIRM focus
        // landed on `window` before running them — `Focus.assertBlocking`
        // re-asserts until the backend agrees, beating the WM's
        // post-switch default-focus race that a single focus + fixed
        // sleep would lose (ops would then hit the wrong window).
        let needSwitch = (ws != lastWorkspaces.first(where: {
            $0.isActive
        })?.index)
        let bk = backend
        cliQueue.async {
            if needSwitch { bk.switchWorkspace(toIndex: ws) }
            let ok = Focus.assertBlocking(window, backend: bk)
            Log.debug("runWindowOps ws=\(ws) needSwitch=\(needSwitch) "
                + "target=\(window.id.serverID) focusConfirmed=\(ok) "
                + "ops=\(ops.count)")
            for a in ops { bk.perform(a); usleep(120_000) }
        }
    }

}
