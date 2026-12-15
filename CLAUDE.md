# CLAUDE.md

Guidance for working in this repository.

## Terminology

All UI / config / code terminology follows
[`docs/glossary.md`](docs/glossary.md) — use the canonical names
(`FacetCore`, `FacetAdapterNative`, `WindowBackend`, `mac desktop`,
`facet workspace`, `facet view`, `isolate desktop`, `AX target`, `pal`,
`loading skeleton`, …), **not** the `Don't call it:` synonyms.
The core concepts are kept strictly apart — hierarchy
**mac desktop (typed) > section > window**: **mac desktop** (= macOS
native Space, TYPED `workspace` | `isolate` via `[desktop.N]`; code
`MacDesktops` / `DesktopMeta` / `[[desktop.N.section]]`, each a workspace
SPATIAL cell now — t-ec9s), **facet workspace** (facet's window grouping;
`WorkspaceCatalog`), **facet view** (UI: `tree`/`grid`/`rail`), **isolate
desktop** (a `[desktop.N] type=isolate` mac desktop: ALWAYS-ON match+layout tile
with non-matching windows anchor-parked, tree-only; t-0sbm — this replaced the
retired browser-tab **board** layer, t-wrd2/#368 → removed t-0sbm). The former
**section-lens** `lens` — a cross-workspace VIEW filter activated by `facet
lens NAME` — was retired t-ec9s (the auto-tag-on-match need its `apply` served
moved to `[[rule]]`), and the surviving desktop type was renamed `lens` →
`isolate` by t-mqqw: the optical metaphor claimed the thing does not touch what
it images, but this desktop tiles the matched windows and anchor-parks the rest,
and leaving it un-parks nothing. **`lens` is now a dead word** — `type = "lens"`
is a loud reject, never an alias.
The **orphan** (a window in NO facet workspace, `WindowSlot.workspace == nil`)
is a dead word too, t-6rbc: **facet could never mint one** — the only minter
(`WorkspaceCatalog.setOrphan`) lost its last caller when t-qtpx removed the ws→lens
DnD — so the tree's lost-and-found receptacle (the `unassigned = true` section) could
only ever be EMPTY: a UI claiming something facet does not have, the same class of lie
`lens` was. **"every managed window is in exactly one workspace" is now a TYPE** —
`WindowSlot.workspace: Int`, not Optional — and `unassigned = true` is a RETIRED KEY
(loud drop; see *Configuration*). **Don't confuse it with the surviving `holding`
section** (`ProjectedSectionType.holding`, id `holding:1`): an isolate desktop's
NON-matching windows, anchor-parked and listed when `show-non-matching = true`. Those
windows ARE assigned to workspaces — holding is alive and unchanged. (It used to be
minted as `.unassigned`, which is precisely the lie t-mqqw renamed away.)
Apple's own SLS / `NSWorkspace` API names stay verbatim.
Adding or renaming a term lands in the same PR as the code change.

## What this is

`facet` — Swift workspace + window manager for macOS. Multiple
views (`--view tree|grid|rail`), native AX/CGS backend
(`FacetAdapterNative`, sole backend since v2.0.0). SIP-on,
public API + AX only. Swift 6, macOS 26+.

## Shared libraries (atelier)

facet rides the swift app family's shared libraries (plan:
[atelier](https://github.com/akira-toriyama/atelier)). facet's theme was
once the family's reference implementation (the north star: never again
say "imitate facet's theme"), but Phase V extracted that theming into
**sill**, and facet itself became a **consumer of the shared libs**. A
responsibility a shared lib owns is **extended on the library side, never
reimplemented**. The exact module → target wiring:
[Package.swift](Package.swift) is the truth.

- **[sill](https://github.com/akira-toriyama/sill)** — shared theming /
  config / CLI foundation. What facet consumes:
  - `Palette` (pure, AppKit-free) — `canonical(_:)` = the single source
    of valid `--theme=` names. Does not break `FacetCore`'s no-AppKit
    rule.
  - `PaletteKit` (`@MainActor`, `ResolvedPalette`) — the substance of the
    `pal` var (re-exported by
    [Sources/FacetView/Palette.swift](Sources/FacetView/Palette.swift)).
    Presets (`ThemeSpec`) are also sill-side.
  - `Effects` — view visual effects (borders etc.).
  - `ConfigSchema` — one declarative `Spec` drives config.toml decode +
    `config --emit-schema` (taplo completion) + `config --validate`
    (sill 1.29.0 bridge, t-0029) → the three cannot drift.
  - `ThemeKit` (AppKit widgets) — `ThemedTextField` is the tree's
    type-to-filter search field (facet-3; the host key monitor needs
    its live `isComposing` / `focus()` handles).
  - `ThemeKitUI` (SwiftUI widgets) — the render surface of all three
    views since the SwiftUI migration (#448 tree / #456 grid / #457
    rail): `ThemedListView` under the tree, `ThemedGrid` under the
    grid, `AnimatedBorderView` for the grid's and the rail's
    `[border]` frame (the tree's border is still facet's own
    `BorderFX` on a `CALayer`). Linked by
    all three view targets — the highest-traffic module on a sill
    bump (see the Package.swift pin comment).
  - `ListCore` (pure) — the tree's DnD math (`DragContext` /
    `DropTarget` / drag candidates); also linked by `FacetApp` for
    the drop route.
  - `GridCore` (pure) — grid math (`nextGridIndex` / fit sizing)
    behind the grid's host-driven keyboard nav.
- **[swift-toml-edit](https://github.com/akira-toriyama/swift-toml-edit)**
  — the family's only TOML implementation (the `Toml` module).
  Originally sill in-tree, split into its own repo at 0.11.0;
  `import Toml` unchanged. facet uses it to parse config.
- **Not self-contained — explore a sill PR for shared candidates**:
  before implementing something app-side, ask "would this end up
  redundant across 2+ apps?" — if so, consider a PR to sill (no
  over-sharing either; zero-debt ≠ share everything).

## Build / run

```sh
swift build                # compile (works on CommandLineTools)
swift test                 # tests — needs Xcode (XCTest); fails on CLT
.build/debug/facet         # raw client (use ./run.sh for the .app bundle)
```

`swift test` needs Xcode — XCTest isn't in CommandLineTools (`no such
module 'XCTest'`). With Xcode installed (`xcode-select -p` →
`Xcode.app`), `swift test` runs locally (915 tests, ~2.4 s); CI runs it
too ([build workflow](docs/architecture.md)). On a CLT-only box,
`swift build` is the bar and CI covers XCTest. (Don't `xcode-select -s`
to switch the global toolchain mid-task — borrow Xcode per-command with
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`
if CLT is the active default.)

