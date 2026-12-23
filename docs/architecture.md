# facet — architecture

facet is a Swift workspace + window manager for macOS. The split
into **Core / Adapter / View** is the central design idea: the
same pure-logic core can drive multiple UI surfaces (tree sidebar,
full-screen overview grid, future docks/hovers), and the same UI
works against the native AX / CGS backend (`FacetAdapterNative`).
The `WindowBackend` protocol seam stays in place as a unit-test
stub seam.

## Layers

```
┌─────────────────────────────────────────────────────────┐
│  FacetViewTree   FacetViewGrid   FacetViewRail          │  view
│           \                  /                          │
│            └──── FacetView ──┘  (shared primitives)     │
└──────────────────────┬──────────────────────────────────┘
                       │
              ┌────────┴────────┐
              │   FacetCore     │  pure logic:
              │                 │   - Workspace / Window state
              │                 │   - focus rules, layout engines
              │                 │   - WindowBackend + WindowCapturing
              │                 │     ports + event types
              │                 │  GUI / OS / backend independent
              └───┬─────────┬───┘
                  │         │
   ┌──────────────┴───┐  ┌──┴───────────────────┐
   │ FacetAdapterNative│  │    FacetCapture      │  adapters
   │ (AX / CGS / dlsym)│  │  (ScreenCaptureKit)  │
   │ → WindowBackend   │  │  → WindowCapturing   │
   └───────────────────┘  └──────────────────────┘
```

`FacetCore` defines two adapter ports: `WindowBackend` (workspaces,
move, focus, switch, layout, display, event stream, …) — single
implementation today (`FacetAdapterNative`), seam preserved for
unit-test stubs (`StubBackend` in `BackendTests`) — and
`WindowCapturing` (per-window image capture for the overview
thumbnails + tree hover preview), implemented by `SCKWindowCapture`
(ScreenCaptureKit) in the `FacetCapture` adapter. Capture
is a distinct backend axis (different OS framework, separate Screen
Recording grant), so it lives in its own
module rather than folded into `FacetAdapterNative`. Returning a
`CGImage` (not `NSImage`) keeps the port AppKit-free; the view layer
wraps it for drawing — so `FacetView` imports no OS capture backend.

## Why three layers, not two

- **Test surface**: `FacetCore` is pure logic, fully exercised in
  `Tests/FacetCoreTests` without any AppKit. Adapters get contract
  tests by feeding canned event streams. Views are GUI-only — kept
  thin, no business logic.
- **Backend swap**: the `Native` adapter starts as a stub and grows
  in Phases α–ε without ever breaking the views. When it's solid,
  `Rift` adapter is retired (without modifying any view code).
- **Multiple views over the same state**: tree and grid are two
  facets of the same workspace model. Future views (hover-bar,
  dock-bar, command palette, etc.) plug in without touching Core
  or Adapter.

## The view layer after the SwiftUI migration