`@main enum FacetApp` lives in
[Sources/FacetApp/Main.swift](Sources/FacetApp/Main.swift) (NOT
top-level code in a `main.swift`) so XCTest's executable-target
`@testable import` keeps working once tests land. **Don't reintroduce
a `main.swift` file** — the `@testable import` would break.

### Debugging facet (the agent run loop)

facet is a live GUI agent, so verifying a change means running the
real app and watching it. The loop an AI agent (Claude Code) should
use:

```sh
./run.sh          # build release → kill any running facet → launch Facet.app
./stop.sh         # kill all facet instances (release / dev / raw SwiftPM)
FACET_DEBUG=1 .build/release/facet 2>&1 | tee /tmp/facet-bug-$(date +%H%M%S).log &
                  # foreground server with verbose log (FACET_DEBUG
                  # mirrors to stderr; no --debug flag since #114, it's
                  # env-var-triggered; timestamped so runs don't pile
                  # up); read the file directly to inspect
```

- **The agent may run `./stop.sh` / `./run.sh` / `swift build`
  freely while debugging** — it doesn't need to ask each time. The
  human pilots the panel (clicks / drags / keys) and reports; the
  agent drives build + relaunch. (This pairs with: the agent reads
  `/tmp/facet*.log` directly rather than asking for pasted output.)
- **Host-PC GUI verification needs consent; a Tart VM is free.**
  Building, relaunching, and reading logs are always fine — but
  *driving facet's GUI on the host to verify it* (launching panels,
  `screencapture`, `osascript`-driven clicks — it takes over the
  screen + key focus) **requires the human's OK first**. In a **Tart
  VM** (clean-environment testing — References → *Sandbox / VM
  testing*) verify freely, no consent needed. Two follow-ons for any
  **host** GUI run: (1) when done, **return the working window — the
  VSCode / Claude Code window driving the task — to a clear, visible
  position** so the human can resume; (2) keep a single unattended
  automated GUI sequence to **~10 minutes** as a guideline —
  checkpoint with the human rather than running longer.
- **GUI bugs: observe before theorising.** A screen recording can
  be frame-extracted (`ffmpeg -i in.mov -vf fps=3 f_%02d.png`) and
  the PNGs read directly; `FACET_DEBUG` logs every Controller / Adapter
  hot-path event. Cursor shape + panel position in a frame tell you
  whether a click hit its target — facts, not guesses.
- **When ≥2 fixes haven't worked, isolate in a sandbox.** A pure-
  AppKit `.executableTarget` (no FacetCore / View deps) that opens
  the offending construct in several variant configs A/B-tests the
  OS behaviour without facet's noise. The worked example was a
  `panel-sandbox` executable target (8 `NSPanel` `styleMask`
  variants in a 4×2 grid) — how the chevron → `.resizable` switch
  was found. See References → *Debugging methodology*.

## Non-obvious constraints — read before editing

### Layer rules (the spine of the project)

- **3 layers are non-negotiable**: `FacetCore` is pure logic
  (CoreGraphics OK, NO AppKit / NO backend / NO OS interaction).
  `FacetAdapter*` wraps a backend (AX/CGS today) and is the
  *only* place those types appear. `FacetView*` is GUI-only.
  Crossing layers always means there's a missing protocol.
- **Backend-specific types stay inside their adapter module**.
  Conversion to the backend-neutral
  [Sources/FacetCore/Models.swift](Sources/FacetCore/Models.swift)
  types happens at the seam. Views and controller must never see
  adapter-internal types.