Since the migration PRs (#448 tree / #456 grid / #457 rail) all three
views render in **SwiftUI on [sill](https://github.com/akira-toriyama/sill)'s
`ThemeKitUI`** widget layer, hosted inside AppKit panels the app layer
owns. The per-view wiring:

- **tree** — `PanelHost` (`FacetApp`) owns the panel (sill's window
  shell, `ShellPanel`), the search field and the line-pets
  `OverlayShell`, and hosts `TreePanelView` (`FacetViewTree`) in one
  `NSHostingView`: sill's `ThemedBackdropView`, the "Desktop N" band
  `DesktopBandView`, `TreeContentView` with its skeleton, and the
  border. A local mouse monitor in `PanelHost` moves the panel and runs
  the band's gestures, because `performDrag` needs the AppKit event.
  `TreePanelModel` (`@Observable`) holds what surrounds the list.
  `TreeContentView` renders on sill's
  `ThemedListView`; `TreeViewModel` (`@Observable`) is fed by the
  Controller (`apply(sections:)`) and re-themed by repointing its
  `palette` (no re-flatten). Row activation funnels
  `PanelHost.onActivateRow` → `Controller.activateTreeRow`; DnD
  pre-validation and drop routing ride sill's `ListCore` seams
  (`DragContext` / `DropTarget` / `dropTargetValidator`).
  The rest of the tree's state lives beside it: keyboard nav
  (`Controller.treeKbNav`), the search band (`PanelHost.isSearching`)
  and the `--loading` skeleton (`Controller.loadingSkeleton`, a pure
  `LoadingSkeleton`). The AppKit tree (`SidebarView`) is gone (t-67th;
  its last commit is `5035d60`).
- **grid** — `Controller+Grid` builds
  `NSHostingView(rootView: GridContentView(model: GridViewModel))`.
  Keyboard nav is host-driven (a local monitor feeds the view
  model; no SwiftUI key handling), with the pure index math in
  sill's `GridCore`.
- **rail** — `RailContentView` + `RailViewModel`
  (`FacetViewRail`); the carousel is host-side by design (t-n3be),
  with pure geometry split between `FacetCore`
  (`railBands` / `railCarouselOffsets`) and `RailMath`.

The tree's search field is sill's AppKit `ThemedTextField`
(`ThemeKit`); palettes come from sill's `Palette` / `PaletteKit`
(the `pal` var). The `[border]` of all three views is sill's
`AnimatedBorderView`; `SurfaceBorder` (`FacetView`) maps the config to
its inputs. Which sill product each target links is declared (with the
bump-risk record) in `Package.swift`.

What each surface can do today, and which of them still render through
facet's own AppKit classes, is listed in
[capabilities.md](capabilities.md) — the baseline the rest of the sill
migration is measured against.

## Milestones

Milestone / phase status (M1–M11 — what shipped when) lives in the
**projects tracker** (`akira-toriyama/projects`, label `facet`) and the
`facet-future-roadmap` memory (both canonical). This doc covers the
**architecture** — layers, native-adapter phase *scopes*, frozen design
decisions — and deliberately does not duplicate shipped-status.

## Native adapter phases

The SIP-enable boundary is firm: facet runs in user space, using
only public APIs + Accessibility. No yabai-style injection. This
matches how rift / aerospace operate today.

| Phase | Scope | Reference reading |
|---|---|---|
| **α** | virtual workspace concept self-managed; focus tracking. **Frozen 2026-05-24, shipped 2026-05-26**: (b) hybrid model (mac desktop × facet workspace), default 5 WS dynamic, hide method = `anchor` (1×41 px corner park), CLI = `facet workspace --focus N` (the α-era flag was `--workspace=N`; Theme C #81/#82 made it subject-verb). Workspace state + reconcile + focusedWindow + AX-driven event subscription | rift `workspace` module, AeroSpace `MacWindow.hideInCorner` |
| **β** | window move across workspaces; off-screen park/unpark; closeWindow. **Shipped 2026-05-26**: anchor hide / closeWindow + windowMenu Close | rift `wm/window`, yabai window mgmt |
| **γ** | window tiling (BSP / stack layout engines). **Frozen 2026-05-26; γ.1 / γ.2 / γ.3 all shipped (PR #44 / #45 / #46)**: BSP + stack only, always-on auto-tile, auto-balance split, lazy retile, per-WS mode (default `"float"`), `LayoutTree` value type, 5 CLI verbs, AX-role auto-float for sheets / dialogs / palettes | rift `layout`, AeroSpace tree |
| **δ** | display reconfigure handling; persistence-aware geometry (no new state). **Frozen + shipped 2026-05-27 (PR #53)**: `didChangeScreenParameters` listener, active WS re-tile, anchor-parked rescue to nearest visible display, panel snap to nearest display, pure helpers in `DisplayGeometry`. Single-display dev environment so multi-display polish is rescue-helpers-only | — |
| **ε** | `FacetAdapterRift` retire; native becomes the only backend. **Frozen + shipped 2026-05-27 (v2.0.0 major bump)**: rift module deleted, `FACET_BACKEND` env var removed, `WindowBackend` protocol preserved for unit-test stub seam. M5 completes here. | — |

Each phase is gated by being usable end-to-end through the view layer
— no Phase α–δ landings ship unless the existing UI still works
against them.

## Themes A–D (M8 window management, shipped 2026-06-02)

M5 shipped at v2.0.0 (themes stocked 2026-05-27). **All four themes
below shipped under M8** (#72 / #73–80 / #81–82 / rail #109), each
after a grill round (Phase γ/δ/ε pattern; see the Status column). M8
also shipped the stocked slots — window marks (#118/#119), sticky
(#128/#129), scratchpad (#135), real-window DnD (#122–124) + resize
(#125/#127), cheap tiling verbs (#115/#117). The forward roadmap is
**M9** (WS ops + view unification, shipped #139 / #140 / #142) then
**M11** (macOS 26 era) — which folds in the tag model (M11-3,
shipped #191) + scrolling columns (M11-4, not yet shipped).
**M7 and M10 are numbering gaps.**
Canonical: `facet-future-roadmap` memory.

| Theme | Goal | Status |
|---|---|---|
| **A. Tree DnD parity** | WS / window DnD reorder in tree view (feature parity with grid view) | ✅ shipped (#72) |
| **B. Extended layouts** | Add Centered Master (3-column, for ultrawide) / Scrolling columns (niri-like) to Phase γ's `bsp` + `stack` | ✅ shipped (#73–80) — monocle / tall / centered-master / grid / spiral + master ops. Naming cleanup went through #108 (monocle folded into stack; centered-master→centered) and **settled as the 5-sided master family in M9-2**: `master-left` / `master-right` / `master-top` / `master-bottom` / `master-center` + grid / spiral (tall/wide/centered were breaking renames; the `--toggle-orientation` master flip retired). Scrolling columns (niri-like) unimplemented (M11-4) |
| **C. CLI redesign** | Redesign with consistency / coherence first, informed by yabai's rich parameter design. **Breaking changes OK** (Tommy explicit) | ✅ shipped (#81 / #82) — `facet workspace` / `window` subject-verb |
| **D. New view types** | The initial candidates — (i) free-placement canvas, Google-Maps-like / (ii) WS DnD reorder, Mission-Control-like — were both rejected → the alternative **rail view** (full-screen WS overview bar) adopted | ✅ shipped as `facet --view rail` (#109) |

Pre-work invariants: don't break `facet-buddha-palm-principle` (respect the OS) / don't contradict `facet-scope-exclusions` (the 15 not-dos) / keep the `WindowBackend`-protocol-mediated design (don't break the unit-test stub seam).

### Phase α frozen decisions (2026-05-24)

Phase α design is fully decided. Details live in memory; this list
is the index. **Do not relitigate** without explicit grill round.

- **Workspace model**: (b) rift-style hybrid (mac desktop × facet
  workspace, 2 dimensions). Window-unit management (not app-rules).
  Default 5 WS per mac desktop; dynamic add/remove/rename/move at
  runtime via `facet workspace --add` / `--remove` / `--rename` /
  `--move`. A workspace is named by its optional `[[desktop.N.section]]`
  `label` (§A); else it's unnamed and shown by its 1-based index (§B
  retired the emoji pool). `--rename` overrides at runtime.
- **Per-mac-desktop workspaces**: each mac desktop keeps an
  independent set of facet workspaces (own `WorkspaceCatalog`,
  parked/swapped on mac-desktop switch). The active mac-desktop id + ordinal
  are read read-only via private SkyLight (`MacDesktops`,
  `SLSGetActiveSpace` / `SLSCopyManagedDisplaySpaces`); facet never
  moves windows across mac desktops, so it stays SIP-on / public-contract
  (the rejected cross-mac-desktop move was hide method 4). `[[desktop.N.section]]`
  config customises a mac desktop by Mission-Control ordinal — an ordered
  list of workspace spatial cells (`{ label, layout }`): each cell
  is one facet workspace (optional `label` — unnamed shows its index — and an
  optional `layout` seed), and the count sets the WS count. A section has NO
  `type` / `match` / `apply` (t-ec9s retired the section-lens concept; `lens` itself was renamed `isolate` by t-mqqw and
  is now a typed mac *desktop*, see the typed-desktop layer below; a stray
  `type` / `match` / `apply` is ignored on decode + flagged by
  `config --validate`); membership changes only by drag or
  `facet window --move-to N`. Tree DnD is plain ws→ws membership move.
  **Every managed window is in exactly one facet workspace — and that is a
  TYPE, not a hope**: `WindowSlot.workspace` is `Int`, not `Int?` (t-6rbc; the
  adopt path always assigned one, so the Optional only ever expressed a state
  facet could not reach — see the orphan tombstone under the section read-path).
  Catalog state is session-only. Opt-in: any `[[desktop.N.section]]` → facet
  manages only configured mac desktops, others hands-off (panel hidden);
  none → all mac desktops managed by default. SkyLight gone → single shared
  catalog. Memory: facet-per-native-space-ws. (This supersedes the
  earlier "mac desktop co-use discouraged" stance — facet now nests
  under mac desktops by design.)
- **Hide method**: 7 candidates evaluated; only `anchor` (1×41 px
  corner park) is used — instant, no animation, recoverable from
  Mission Control. `minimize` (Dock genie) was trialed then
  dropped (the genie animation makes workspace switching feel
  slow); no config knob remains, `anchor` is unconditional. True
  hide (MC/Cmd-Tab disappearance) is impossible in public API —
  out of scope for facet. A genuine *user* hide (Cmd+H / Cmd+M →
  `isOnscreen=false`) gives up the window's tile slot so neighbours
  reclaim it (`WorkspaceCatalog.reconcileHidden`); the window keeps
  its WS assignment + marks, shows dimmed with a `hidden` badge in the
  tree, and re-attaches at the tail when it returns on-screen (click
  restores via `WindowBackend.revealWindow`). facet's own anchor park
  keeps `isOnscreen` true, so only user hides trigger this (#131 /
  #132 / #133; memory `facet-hide-reclaim-decisions`).
- **CLI surface**: `facet workspace --focus N` switch, `facet window
  --move-to N` move, `facet section --focus N|LABEL` (the unified section
  addressing), `daemon --reload` explicit + auto FSEvents
  watcher, `facet query` for state dump. Subject-verb form since Theme C
  (#81/#82); the α-era top-level `--workspace=N` was deleted. TOML
  atomic write enforced in shipped templates.
  - **Grammar is an isolated seam (#227)**: the CLI uses yabai-style
    space-separated values (`--flag VALUE`, never `--flag=VALUE`).
    One table, `FacetApp.grammar` (sill CLIKit), says which commands
    exist; CLIKit resolves argv against it, prints `--help` from it and
    exits. `FacetApp.controlCommand(for:)` translates a resolved
    command into the canonical DNC control strings (`view:rail+edge:left`, `tag-rename:OLD:NEW`, …) that
    `FacetCore` / the adapter consume — so the grammar can change
    without touching the core (the DNC payloads stayed byte-identical
    across the `=`→space migration). `facet query` likewise absorbed
    the former `facet status` verb with no change to the on-disk
    snapshot. The CLI parser is to the grammar what `WindowBackend`
    is to the backend: a port that keeps the hexagon's interior
    stable while the outside world changes.
- **Shortcut**: out of scope. README recommends skhd / Karabiner /
  hammerspoon (compose-friendly, like yabai + skhd).
- **New window detection**: per-app AX subscription via
  `WindowEventObserver` (pattern lifted from [focusfx]). Wires
  `kAXFocusedWindowChanged` + `kAXWindowCreated` +
  `kAXUIElementDestroyed` on every running app, folded with
  `NSWorkspace` launch / terminate. Public AX notifications are
  the OS-blessed seam — not a self-hook in the buddha-palm sense
  (`facet-buddha-palm-principle`); that line is reserved for
  swizzling / private SLS injection.
- **Multi-display**: independent WS sets per display. Untested
  (developer has 1 display).
- **Fullscreen apps**: excluded from facet management, left to
  macOS.
- **Persistence**: not in facet. WS names are not persisted — a
  workspace's name is its optional section `label` (§A), else unnamed /
  index-shown (§B); a `[[desktop.N.section]]` block only seeds the WS
  count + `label` + per-WS `layout` (read-only). Runtime rename / layout /
  catalog mutations are all session-only.
- **Startup**: don't touch existing windows. The first workspace
  section (or WS index 1 with no section config) is the initial
  [active section](#one-tiling-machinery-one-active-section); no windows
  move on startup. **Shutdown**: restore all hidden windows (treat shutdown
  = workspace feature OFF).

Memory cross-references: `facet-workspace-model`,
`native-window-hide-methods`, `facet-cli-surface`,
`facet-scope-exclusions`, `facet-buddha-palm-principle`.

### Phase γ frozen decisions (2026-05-26)

Phase γ design is fully decided. Details live in memory
(`facet-phase-gamma-decisions`); this list is the index. **Do
not relitigate** without explicit grill round.

- **Layout modes**: `bsp` + `stack` only. `master_stack` /
  `scrolling` / `traditional` are out of scope; future opt-ins.
- **BSP auto-tile**: always-on. A WS in `bsp` mode auto-splits
  the focused window on every new-window event.
- **Split direction**: auto-balance (wider window → vertical
  split, taller → horizontal). New window lands on the
  bottom / right of the resulting split.
- **Floating opt-out**: AX role auto-detection (`AXSheet`,
  `AXDialog`, `AXSystemDialog`, `kAXFloatingWindowSubrole`)
  plus manual `toggleFloat`. Floating windows skip the tree.
- **Manual resize**: lazy retile. facet only re-applies
  tree-computed frames on *tree-changing events* (new window,
  close, mode flip, `--retile`, WS switch). User drags survive
  until the next such event — drag observation + ratio update
  (yabai-style) is a later increment.
- **WS switch (active flip)**: tiled windows go to
  tree-computed frames; floating windows restore from
  `originalPosition` per existing hide flow.
- **Stack mode**: focused window fills the display; others are
  parked at the anchor sliver. `cycleStackNext` /
  `cycleStackPrev` actions move focus; a new window in a stack
  WS becomes the focused / top member.
- **Layout state**: `LayoutTree` value type in
  `FacetAdapterNative`, peer to `WorkspaceCatalog`. Catalog
  composes `layoutTrees: [Int: LayoutTree]` (per-WS, only
  present for `bsp` WSs). Same pattern as the PR-B
  `WorkspaceCatalog` extraction — pure data, no AX, fully
  unit-testable.
- **Multi-display**: unchanged from Phase α. Tree is per-WS,
  WS is per-display; the root rect is the active display's
  `visibleFrame`. No cross-display tree, no display-move action.
- **Gaps / padding**: zero, hardcoded. Config key reserved for
  later if demand surfaces.
- **Directional movement**: only `toggleOrientation` (rotate
  the focused window's parent split). `moveLeft/Right/Up/Down`
  are out of γ.1 scope; tree pathfinding adds enough complexity
  to deserve its own increment.
- **Mode change**: smooth migration — `toggleStack` from BSP
  parks all but focused (at the anchor sliver); the reverse
  re-inserts members in focus order via auto-balance. **Default
  mode for a new WS = `"float"`** (not `"bsp"`) so existing
  users see no surprise behaviour; opt-in per WS via
  `facet workspace --layout bsp` (subject-verb since Theme C #81/#82).
- **CLI surface (5 new verbs)** (reshaped to subject-verb by Theme C #81/#82):
  - `facet workspace --layout NAME` — active WS mode (`bsp` / `stack` / `float`)
  - `facet workspace --retile` — recompute + re-apply the active WS layout
  - `facet window --toggle-float`
  - `facet window --toggle-orientation`
  - `facet window --cycle-stack next|prev`
- **Phasing**: ships as three PRs.
  - **γ.1 BSP core (shipped)** — `LayoutTree`, per-WS mode
    field, BSP auto-tile, manual `toggleFloat`,
    `toggleOrientation`, four of the five CLI verbs + this
    `architecture.md` section.
  - **γ.2 Stack mode (shipped)** — stack implementation +
    cycle ops + the `--cycle-stack` CLI.
  - **γ.3 AX role auto-float (shipped)** — populate
    `isFloating` on new windows whose AX role / subrole is in
    the floating set (`AXSheet`, `AXDrawer`,
    `kAXFloatingWindowSubrole`, `kAXSystemDialogSubrole`,
    `kAXSystemFloatingWindowSubrole`, `kAXDialogSubrole`).
    First-sight hint only — user's manual `toggleFloat` stays
    authoritative.

Memory cross-reference: `facet-phase-gamma-decisions`.

### Phase δ frozen decisions (2026-05-27)

Phase δ design is fully decided. Details live in memory
(`facet-phase-delta-decisions`); this list is the index. **Do
not relitigate** without explicit grill round.

- **Scope interpretation**: `display reconfigure handling +
  persistence-aware geometry`. The "persistence" half does
  NOT add new facet-managed state — it means making sure
  *existing* persisted geometry (panel position) survives
  display reconfiguration without breaking. WS state
  persistence stays out of scope (Phase α frozen "no state
  persistence — config seed only" is preserved).
- **Trigger**: `NSApplication.didChangeScreenParametersNotification`
  only. Covers resolution change, arrangement, hot-plug, lid
  open/close, sleep wake — one signal, one handler.
  Fine-grained `CGDisplayRegisterReconfigurationCallback` is
  YAGNI; the response is the same regardless of cause.
- **Handler**: re-tile *active WS only* (lazy retile invariant
  preserved, `facet-phase-gamma-lessons`). Plus: rescue
  `anchorParked` windows whose recorded `originalPosition` is
  no longer on any visible display — move to the nearest
  visible display's anchor sliver. Inactive WS layouts are
  not touched (catch up on next switch).
- **Panel snap fallback**: when the persisted panel rect is
  fully off-screen after a reconfig, snap to the nearest
  visible display's centre (preserving size). Main-display
  reset and default-position reset both rejected — nearest
  matches user intent best.
- **Architecture**: `Sources/FacetAccessibility/DisplayChangeObserver.swift`
  mirrors `WindowEventObserver` (same `init(onChange:)` /
  `start()` / `stop()` shape). Pure geometry helpers in
  `Sources/FacetCore/DisplayGeometry.swift`
  (`orphanedPoints`, `nearestDisplay`, `isVisible`) — pure CGRect
  maths, so they live in FacetCore, not the AX module.
  Controller and NativeAdapter each own their own observer
  instance — backend doesn't notify the controller, each
  handles its own concern (separation maintained).
- **Debounce**: 0.5 s. Reconfig events fire in bursts of 2–3
  notifications; debounce coalesces them into a single
  handler invocation via `DispatchWorkItem` cancel /
  reschedule.
- **Testing strategy**: pure `DisplayGeometry` helpers get
  full unit coverage. `DisplayChangeObserver` lifecycle gets
  1–2 cases (start/stop + debounce). The AX-touching parts
  (NativeAdapter `handleDisplayReconfigure`, PanelHost
  reconfigure response) are acknowledged as untested on the
  current 1-display dev environment; production smoke is
  deferred to multi-display users.
- **PR phasing**: single PR (≈600–800 lines incl. tests).
  Same pattern as γ.1 — pure value type + first consumer in
  one mergeable unit, no orphan-consumer split.

**Single-display dev environment note**: The developer
machine has one display. Multi-display polish isn't pursued
beyond what the rescue helpers naturally cover. The geometry
helpers ARE implemented (they're pure, unit-testable, cheap)
so when multi-display use surfaces — own setup change, user
report — the response logic is already there.

Memory cross-reference: `facet-phase-delta-decisions`.

### Phase ε frozen decisions (2026-05-27)

Phase ε is the M5 finisher: retire the rift adapter, make native
the only backend, bump to v2.0.0. Details live in memory
(`facet-phase-epsilon-decisions`); this section is the index.
**Do not relitigate** without explicit grill round.

- **End state**: `FacetAdapterRift` module is **fully deleted**.
  `FACET_BACKEND` env var is removed as a switch. `rift-cli`
  dependency is gone; the brew formula was always runtime-dep
  free so no formula change.
- **Phasing**: single PR. Deletion-heavy (~1500 line churn,
  almost all subtractions); no intermediate state.
- **`WindowBackend` protocol**: **preserved** as a unit-test
  stub seam (`StubBackend` in `BackendTests`). Surface (`name`,
  `layoutModes`, etc.) kept as protocol-shape expression.
- **Versioning**: major bump v1.x.y → **v2.0.0**. Commit
  message carries `BREAKING CHANGE:` footer so `git-cliff`
  derives the bump automatically. README milestone row
  records "v2.0.0: rift retired".
- **Migration messaging**: friendly hint, not error. v2.0 logged one
  line when `FACET_BACKEND` was still set; the hint went with the move
  to CLIKit (t-jxd2).
- **Memory**: `rift-restart-gotcha` and
  `rift-workspace-names-config-reapply` are kept as
  historical (`applies to facet ≤ v1.x` banner added); the
  knowledge they carry stays useful for users running rift
  standalone.

Memory cross-reference: `facet-phase-epsilon-decisions`.

## Mapping to Clean Architecture / DDD

facet's 3-layer split is **Hexagonal (Ports & Adapters)** —
which is the same idea Clean Architecture distills into "the
dependency rule: source code dependencies always point inward."
The DDD tactical patterns also fit cleanly even though the code
never spells them out. This table is the rosetta stone so the
two vocabularies don't drift apart:

| Pattern | facet implementation |
|---|---|
| **Clean Architecture — Domain** (Entity + Repository protocol) | `FacetCore` (`Workspace`, `Window`, `WindowID`, `WindowAction`, `WindowBackend` + `WindowCapturing` protocols) |
| **Clean Architecture — Platform / Infrastructure** (Repository impl) | `FacetAdapterNative` (`NativeAdapter`, `WorkspaceCatalog`, `LayoutTree`) + `FacetAccessibility` (AX helpers) + `FacetCapture` (`SCKWindowCapture`, ScreenCaptureKit, behind `WindowCapturing`) |
| **Clean Architecture — Frameworks & Drivers** (UI) | `FacetView`, `FacetViewTree`, `FacetViewGrid`, `FacetViewRail` (SwiftUI on sill's `ThemeKitUI`, hosted in AppKit panels) |
| **Clean Architecture — Application** (DI + Coordinator) | `FacetApp` (`Controller` + `Main`) |
| **Clean Architecture — Use Case (Interactor)** | *NOT a separate layer* — see below |
| **DDD — Entity** | `Workspace`, `Window` |
| **DDD — Value Object** | `WindowID`, `Palette`, `FontKind`, `CGRect` |
| **DDD — Aggregate Root** | `Workspace` (owns its `windows`) |
| **DDD — Repository** | `WindowBackend` protocol (window management) + `WindowCapturing` protocol (image capture) |
| **DDD — Domain Service** | `Focus.assert` / `Focus.withRetry`, `AXTitles.resolve`, `WorkspaceCatalog` reconciliation, `DisplayGeometry` queries, `scaledWindowRect` |
| **DDD — Domain Event** | `BackendEvent` (consumed via `AsyncStream`) |
| **DDD — Bounded Context** | one binary = one context, no inter-context translation needed |

### Why no explicit Use Case layer

Strict Clean Architecture splits *application logic* (use cases /
interactors) from *coordination* (controller). facet collapses
both into `Controller` because at the current view count (3 — tree,
grid, rail) the use-case shapes are 1-line wrappers around backend
calls plus AX retry — a separate layer would be 100% boilerplate.

The third view (rail, #109) landed without duplicating an operation
across view code paths, so YAGNI still holds. If a fourth view lands
(dock, palette, hover-bar) **and**
the same operation (e.g. "switch + focus this window") starts
appearing in two view code paths, that's the signal to extract a
`FacetUseCases` module. Until then, the rule is YAGNI (memory:
[[design-principles]]).

### Why no ViewModels

Clean Architecture / MVVM patterns usually put a ViewModel
between the View and the Use Case. Since the SwiftUI migration this
section's premise flipped for the overview surfaces: the grid and the
rail ARE view-model-driven now (`GridViewModel` / `RailViewModel`,
@Observable, fed by the Controller's monitors — the tree invariant:
no SwiftUI key handling). The old `OverviewView` callback protocol is
gone with the AppKit views. The tree keeps its `TreeViewModel` seam.

## Threading model (catalog serialization, P6)

The native adapter's mutable state — `WorkspaceCatalog` (the active
catalog), `parkedCatalogs` (per-mac-desktop), and the reconcile
bookkeeping (`trustedNew` / `seenWindowIDs` / `pidToBundleId` / …) — is
**confined to one serial queue, `cliQueue`** (`com.facet.backend.queue`).
Every mutate AND read of that state happens there. This is the single
serialization point that makes the `@unchecked Sendable` on `NativeAdapter`
actually sound (the compiler can't verify queue-confinement, so the
discipline is enforced at runtime by `dispatchPrecondition(.onQueue(cliQueue))`
on the catalog entry points).

How the surfaces reach it:

- **CLI / IPC commands** (`Controller`'s DNC observer fires on `.main`)
  hop to cliQueue via `runBackendCommand { bk in … }`; errors + the
  follow-up reconcile hop back to main. The grid / rail / tree / tag-panel
  callbacks already wrap their backend calls in `cliQueue.async`.
- **The poll + AX-event refresh** (`Controller.refresh`) dispatches
  `workspaces()` → `refreshCatalog()` on cliQueue.
- **Display reconfigure** (a `@MainActor` observer) reads the `NSScreen`
  frames on main (a value snapshot), then does all catalog work in
  `cliQueue.async`.
- **`facet query` reads** (`writeStatus` / `writeQuery` /
  `queryFacetStates`) run on cliQueue too — reads tear against the cliQueue
  writers just as writes do, so they are not exempt.

The one-way rule that keeps it deadlock-free:

> **`main → cliQueue` is ALWAYS `.async` (never `.sync`).
> `cliQueue → main` may be `.sync`** — but only for `NSScreen` reads
> (`activeDisplayRect` / `activeScale`), which AppKit pins to main.

Because main never blocks waiting on cliQueue, main is always free to
service the `cliQueue → main` `NSScreen` hop; the edges form no cycle.
Adding a `main → cliQueue` `.sync` anywhere would close the cycle and
deadlock — don't.

Slide animations (Frame E) span both: the command commits the catalog on
cliQueue, then hands a **value** plan (AX elements + frames) to the
main-confined driver via a single `DispatchQueue.main.async`. The driver
and its settle run on main and touch **no catalog** — the settle only
AX-snaps windows to their final frames and yields a refresh. So the slide
clock (`slideAnims` / timer / `slideInProgress`) is main-confined, the
catalog is cliQueue-confined, and the two never share mutable state.
`Controller.refresh` skips while `backend.isAnimating` so a reconcile can't
AX-fight the in-flight tween.

## Section read-path (projection)

The read-path is spatial: windows live in facet workspaces, and a view renders
one **section** cell per workspace. A workspace desktop's sections come from its
`[[desktop.N.section]]` blocks (none declared → degrade 1:1 to the built-in
by-workspace tree); an isolate desktop synthesizes its 1–2 sections from the single
`[desktop.N]` `match` (see the typed-desktop layer below). The whole projection
surface is pure `FacetCore`, so it is exhaustively unit-tested and the views
stay rendering-only. (t-ec9s retired the old "section-lens" read-path — a
`[[desktop.N.section]]` can no longer be a saved cross-workspace VIEW filter
that renders a window in every section it matches; a section is a workspace
spatial cell, and `isolate` lives only at the desktop layer.)

### The projection (pure)

`FilterProjection.project(workspaces:sections:)` takes the backend's live
`[Workspace]` and the mac desktop's `[DesktopSection]` config and returns a
`Result` — the renderable `[ProjectedSection]` plus loud-but-non-fatal
diagnostics. Two types are deliberately kept apart:

- **`DesktopSection`** — the *config declaration* (`[[desktop.N.section]]`): an
  optional `label` and an optional `layout` seed. That is the whole shape. There
  is NO `type` / `match` / `apply` (t-ec9s) — a stray one is ignored on decode +
  flagged by `config --validate` — and no `unassigned` marker (t-6rbc, below).
- **`ProjectedSection`** — the *projection result*: one rendered unit, with a
  stable `id` (`"ws:<index>"`), a `label`, the `windows` that landed in it,
  `sourceWorkspaceIndex`, and the `sectionType`. (Was `FilterGroup` until the
  Phase D rename retired the forbidden word `group`.)

Per-type semantics (`ProjectedSectionType`):

- **workspace** — the spatial substrate, and the only kind a config section
  declares. Maps positionally onto the live workspaces by *wire index* (the k-th
  workspace section ↔ `workspaces[k]`), takes their windows verbatim, carries
  the layout seed. Membership is MANUAL: you put windows here, and every managed
  window is in exactly one of them.
- **matched** / **holding** — synthesized, never declared: `projectIsolateDesktop`
  mints them for an isolate desktop (the typed-desktop layer below) from its
  `match` — the windows that matched, and (when `show-non-matching = true`) the
  ones that did not, anchor-parked, in a **holding** section with `id =
  "holding:1"`. A held window is not "unassigned": it sits in a facet workspace
  like every other managed window; it just failed a predicate.

**Degrade is a first-class citizen**: a mac desktop with no sections projects
1:1 to by-workspace, byte-identical to the built-in by-workspace tree. The gate
is `FacetConfig.isSectionModelActive`.

### 🪦 orphan + the `unassigned` receptacle — retired (t-6rbc)

An **orphan** was a window belonging to no facet workspace
(`WindowSlot.workspace == nil`), and `unassigned = true` marked the
`[[desktop.N.section]]` "lost & found" receptacle that displayed them (§G). Both
are dead words. Don't re-propose either.

**facet could not mint an orphan.** The only minter was
`WorkspaceCatalog.setOrphan`, whose only caller (`NativeAdapter.orphanWindow`)
lost ITS only caller when t-qtpx removed the ws→lens DnD. So the orphan set was
provably EMPTY for two releases while six modules carried plumbing for it — and
the tree rendered a receptacle section that could only ever be empty: a UI
claiming something facet does not have. Same class of defect as the `lens`
desktop name that t-mqqw killed for lying.

The invariant is now stated **positively, in the type system**: `WindowSlot.workspace`
is `Int`. Deleted with the concept: `setOrphan`, `WindowBackend.orphanWindow` /
`orphanWindows` + the adapter's orphan mirror, `FilterProjection`'s `orphans:`
parameter and its §G leftover pass, `ProjectedSectionType.unassigned`,
`OverviewCell.isReceptacle`, `GridPick.unassigned` / `RailPick.unassigned`, the
`facet query --windows` `workspace: "Orphans"` row, and the `ConfigSnapshot`
writer branch that wrote an `unassigned` label back out (the **auto-promote
zombie** — the one way a retired key could resurrect itself).

**`unassigned = true` is a RETIRED KEY, not merely a removed one — the row is
DROPPED, loudly.** An unknown TOML key is IGNORED on decode, so simply deleting
the field would have let a stale `unassigned = true` row **silently become an
ordinary workspace cell**: the desktop gains a workspace and the user's LAYOUT
CHANGES, with no message anywhere. Silence is the worst available answer, so
`SectionRow.finish` reports the key as retired and returns nil for the row, and
`config --validate` **exits 1 from both channels**: the semantic diagnostic names
the key as retired, and the strict schema reports it as an unknown key. A row with
`unassigned = false` was never a receptacle, so it stays the workspace cell it is:
the diagnostic is a warning, and the schema's report still makes `--validate` exit
1. The daemon stays permissive as always — it logs and boots.
Because the row is dropped rather than promoted, **the effective workspace
substrate is byte-identical to before**: `workspaceSubstrateSections` used to
filter receptacles out of the workspace list, and that filter is exactly what got
deleted.

What survives and must not be confused with it: the isolate desktop's **holding**
section (above). Its windows are anchor-parked, not unassigned. (It used to be
minted as `.unassigned` — precisely the lie t-mqqw renamed away.)

### The filter language (`facet filter`)

`FacetFilter` is a small, total WHERE-clause language (`parse` → AST →
`matches`, with a `description` inverse). It powers an isolate **desktop**'s
`match` (`[desktop.N] type = "isolate"`, below) and, at the config layer, each
`[[rule]]` block's match→tag; the projection overlays the window's workspace
name (`ProjectedWindowFields`) so `match='workspace=Dev'` resolves at the seam.
A malformed match is loud-but-non-fatal (skipped + a diagnostic caret),
matching the CLI philosophy. A window's free-form tags surface to the filter as
the `tag` field, so `match='tag~=web'` matches every window carrying the `web`
tag (`facet window --tag web`).

### The mutating read-path (DnD)

Dragging a window onto a workspace section is a plain membership move: the
window leaves its source workspace and joins the destination (the same effect
as `facet window --move-to N`), and the Controller dispatches the backend op on
`cliQueue`. Every drop lands on a workspace cell and every window comes from one
— there is no receptacle to rescue out of (t-6rbc), no section `match` to satisfy
and no `apply` side-effect (t-ec9s retired both) — auto-tagging on a match is now
the `[[rule]]` block's job (match→tag), and isolate filtering lives at the desktop
layer.

### Where it is consumed

The tree (`TreeViewModel.apply(sections:)` → sill's `ThemedListView`)
renders `[ProjectedSection]` directly, as do the grid and rail
(`GridViewModel` / `RailViewModel`). The read-path is the sole window-grouping
model, and the section list it renders comes from the **typed-desktop layer**
(next subsection): a workspace desktop renders its flat `[[desktop.N.section]]`
blocks (none declared → degrade 1:1 to the built-in by-workspace tree), and a
isolate desktop synthesizes its 1–2 sections from the single `[desktop.N]` `match`.
There is no per-section VIEW filter to toggle and no `facet lens` verb
(t-ec9s) — match-driven membership is a property of the whole mac desktop, always-on
while that isolate desktop is active (`applyIsolatePark`, below).

### The typed-desktop layer (isolate desktops)

A mac desktop is TYPED (t-0sbm): `[desktop.N] type = "workspace" | "isolate"`
— the hierarchy is **mac desktop > section > window**. One ordinal = one
desktop = one type; "both kinds" means two mac desktops. (The former
browser-tab **board** layer — `[[desktop.N.tab]]`, `facet board`, the
switcher bands — was retired by t-0sbm as one concept too many.)

- **`DesktopMeta`** (`DesktopMeta.swift`) — the `[desktop.N]` SINGLE-table
  declaration: `type` + optional `label`, plus the isolate-only `match` /
  `layout` / `show-non-matching`. `configSpec` (`FacetConfig+Spec.swift`) decodes
  it with its section rows, `DesktopRow.finish` (`FacetConfig+Rows.swift`) judges
  the table, and `FacetConfig.resolveDesktops` (`FacetConfig+Decode.swift`) merges
  two spellings of one ordinal. Read via `desktopType(ordinal:)` /
  `desktopIsolate(ordinal:)`. A sections-only config implies `.workspace`. A table
  that breaks a rule takes its section rows along: what would be left is a
  workspace desktop nobody declared.
- **Workspace desktop** — the classic path: `desktopSections(forMacDesktopOrdinal:)`
  returns the flat `[[desktop.N.section]]` list; an empty list makes
  `FilterProjection.project` map each workspace 1:1 (`FilterProjection.swift`).
- **Isolate desktop** — flat (NO sub-workspaces): `effectiveWorkspaceList` seeds
  exactly ONE workspace (named by the desktop `label`, seeded with its `layout`),
  which pins the catalog to N=1 so the active-WS park scope IS the whole
  desktop. `isolateDesktopSections(ordinal:)` synthesizes the projection input —
  one `.matched` section (id `section:0:<label>`), plus the `.holding`
  section (id `holding:1`) when `show-non-matching = true`. The runtime is
  `NativeAdapter.applyIsolatePark`: ALWAYS-ON — every reconcile derives the
  park set from `match` (`IsolatePark.parkSet`, pure), anchor-parks the
  non-matching windows, and asserts the desktop `layout` on the N=1 workspace
  (the `setMode` seam, guarded to fire only on change so bsp split ratios
  survive).
- **Two-world gate** — an isolate desktop is TREE-ONLY (dynamic membership ⇒ no
  fixed picture to thumbnail): `view --open grid` / `view --open rail` there are a loud
  `setError` no-op (`Controller+CLIDispatch.swift`). The same gate
  (`IsolateDesktopGate`) also rejects the workspace-set / active-workspace verbs
  (`workspace --add` / `--remove` / `--move` / `--rename` / `--focus`) and
  `--layout` — an isolate desktop is a flat single always-on workspace (the N=1
  park scope), and a runtime `--layout` would be reverted every reconcile by
  the isolate layout seam. Tile-refinement (`--retile` / `--balance` / `--rotate`
  / `--mirror`) is NOT gated: it mutates the tiled set within the same mode and
  persists exactly as on a workspace desktop.

### One tiling machinery, one active section

There is always **exactly one** [active section](glossary.md#active-section):
on a workspace desktop it is the active workspace, and on an isolate desktop it is
the single synthesized always-on section. (t-ec9s removed the old
`activeLens XOR activeWorkspace` split — there is no section-lens to activate,
so the active section is unambiguously the active workspace.) Real-window
tiling runs the per-workspace machinery on **both** desktop types:

| | workspace desktop | isolate desktop |
|---|---|---|
| Frames | stateful `applyLayout` on the active workspace | `applyIsolatePark` — always-on tile of the `match` set with the desktop `layout` on the N=1 workspace |
| Member set | the active workspace's own windows | the windows matching the desktop's `match`, aggregated across the desktop |
| Effect | tiles + moves the active workspace's OS windows | tiles the matched OS windows + anchor-parks the rest |

On a workspace desktop all **three views render the same ordered list**: the
tree's section headers (`FilterProjection.project` → `[ProjectedSection]`), the
grid's cells, and the rail's carousel cells (with the active section as the
centre **hero**). The grid and the rail take the workspaces themselves, in the
same session display order (`Controller.lastDisplayWorkspaces`), one cell per
workspace: `project` maps a workspace desktop's workspaces 1:1, so the two
inputs cannot disagree, and an isolate desktop's synthesized `matched` /
`holding` sections have no way into the overview — it is tree-only (t-rxke).
Each view lights **exactly one** section, the active one —
**3-view unified highlight**, completed across tree (EX-1), grid (EX-2a), and
rail (EX-2b). `GridCellVM.isActive` / `RailCellVM.isActive` bake the
single-highlight at cell-build time, so the accent draw is identical across
surfaces; cell/window picks funnel through `Controller.activateSection` (the
same throughline the CLI + tree use).

## Non-goals

- **SIP-disabled features in `facet`** — out of scope.
  Mouse-follows-focus / true hide / programmable mac desktops / etc.
  all require SIP off + Dock.app injection, which conflicts with
  facet's "on the Buddha's palm" philosophy (`facet-buddha-palm-principle`).
  If a user genuinely needs them, the answer is a separate
  fork — not a bolt-on in this repo (`facet-deep-core-deferred-to-fork`
  memory).
- **Cross-platform** — macOS-only. Swift + native APIs are the
  comfortable spot.
- **Keyboard shortcut management** — out of scope. facet exposes
  CLI; users wire shortcuts via skhd / Karabiner-Elements /
  hammerspoon (see `facet-cli-surface` memory). This mirrors
  yabai's separation from skhd.
- **App-based rules engine** ("Chrome → WS 2", etc.) — out of
  scope. facet operates window-by-window. New windows land in the
  current active WS; user moves them with `facet window
  --move-to N`.
- **Persistence of workspace state across restart** — out of
  scope for facet itself. WS names are not persisted (optional section
  `label`, else unnamed / index-shown); a `[[desktop.N.section]]` block
  only seeds the WS count + `label` + per-WS `layout` (read-only). Runtime
  rename / layout / catalog mutations are session-only by design.
- **Plugin / extension system, menubar icon, system notifications,
  theme editor GUI, window snapping, global hotkey reservation,
  screen recording, animation customization, UI translation
  (i18n)** — all 9 explicitly rejected 2026-05-24
  (`facet-scope-exclusions` memory). Compose with shell tools or
  do without.