- **Views talk to the `WindowBackend` protocol, never to a
  concrete adapter directly**. This is what kept the Phase ε rift
  retirement a one-module swap, and is what lets future adapters
  land without touching view code.

### View-layer contracts — keep them intact

- **`pal` is a `@MainActor` module-level var** — defined in sill's
  PaletteKit (`ResolvedPalette`) and re-exported through
  [Sources/FacetView/Palette.swift](Sources/FacetView/Palette.swift).
  Every view file references `pal.foreground`, `pal.muted`,
  `pal.primary`, etc. in dozens of places. Don't rename the `pal`
  var to `Theme.current` or similar; it would touch ~hundreds of
  view-side lines for zero behavior gain. (The Tailwind-style field
  names — `foreground` / `muted` / `primary` / … — come from sill's
  Phase-V `ThemeSpec`; the `pal` var name itself stays.)
- **Theme presets live in sill, not facet.** `ThemeSpec` presets
  (`.terminal` / `.dracula` / `.system`, …) are pure `Sendable`
  values (UInt32 hex). The `@MainActor` constraint is on the
  *resolved* side (`ResolvedPalette` / `resolve(_:)`) because
  `NSColor` isn't `Sendable` under Swift 6 — don't resolve a
  palette to `NSColor` off the main actor.
- **Window titles are AX-resolved**. `AXTitles.resolve` reads
  `kAXTitle` directly, short-TTL cached, only off-main. Don't
  assume `Window.title` is populated by the backend alone.
  (Memory: [[window-titles-ax-resolved]].)
- **No `NSScrollView` is left in facet** — every list scrolls inside
  sill's `ThemedListView` (the tree since #448 / t-67th, the tag and
  section editors since t-2d89), so `FlippedClipView` and facet's own
  `ThemedScroller` are gone. A list that seems to need an AppKit scroll
  view is a sill gap, not a facet class.
- **The tag editor and the section editor are a state machine under a
  SwiftUI skin** (t-2d89). What a gesture does lives in the pure
  `TagEditState` / `SectionEditState` (`FacetView`, pinned by their
  tests); `TagEditPanel` / `SectionRenamePanel` render it on sill parts
  in an `EditPopover` shell and carry out the returned effect. A field
  rewrite goes through the field's `ThemedTextFieldHandle`, which
  refuses while the IME composes — so does a row click. The two editors
  share ONE slot (`EditorSlot`, opened only through
  `Controller.presentEditor`): opening either closes the other, and the
  activation the first one set carries over (t-67hz ⑩).
- **The drag-state lifecycle is a backend round-trip flag**, not a
  mouse-event flag. Don't clear it on `mouseUp` — clear it when the
  backend confirms the move. Memory:
  [[grid-drag-state-lifecycle]].

### M2 / M5 boundaries

- **Native adapter is the sole backend** (v2.0.0 retired rift).
  M5 complete: Phase α (workspaces + focus + AX
  events), β (anchor hide, closeWindow), γ (BSP + stack tiling,
  AX-role auto-float for
  sheets / dialogs / palettes; tiling CLI = `facet workspace
  --layout NAME` / `--retile` plus `facet window --toggle-float` /
  `--toggle-orientation` / `--cycle-stack next|prev` — reshaped to
  the subject-verb form by Theme C #81/#82), δ (display
  reconfigure), ε (rift retire) all shipped. See `facet --help`
  and [docs/architecture.md](docs/architecture.md) for the contracts.
- **AX helpers live in `FacetAccessibility`** (extracted at M5;
  sole consumer now is `FacetAdapterNative` after Phase ε
  retired rift). `AXFocus`, `AXTitles`, `Focus.assert` /
  `withRetry`, `AXGeom` (window lookup / position / size / close
  button), `Displays` (screen-containing-point), and
  `WindowEventObserver` (per-app AX subscription) all live here.
  New AX code goes here unless it's truly backend-specific.
- **Per-mac-desktop workspaces** (memory
  [[facet-per-native-space-ws]]): each mac desktop (native macOS
  Space) keeps an independent `WorkspaceCatalog`. `NativeAdapter`
  parks the active catalog by mac desktop id and swaps in the
  destination mac desktop's in `refreshCatalog`. The active mac
  desktop id + Mission-Control ordinal are read via **read-only**
  private SkyLight (`MacDesktops` in
  `FacetAccessibility`: `SLSGetActiveSpace` /
  `SLSCopyManagedDisplaySpaces`, dlsym-bound — Apple's SLS symbol
  names stay as-is). **READ-only is the rule** — facet never moves a
  window across mac desktops (that needs SIP-off; see
  [[facet-hide-fork-scope]] method 4). SkyLight unavailable →
  `activeMacDesktopID == 0` → one shared catalog (pre-feature
  behaviour). `[[desktop.N.section]]` config keys by ordinal; catalog
  state is session-only (never persisted), rebuilt from live windows on
  restart. **A mac desktop may be TYPED** — `[desktop.N]` is a SINGLE
  table with `type = "workspace" | "isolate"` (t-0sbm; one ordinal = one
  desktop = one type; a sections-only config implies `workspace`). A
  **isolate desktop** carries `match` (required) + `layout` /
  `show-non-matching` / `label` directly on the table: while that mac
  desktop is active, facet ALWAYS tiles the matched windows with the
  isolate `layout` and anchor-parks the rest (`applyIsolatePark`; flat —
  `effectiveWorkspaceList` seeds exactly ONE workspace). Isolate desktops
  are TREE-ONLY: `--view grid` / `--view rail` there loud-reject. See
  the glossary `### isolate desktop` +
  [docs/architecture.md](docs/architecture.md) "The typed-desktop
  layer". (The former board layer — `[[desktop.N.tab]]`, `facet board`,
  the switcher bands — was retired by t-0sbm.) **Opt-in rule**: any
  `[[desktop.N.section]]` OR `[desktop.N]` block makes facet
  manage ONLY configured mac desktops — others are hands-off (no
  adopt/park, empty `workspaces()` → Controller's empty-list guard
  hides the panel). No `[[desktop.N.section]]` / `[desktop.N]` at all
  → every mac desktop managed with the global default (`FacetConfig.isMacDesktopManaged`
  gates on EITHER form). **Opt-in is declared by the TEXT, not by the
  survivors** (t-r5yz): a config whose desktop blocks ALL fail to decode
  manages **nothing** — it does not "recover" into managing every desktop.
  The two cases look identical from the decoded config (both yield zero
  desktops), so `FacetConfig.declaresDesktopBlocks` reads the raw headers
  to tell them apart. Seizing desktops the user never configured, because
  the block naming them had a typo, is the one way a typo COULD break the
  layout — don't reopen it.
  **A workspace section may be named from config via an optional `label`**
  (§A / t-0018 reversed the old "never named from config" rule; the old
  `[desktop.N]` by-name seed stays retired). Every `[[desktop.N.section]]`
  is a workspace SPATIAL cell now (t-ec9s dropped the section `type` /
  `match` / `apply`); a non-empty `label` names the workspace, an empty /
  absent `label` leaves it UNNAMED — displayed by its 1-based index (§B
  retired the emoji auto-name pool `WorkspaceNaming`; all section headers
  compose via `sectionDisplayLabel(index:label:)` → `index` or
  `index (label)`, §D). The `label` is OPTIONAL; within one mac desktop a
  non-empty `label` must be unique (loud
  warn + first-wins; empty labels may repeat — name resolution targets only
  labeled workspaces, unnamed ones are index-addressed). Runtime
  `facet workspace --rename` still overrides. (Identity is keyed on the
  stable section id, not the label — see [[facet-pivot-section-lens-model]].)
- **Loading skeleton is CLI-triggered, not auto** (`facet --view tree
  --loading MS`): macOS exposes no pre-mac-desktop-switch hook, so
  facet can't detect a switch early enough to mask the flicker.
  Instead an external tool (chord) fires `--loading` *before* the
  switch keys; `Controller.showLoading` raises the tree panel's
  skeleton (`LoadingSkeleton`, painted by `PanelHost`), held until the
  tree's content (rows, selection, mac desktop) next *differs* from what
  it was raised over (auto-clear) or `MS` elapses (cap). Don't reintroduce a
  backend-event / activeSpaceDidChange auto-trigger — it's always too
  late (the mac desktop commits ~0.7s post-keypress). Memory:
  [[facet-per-native-space-ws]].
- **A user-hidden window gives up its tile slot** (Cmd+H / Cmd+M).
  `WorkspaceCatalog.reconcileHidden` detaches an `isOnscreen=false`
  managed window from its layout so the neighbours reclaim the slot,
  keeps it in `windowMap` (WS assignment + marks survive), and
  re-attaches it at the tail when it returns on-screen. facet's own
  parking uses the on-screen anchor sliver (`isOnscreen` stays true),
  so only a genuine user hide triggers this — never facet itself. The
  tree shows the window dimmed with a `hidden` badge; clicking it
  restores (`WindowBackend.revealWindow`: unhide app + un-minimize +
  focus). Detection is AX-event-driven (≈0.3s) with the 2s poll as a
  safety net, behind a two-tick gate that ignores the Space-switch
  off-screen transient. Memory: [[facet-window-policy]].
- **Bundle id is `com.facet.app`** (M2 done). See
  [package.sh](package.sh) at repo root. The id keys the TCC grant
  and self-signed cert identity — don't change it.
- **`setup-signing-cert.sh` widens the key's partition list** to
  `apple-tool:,apple:,codesign:`, password asked on the terminal, only
  when the key lacks `apple:` (t-wc1c, mirroring chord#237/#238).
  `security import -A` leaves it at `apple-tool:`, which keeps
  `codesign` out: `errSecInternalComponent` over ssh, a SecurityAgent
  dialog in a GUI session. A usable key must stay a silent exit 0:
  capsule's `verify.sh` runs the script (`--silent`) on every verify of
  a facet profile, unattended, output in a log, and a failure stops the
  run. Without a terminal, a key that needs the list is exit 1 with a
  message; the terminal test is taken BEFORE the default tee, since the
  tee makes stderr a pipe for a person too. `-l "facet Local Signing"`
  matters: without it every signing key in the keychain gets the list.
  Read the list back with `security dump-keychain -a` in a session with
  the keychain unlocked (a locked one shows no `partition_id` entry).
  The script uses `/usr/bin/openssl` (LibreSSL) without `-legacy`, so it
  no longer depends on Homebrew's openssl.

### CLI surface

- **Symmetric per-view ops**: ``--view NAME``,
  ``--hide NAME``, ``--toggle NAME``. Adding a new view
  (dock, palette, hover-bar, …) only needs an entry in
  ``Main.canonicalViews`` + matching cases in
  ``Controller.dispatchView/Hide/Toggle``. Keep this pattern —
  don't reintroduce per-view bespoke flags.
- **``facet section`` addresses ANY section (a workspace cell OR an isolate desktop's
  synthesized ``matched`` / ``holding`` section) by its 1-based tree-order index or its
  label** — the unified addressing layer. ``--focus N|LABEL`` (switch workspace / — a
  synthesized section has no workspace behind it — focus its FIRST window via the unified
  ``focusFirstWindow(inSectionID:)``, since the section-lens ACTIVATE concept was
  retired t-ec9s; resolves via ``addressableSections()`` reading ``lastSections``).
  There is no third kind: the ``unassigned`` lost-and-found receptacle went with the
  orphan concept (t-6rbc).
  ``--rename N "label"`` sets the display label at runtime (§E):
  - **workspace** → catalog ``renameWorkspace``;
  - **an isolate desktop's ``matched`` section** → renames the DESKTOP, i.e.
    ``[desktop.N] label`` (t-j7ps). Session-only ``Controller.isolateLabelOverride``,
    applied at the projection seam by the pure ``applyIsolateLabelOverride``, and
    **persisted through the snapshot** (``ConfigSnapshot.Overrides.isolateLabel``)
    on the SAME terms as ``--match``. No backend call — a label moves no windows.
  - **an isolate desktop's ``holding`` section** → **loud reject**: it is synthesized
    by SUBTRACTION from the match, its label is a hardcoded ``""``, and there is no
    config key to write a name to. (The reject lives in ``renameSection``, where the
    section KIND is known — NOT in ``IsolateDesktopGate``, which only sees a payload
    string. Don't "tidy" it back into the gate.)
  - empty → revert.

  ⚠️ **The isolate label override is ORDINAL-keyed, and applied to the projection's
  OUTPUT — never its input.** The matched section's id is ``section:0:<label>`` with
  the CONFIG label baked in, so an id-keyed rename MOVES ITS OWN KEY and evaporates
  on the next reconcile. That desync already happened once (it is why
  ``isolateMatchOverride`` is ordinal-keyed). Same reason ``reloadConfig`` must drop
  a stale label override when the config ``label`` changes: otherwise the snapshot
  re-bakes the forgotten override and auto-promote silently reverts the hand edit.

  ``--match N "expr"`` retargets an isolate desktop's match (session-only ordinal-keyed
  ``isolateMatchOverride``, D6; pushed to the adapter's ``setIsolateMatch``
  so display + park stay in lock-step). Identity stays on the stable section id.
  GUI twin = the tree header right-click ``Section ▸ Rename`` (``beginSectionRename`` →
  ``SectionRenamePanel``) + ``Edit match`` (``beginSectionMatchEdit``, isolate desktop) —
  it lands on the SAME ``renameSection``, so CLI and GUI cannot diverge. (Before
  t-j7ps the GUI bypassed the gate that refused the CLI — a CLI-first violation —
  and its rename was then dropped on the floor by a snapshot writer with nowhere to
  put it.) Wire ``section-rename:<index>:<label>`` splits once so a label may contain ``:``.
- **The two-world gate — what an isolate desktop refuses** (``IsolateDesktopGate``
  in ``FacetCore``, the single home; ``Controller`` consults it once before
  the DNC ``switch``, and again in ``dispatchView`` / ``dispatchToggle``):
  - **TREE-ONLY** — `--view grid` / `--view rail` (and their toggles) are a
    loud ``setError`` no-op: an isolate desktop's membership is dynamic, so there
    is no fixed picture to thumbnail. The tree renders its 1–2 synthesized
    sections (``FilterProjection.projectIsolateDesktop`` — matched + optional
    non-matching holding; t-ec9s decoupled it from the config ``DesktopSection``).
  - **Workspace-SET + active-workspace verbs are refused too** — ``workspace
    --add`` / ``--remove`` / ``--rename`` / ``--move`` / ``--focus``, and
    ``workspace --layout``. An isolate desktop is FLAT
    (``effectiveWorkspaceList`` seeds exactly ONE workspace), so they have
    nothing to act on — and ``--add`` actively breaks the N=1 invariant the
    anchor-park scope relies on. (``section --rename`` was in this list until
    t-j7ps; it now renames ``[desktop.N] label``. The gate is a payload-string
    classifier — a per-section-KIND reject cannot live in it.)
  - **Tile REFINEMENT is deliberately NOT gated** — ``--retile`` / ``--balance``
    / ``--rotate`` / ``--mirror`` refine the tiled set within the same layout
    mode, so they take effect and persist exactly as on a workspace desktop.
    Window verbs, scratchpad verbs, tags, ``section --focus`` and ``section
    --match`` work there too. Don't "tidy" these into the gate.

  (``facet board`` was removed with the board layer, t-0sbm.)
- **The tree opens in keyboard-nav (active) mode directly** —
  there is **no ``--active`` modifier** (it was folded into
  ``--view tree`` itself; the flag, the ``view:tree+active`` DNC
  mod, the ``activeFlag`` parse + its two validations were all
  removed). ``--view tree`` and a toggle-on (``--toggle tree``)
  call ``enterActive`` — flip activation policy to ``.regular`` +
  take key — so ↑↓ / Enter / search (``s``) / tag-manage (``t``)
  work the instant the panel appears (Spotlight-style; a hotkey
  jumps straight in). **#66 is preserved by handing key BACK
  before focusing**: acting on a row (a SwiftUI row click →
  ``PanelHost.onActivateRow``, or Enter → ``activateTreeCursor`` —
  both land in ``Controller.activateTreeRow``, the one routing
  helper) calls ``exitActive(restore: false)`` FIRST, so
  facet relinquishes key and a same-app window focuses via public
  AX (the panel's ``canBecomeKey`` is gated by sill's
  ``ShellPanel.keyMode`` — ``.never`` until ``PanelHost.makeKey``;
  a click never leaves the panel holding key *while* focusing).
  The panel settles back to passive — the resting state — after
  any interaction. The ``Desktop N`` header right-click (Search →
  ``enterSearchFromMenu``) still self-activates. **facet boots
  agent-only** — no panel at
  launch (the ``default-view`` config key was removed): a tree
  appears only via an explicit summon (``--view tree`` / a chord
  hotkey), which always ``enterActive``s, so facet never steals
  focus at launch *and* a shown tree is never keyboard-dead. Grid
  is always key/active by construction; the rail is always
  passive. Memory: [[facet-same-app-window-focus-skylight]].
- **``--edge top|bottom|left|right`` is a modifier too** (M9-3),
  only meaningful with ``--view rail`` (becomes ``view:rail+edge:NAME``
  on the DNC); ``--edge`` without ``--view rail`` is a loud
  ``exit 2``. It picks which screen edge the rail's strip docks
  against (`mac desktop`-independent); the strip axis drives which
  arrows browse (top/bottom → ←/→, left/right → ↑/↓). Config seed
  is ``[rail] edge`` (silent clamp→bottom). The strip header stays a
  horizontal band on every edge (no text rotation — a vertical stack
  of label/thumbnail cells).
- **Strip/hero split is `[rail] strip` (% of the SHORT screen
  edge)**, a CAP on the thumbnail scale; the hero fills the rest.
  Short-edge-based (NOT the cross axis) so it stays balanced in any
  orientation / on any display size — the cross-axis fraction over-
  thickened the strip in portrait (cross = the long edge). The
  thumbnails are **justified**: they grow so the shown cells fill the
  run with one ``railCellGap`` between them (even, tight gaps, ≈ full
  width), capped by ``strip``; only when too few cells would exceed the
  cap does the group stop growing + centre with end margins. The band
  then **auto-fits** the actual thumb (so ≤ ``strip``%). ``[rail]
  cells`` is the **upper bound** on cells shown (``visible =
  min(cells, n)``); the rest rotate. No odd-forcing — the active is
  pinned to centre via offset 0 regardless of parity. Pure helper
  `railScaledPads` (short-edge-scaled gaps) lives in FacetCore. Memory:
  [[facet-rail-decisions]].
- **The rail is an active-centred CAROUSEL** (2-b): the active
  workspace is pinned to the strip centre, the rest fan out
  circularly, and the browse arrows ROTATE the strip (centre = the
  selection; Return / click switches to centre + closes). More than
  ``[rail] cells`` workspaces rotate through with a both-ends peek —
  there is **no scroll**. Geometry is pure (`railBands` /
  `railCarouselOffsets` in FacetCore, unit-tested). This replaced the
  M9-4 fit-or-scroll model; don't reintroduce `scrollOffset` /
  `railScrollToShow`. Design: memory `[[facet-rail-decisions]]`.
- **No bare-flag tree aliases**. ``--show`` / ``--hide`` /
  ``--toggle`` standalone were dropped — every view op specifies
  NAME explicitly (and ``--active`` was removed entirely — see the
  tree-opens-active note above). Keeps the canonical form
  unambiguous (no "is ``--hide`` short for ``--hide tree`` or
  is it the legacy bare verb?" surface area). Shorthand is the
  user's shell-alias problem, not facet's. Reintroducing bare
  flags also means reintroducing per-view dispatch ambiguity
  when a new view (dock, palette, …) lands.
- **``--view NAME`` is idempotent (show)**, not toggle. To
  toggle, use ``--toggle NAME``. Do not regress to toggle-on-show.
- **Typo rejection is loud**: unknown view / theme names
  ``exit 2`` with a stderr message. Silent fallback is
  deliberately not offered — typos should fail visibly.
- **State-changing scripts honour ``--dry-run`` and tee a log
  by default**. Any script that mutates the user's environment
  (screen recording, mouse events, network posts, file writes
  outside the repo) ships:
  - ``--dry-run`` — print what would happen instead of executing
    (clig.dev *robustness*: make state changes preview-able).
  - tee of stdout/stderr to ``/tmp/<script>.log`` *on by default*
    so reruns + agent inspection are easy; ``--silent`` opts
    out. The inverted polarity (log-on by default, not
    ``FACET_DEBUG``-gated like the app) reflects the different
    audience: scripts are run rarely + interactively, the app
    runs continuously.

  The application CLI itself (``facet --view *`` etc.) is
  idempotent / DNC-broadcast and doesn't need ``--dry-run``;
  its logging is ``FACET_DEBUG``-gated for the opposite reason
  (long-lived server, default-quiet stderr). This rule applies
  to repo-local automation, not to the app surface.

### Logging

- **`Log` lives in `FacetCore`** so both adapters and view modules
  can call it without crossing layer rules. Two functions:
  ``Log.line`` (always on, for end-user-visible operational events
  like AX focus mismatches) and ``Log.debug`` (gated by the
  ``debugMode`` global, set from the ``FACET_DEBUG`` env var at
  startup — run.sh sets it; brew / raw ``open Facet.app`` stays quiet).
- **Both write to `/tmp/facet.log`**; ``FACET_DEBUG`` also mirrors to
  stderr so foreground users see events live and bug reports can
  capture them with ``2>&1 | tee bug.log``. Non-debug runs stay
  quiet on stderr so a backgrounded ``facet &`` doesn't pollute
  the launching shell.
- **Use ``Log.debug`` liberally** in Controller / Adapter /
  EventSource hot paths. It costs one bool check when disabled.
  Skip view-side handlers (mouseMoved etc.) — they fire too often
  to be useful even with the gate.

### Configuration

- **`config.toml` at the repo root is the source-of-truth template**.
  Users `curl` it into `~/.config/facet/config.toml` (see
  [README.md](README.md) Install section). **The app only reads it**
  — never writes, never auto-generates an example, never persists
  runtime overrides to disk. Don't reintroduce
  `FacetConfig.writeExampleIfMissing()` or a UserDefaults theme
  store; both were removed deliberately to keep the file the only
  thing the user has to look at to know what facet will do.
  Memory: [[config-default-behavior]].
- **The ONE sanctioned write to config.toml is startup `auto-promote`**
  (t-hdxb, opt-in). With `[config] export-path` set, facet *auto-exports*
  a live **snapshot** of the effective config to that separate file on
  every session edit (rename / isolate match / layout / tag vocab) — a
  surgical write via swift-toml-edit that leaves config.toml untouched.
  With `[config] auto-promote = true`, the NEXT launch promotes a snapshot
  that is strictly newer than config.toml onto it (overwrite + load), so a
  hand-edit between sessions still wins (mtime guard). This is the sole
  carve-out from "never writes config.toml": it happens once, at startup,
  only on opt-in, and only from a newer snapshot. `reloadConfig` / the
  watcher / `config --validate` still never write. `FacetConfig.load`
  stays read-only; the promote lives in the separate
  `bootstrapWithAutoPromote`. The snapshot writer is `ConfigSnapshot`
  (pure) driven by `Controller.markConfigDirty`. Memory:
  [[config-default-behavior]].
- **Runtime CLI overrides are session-only**.
  `facet --theme cute` swaps the palette in memory but does NOT
  persist. To make it stick, edit `~/.config/facet/config.toml`.
  Same goes for `--view ...` (toggles, doesn't change default).
- **All TOML keys clamp out-of-range / unknown values to defaults**
  rather than rejecting. A typo can never break the layout — the
  user just gets the default for that one key. The `effective*`
  accessors on `FacetConfig` are where the clamping lives; always
  read through them, never the raw Optional fields.
- **A CLAMP is silent-ish; a DROP is loud** (t-r5yz). Clamping is not the
  only thing decode does — some blocks are discarded WHOLE (an isolate
  desktop with no `match`, a `[[rule]]` with no apply key, a zero-constraint
  `[[exclude]]`), and a discarded block is not a defaulted value: the user
  wrote something and facet kept none of it. Every such drop appends a
  `ConfigDiagnostic(.error, …)` to `FacetConfig.diagnostics`; a survived-but-
  ignored key appends `.warning`. **Severity is DATA, not control flow** —
  the two consumers read it differently and that is the whole design:
  - the **daemon** (`Controller.logConfigWarnings`) logs every severity and
    **boots regardless**. A broken config never refuses to start.
  - **`facet config --validate`** promotes `.error` to **exit 1**. It is the
    tool whose entire job is "what will facet do with this file?", so
    "config valid" over a thrown-away desktop was a lie.

  Adding a decode path? Classify by ONE rule: **wrote-it-and-lost-it →
  `.error`; value-clamped → `.warning`.** Decoders REPORT, they don't
  `Log.line` for themselves (that would only reach stderr under
  `FACET_DEBUG`, which is how the silence happened).
- **A RETIRED key is DROPPED, loudly — deleting the field is NOT retiring the key**
  (t-6rbc). An unknown TOML key is IGNORED by decode, so a key you merely delete from
  the model does not vanish from the user's file: the row survives and gets re-decoded
  as **something else**. `unassigned = true` on a `[[desktop.N.section]]` is the worked
  example — dropping the field alone would have let a stale receptacle row silently
  PROMOTE to an ordinary workspace cell: the mac desktop gains a workspace and the
  user's LAYOUT CHANGES with no message anywhere. So the decoder KEEPS a branch for the
  retired key and throws the ROW away: `DesktopSection.parse` returns
  `(nil, "…retired…")` → a `ConfigDiagnostic(.error)` → `config --validate` exits 1
  (from BOTH channels — the semantic diagnostic names it as retired, and the strict
  schema reports it as an unknown key). The daemon stays permissive as always: it logs
  and boots. Dropping rather than promoting is also what keeps the effective workspace
  substrate **byte-identical** to before (`workspaceSubstrateSections` used to filter
  receptacles out of the workspace list — that filter is what got deleted).
  **Retiring a key, the checklist**: (1) match it in the decoder and DROP the row /
  block, naming the task id in the note; (2) match **every value** — a retired
  `unassigned = false` is just as retired, and letting it fall through conjures the
  same phantom workspace by the back door; (3) **kill any writer that could emit it
  again** — the `ConfigSnapshot` branch that wrote `unassigned` back out was the
  AUTO-PROMOTE ZOMBIE, the one way a retired key could resurrect itself onto
  config.toml. Silence is the worst possible answer here: an ignored key is a
  behaviour change you never told the user about.
- **Section-scoped > bare top-level when adding TOML / CLI surface**.
  New TOML knobs go under a named ``[section]`` — even if the same
  key (``color``, ``size``, …) repeats across sections — over a
  bare top-level key that other sections implicitly inherit. Each
  section then reads as a self-contained unit (grep ``[section]``
  shows every knob that affects it). Same rule for new CLI options:
  scope under the verb / subcommand they affect over a global
  top-level flag. *want / better*, not *must* — relocating an
  existing bare key into sections is an acceptable breaking change
  when the readability win is clear, but don't refactor for the
  rule alone. Example — preferred:

  ```toml
  [foo]
  color = "red"
  length = "short"

  [bar]
  color = "red"
  size = "xl"
  ```

  Avoid:

  ```toml
  color = "red"

  [foo]
  length = "short"

  [bar]
  size = "xl"
  ```

### Workflow

- **Don't push without explicit OK**. Quality-first phased
  workflow (memory [[grid-view-work-style]]). Commit locally
  freely; pushing / merging waits for Tommy's go.
- **PR-based, no direct main push** (since v1.0.0). `main` has
  branch protection: a PR is required to merge, `build` + `lint`
  status checks must be green (strict / up-to-date), force-push
  and deletion are blocked. `enforce_admins` is off, so the
  maintainer can bypass for an emergency hotfix. Flow: feature
  branch (`docs/` / `feat/` / `fix/` prefix) → push →
  `gh pr create --assignee @me` → squash-merge
  (`gh pr merge N --squash --delete-branch`). If you accidentally
  commit on local `main`: `git branch <topic>` to save it, then
  `git reset --hard origin/main`, then PR the branch. See memory
  [[pr-conventions]].
## Conventions

- **Commit messages**: gitmoji-driven — `<:gitmoji:>[(<scope>)][!] <subject>`,
  where the leading `:code:` IS the type (the Conventional `<type>` word is
  retired; legacy `<type>(scope):` tokens are accepted and ignored by the lint,
  so old history still passes). Full spec:
  [CONTRIBUTING.md](https://github.com/akira-toriyama/.github/blob/main/CONTRIBUTING.md);
  `glyph rules` is the machine source of truth. Install the local hook once per
  clone: `glyph hook install`.
- **README is English-only** ([README.md](README.md)), per the fleet
  [doc-consistency-policy](https://github.com/akira-toriyama/.github/blob/main/docs/doc-consistency-policy.md).
  Update it when user-visible behavior changes.
- After source edits, **`swift build` must pass** before finishing
  a turn.

## References

External material that informed facet's API / architecture
decisions — Hexagonal/CA/DDD, commit conventions, CLI design,
Swift/Apple, macOS platform, GitHub/CI, packaging, sandbox/VM.
Moved out of this file to keep it lean: see
[docs/references.md](docs/references.md). Each entry carries a
`(reviewed YYYY-MM-DD)` freshness stamp (memory
`external-reference-selection`); re-check on any 6+ month gap.


## Roadmap board / task tracker

facet's tasks live on the furrow board in the private repo
[`akira-toriyama/projects`](https://github.com/akira-toriyama/projects);
the operating rules are its
[CLAUDE.md](https://github.com/akira-toriyama/projects/blob/main/CLAUDE.md).
