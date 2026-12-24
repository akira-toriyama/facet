# facet — capability table (the sill-migration baseline)

What facet can do **today**, written down before the rest of the UI moves onto
sill, so every migration step has a fixed thing to be measured against. The
rule it serves: **a migration never removes a capability.** A row of this table
leaves only by an explicit decision of the maintainer, recorded on the row
itself (what was decided, when, and why) — never by a refactor that quietly
stopped doing it.

- **Measured at:** facet `main` `9acaa55` (= release `v8.0.0` + CI / docs
  commits only), sill pinned at `9.0.0` (`d5c0439`).
- **How:** read from the source — the `--help` text and the CLI parsers
  (`Sources/FacetApp/Main.swift`, `FacetApp+Client*.swift`), the key monitors
  (`Controller+ActiveMode.swift`, `Controller+Grid.swift`,
  `Controller+Rail.swift`, the panel controllers), the config spec
  (`config.schema.json`, emitted from `FacetConfig+Spec.swift`), `package.sh`
  and the Homebrew formula. **Nothing here was exercised on a Mac for this
  document.** A row that a task proves wrong is corrected in that task's pull
  request.
- **Who reads it:** each task that replaces a surface copies the rows of that
  surface into its acceptance list, ports the behaviour into tests before it
  deletes the old implementation, and checks the rows again on the VM gate.

Terms follow [glossary.md](glossary.md).

## 1. Surfaces and what renders them today

The implementation column is the migration's work list: everything that is not
a SwiftUI view, a sill part, or one of sill's three AppKit floors (the IME edit
core, the non-activating window shell, selectable rich text) still has to move.

| Surface | What the user sees | Rendered by today | Target |
|---|---|---|---|
| tree view panel | the long-lived panel: pinned "Desktop N" band, search field, sections and window rows | sill `makeWindowShell` panel (`ShellPanel`, `resizable`, key gated by `keyMode`; t-yv9m) → one `NSHostingView` of SwiftUI `TreePanelView`: sill `ThemedBackdropView`, `DesktopBandView`, `TreeContentView` → sill `ThemedListView`, sill `AnimatedBorderView` (t-97k7) | done |
| "Desktop N" band | grip dots + desktop label + hairline; drag moves the panel, double-click resets it, right-click opens the desktop menu | SwiftUI `DesktopBandView` (`GripDots`; t-yv9m), which also takes the first click and shows the open hand; the three gestures run in `PanelHost`'s mouse monitor (t-97k7) | done |
| search field | type-to-filter, IME-aware, clear button | sill `ThemedTextField` (AppKit IME floor) | stays (floor) |
| loading skeleton | grey bars over the tree while a mac-desktop switch settles | SwiftUI `TreeSkeletonView` over sill `ThemedSkeletonView` (t-czwh), an overlay of the list in `TreePanelView` (t-97k7) | done |
| line pets | arcade sprites walking the tree panel's border | sill `LinePetsView(lapSeconds:)` in a sill `OverlayShell` riding the panel through `ChildOverlayGlue` (t-yv9m) | done |
| hover preview | a captured image of the window under the tree cursor / pointer | `PreviewOverlay`: SwiftUI `PreviewCard` in a sill `OverlayShell` (t-yv9m) | done |
| real-window DnD prediction | while a real window is dragged: the layout the drop would produce | `DndPredictionOverlay`: SwiftUI `DndPredictionView` (`Canvas`) over the pure `dndPredictionSlots`, in a sill `OverlayShell` (t-yv9m) | done |
| context menus | every right-click / `m` menu, on all three facet views, and the tag editor's Rename / Delete | sill `ThemedMenu`, a new one per open; `ViewContextMenu` builds the rows and holds the one open menu (t-5yt5) | done |
| tag editor | per-window tag checklist, tag create / rename / delete | `TagEditPanel`: SwiftUI over sill `ThemedTextFieldView` (IME floor, driven through its handle) + `ThemedListView`, in a sill `makeWindowShell` panel (`EditPopover`); behaviour in the pure `TagEditState` (t-2d89) | done |
| section rename / match editor | rename a section; for an isolate desktop's matched section also edit `match` with an alias checklist | `SectionRenamePanel`: the same parts and shell; behaviour in the pure `SectionEditState` (t-2d89) | done |
| grid view | full-screen overlay, one cell per section with live thumbnails | sill `makeWindowShell` + SwiftUI `GridContentView` over sill `ThemedGridView`, sill `AnimatedBorderView` | done |
| rail view | full-screen overlay: hero + carousel strip | sill `makeWindowShell` + SwiftUI `RailContentView`, sill `AnimatedBorderView` | done |

## 2. tree view

| Capability | Notes |
|---|---|
| Opens only on an explicit summon (`view --open tree`, `view --toggle tree`), never at launch | facet boots agent-only |
| Opens straight into keyboard navigation (takes key, Spotlight-style) | acting on a row hands key back first, so a same-app window can be focused |
| Sections in tree order: workspace sections (`workspace · N (label)`, the active one emphasized: accent + semibold), or on an isolate desktop the `matched` section (`matched · N (label)`) and, with `show-non-matching`, the `holding` section (`holding · N`) | header sub-line shows the layout mode |
| Window rows: app icon, AX-resolved title, badges `master` / `float` / `sticky` / `hidden` / mark / `scratchpad` / tags (capped, `+N` overflow) | a hidden (Cmd+H / minimized) window is dimmed and keeps its row |
| Click a window row: focus it (switching workspace first when needed); a hidden window is revealed | on a passive panel the first click only wakes keyboard nav and parks the cursor on that row (the R12 wake); the next click acts |
| Click a workspace header: switch to that workspace and auto-focus | a synthesized isolate section focuses its first window |
| `holding` rows are inert (no act, no drag source) | |
| Live type-to-filter (`s`, or "Search" in the desktop menu) re-projects the sections and lands the cursor on the first match | IME composition passes every key to the field |
| Drag a window row onto another section: move the window to that workspace | releases past the first header or below the last row abort |
| Drag a workspace header: move the whole section to a new position | not on an isolate desktop; in degrade mode (a workspace mac desktop with no `[[desktop.N.section]]`) the header drag instead trades two workspaces' contents, and a release past either end aborts |
| Keyboard lift (`Space`) of a row or a header, aim with the movement keys, commit with `Return` / second `Space`, cancel with `Esc` | same drop path as the pointer |
| Hover / cursor preview of the window (`[tree] preview-mode` = `popover` or `mirror`) | follows the keyboard cursor too |
| ⌘-drag anywhere, or drag on blank space: move the panel | the blank area shows an open-hand cursor; the edge band keeps the OS resize cursor; a ⌘-click that does not travel is a plain click |
| Drag a panel edge: resize; double-click the "Desktop N" band: reset to `[tree]` geometry | |
| Right-click a window row → window menu; a workspace header → layout menu (+ Rename); a matched header → Rename + Edit match; the "Desktop N" band → Search | see §5 |
| Neon `[border]` with flash on workspace switch, theme colour cycle, line pets | |
| Loading skeleton via `view --open tree --loading MS` | cleared by the next different content or after MS |
| Hidden on mac desktops facet does not manage | |

## 2a. Behaviour outside the facet views

Not UI, but in scope for "no capability lost" whenever a migration task
touches the code that carries it (the Log / config / CLI replacements in
particular).

- Per-mac-desktop facet workspaces, typed `[desktop.N]` (workspace / isolate),
  opt-in management of only the configured mac desktops.
- Layout modes and refinements (see §6), gaps, optional slide animation,
  auto-float for sheets / dialogs, `[window] raise-on-open`.
- Real-window DnD: dragging a tiled window onto another swaps / inserts it,
  with the prediction overlay of §1.
- Anchor-parking (isolate desktops, scratchpad), the slot a user-hidden window
  gives up and gets back. After a crash, `daemon --rescue` and the first look
  at a desktop bring the stranded windows back, with the Dock on any side.
- Marks, tags (+ `[tags] defined`), sticky windows, scratchpad shelves,
  `[[rule]]` / `[[exclude]]`, filter aliases.
- Session edits (renames, isolate match, layout, tag vocabulary) exported to
  `[config] export-path` and promoted onto `config.toml` at the next launch
  with `auto-promote`.
- Runtime files: `/tmp/facet.log` (`log.line` always; `log.debug` only with
  `FACET_DEBUG` set, which also mirrors both to stderr),
  `/tmp/facet-status.json` and `/tmp/facet-query.json` (read by
  `facet query`; rewritten on every reconcile whichever view is up, and
  while none is), the schema sidecar `~/.config/facet/config.schema.json`
  (rewritten at server start only when it changed).
- Config hot reload (sill `FileWatcher`) reloads once per save, 150 ms after
  its last write, and survives editors that save by rename, a config.toml that
  is deleted and comes back, and one that does not exist yet at launch.
  `daemon --reload` takes the same path.

## 3. Overview surfaces (grid view and rail view)

| Capability | grid view | rail view |
|---|---|---|
| Layout | `[grid] cols` columns, label `up` / `down` | hero + carousel strip on `[rail] edge`, at most `[rail] cells` cells, strip ≤ `[rail] strip` % of the short screen edge |
| Live window thumbnails (ScreenCaptureKit; the shared cache refreshes every `[grid] thumbnail-refresh-seconds`, needs Screen Recording) | yes | yes |
| Click a cell / strip cell (or its header) | switch to that workspace | switch to that workspace (commit zoom when the cell is the centred one) |
| Click a window thumbnail | focus that window (switching to its home workspace) | same, from the hero or the strip |
| Click the backdrop | dismiss | dismiss (a click on the hero's empty area does nothing) |
| Drag a window thumbnail onto another cell | move the window there | same, from the strip or the hero |
| Drag a header | reorder sections (sill's pointer reorder) | reorder sections (host-drawn insertion line) |
| Keyboard workspace swap | `Space` on the header slot lifts the whole workspace; aim; `Return` swaps contents | same |
| Drop target colour | a window move rings the cell in the accent, a workspace swap in the foreground colour | same |
| Cancelled window drag (a release on no target) or keyboard lift (`Esc`) | the ghost flies back to its source and fades, 0.15 s (at once under Reduce Motion); a lifted workspace fades in place | the ghost flies back, a lifted workspace too |
| Scroll wheel | — | rotates the carousel (down = next) |
| Hover | — | highlights the cell; open-hand cursor over a workspace header; only inside the carousel viewport (a cell rotated past it stays dark, like a click there) |
| Right-click | header → layout menu; thumbnail → window menu | same |
| Neon border + entrance flash + flash on switch | yes | yes (hidden during the commit zoom) |
| Refused on an isolate desktop (loud error) | yes | yes |

## 4. Keyboard

The facet views take keys through local monitors that swallow every key they
handle, so sill's own list / grid key handling never double-acts.

### tree view (keyboard navigation)

| Key | Action |
|---|---|
| `↓` `↑`, `j` `k`, `Ctrl-N` `Ctrl-P` | move the cursor (or aim a lift) |
| `→` `←`, `l` `h`, `Tab` `Shift-Tab` | jump to the next / previous section (or aim a lift) |
| `Return`, keypad `Enter` | commit a lift; otherwise act on the cursor row |
| `Space` | lift the cursor row (window = move, header = whole section); a second `Space` commits |
| `Esc` | cancel a lift; never closes the tree |
| `m` | context menu for the cursor row |
| `s` | enter search |
| `t` | tag manager (only on a desktop that renders sections) |

### tree view search

| Key | Action |
|---|---|
| any text, `⌫` | edits the query (IME works natively) |
| `↓` `↑`, `Tab` `Shift-Tab`, `Ctrl-N` `Ctrl-P` | move the cursor |
| `Return`, keypad `Enter` | act on the cursor row |
| `Esc` | clear the query; on an empty query leave search and stay in nav |
| while the IME is composing | every key goes to the IME |

### grid view and rail view

| Key | grid view | rail view |
|---|---|---|
| arrows | 2-D cell move | browse along the strip axis (`←` `→` on top / bottom, `↑` `↓` on left / right) |
| `Tab` `Shift-Tab` | cycle the selected window inside the cell | same |
| `Space` | lift the selected window (or the whole workspace on the header slot); a second `Space` commits | same |
| `Return`, keypad `Enter` | commit a lift; otherwise switch (and focus the selected window) | same |
| `Esc` | cancel a lift → clear the window selection → dismiss | same (inert during the zoom) |
| `m` | context menu for the selection | same |

### Menus and panels

| Surface | Keys |
|---|---|
| context menu | `↑` `↓` / `Ctrl-N` `Ctrl-P` (and `j` `k` when not filterable), `Return` picks (and `Space` when not filterable), `Esc` closes (also from another app); a filterable menu takes typed text as its filter, `⌫` edits it; no other key reaches the view behind it |
| tag editor | `↑` `↓` / `Ctrl-N` `Ctrl-P` move, `Return` activates the row, `Esc` closes, typing filters; inline rename: `Return` commits, `Esc` cancels; IME composition passes through (a row click does nothing while it lasts); manage mode: right-click a tag row for Rename / Delete |
| section rename / match editor | `Return` commits a changed field, or toggles the selected alias row when the field is unchanged; `↑` `↓` / `Ctrl-N` `Ctrl-P` move in the alias list; `Esc` closes; IME composition passes through (an alias click does nothing while it lasts) |

A click outside the menu or panel closes it; a right-click on another row or cell
opens that one's menu instead. A menu also closes when the view it was opened from
goes away or loses key, on `workspace --remove` / `--move`, and when the mac desktop
changes; it stays where it is while the tree panel moves or changes size, which the
panel does when a row is added or removed. A window menu stays open when its window
closes, and its entries then do nothing. The tag editor and the section rename /
match editor are one slot: opening either closes the other.

## 5. Menus

| Menu | Opened from | Entries |
|---|---|---|
| window menu | right-click / `m` on a window row or thumbnail | Layout (tiled windows only): `Toggle orientation` (bsp), `Next` / `Previous stack window` (stack, ≥ 2 windows), `Promote to master` (not on the master), `Wider` / `Narrower master`, `More` / `Fewer masters` (master-* modes); Tags: `Tag` (opens the tag editor); Action: `Float` / `Unfloat`, `Sticky` / `Unstick`, `Close window` |
| layout menu | right-click / `m` on a workspace header | tree: `Rename` + the layout modes (current one checked); grid / rail: the layout modes |
| isolate menu | right-click / `m` on an isolate desktop's matched header | `Rename`, `Edit match` (the holding header has no menu) |
| desktop menu | right-click on the "Desktop N" band | `Search` |

The window-menu entries come from `WindowBackend.windowMenu` and depend on the
window's state and the workspace's layout mode. The tree's menus are
filterable (typed text filters the rows); the grid's and the rail's are not.
The tree's menus are opened by `Controller.showTreeRowMenu` on the same
`ViewContextMenu` builders grid and rail use (moved off the retired
`SidebarView` by t-67th).

## 6. CLI

`facet` with no argument starts the server, which refuses to start beside a
running one (exit `1`). With a command, `facet <domain> --<verb>`, it posts to
the running server (DNC) and exits. The one table of commands is
`FacetApp.grammar` (`Sources/FacetApp/FacetApp+Grammar.swift`, sill CLIKit);
`--help` is printed from it. Exit codes: `0` ok, `1` the command failed
(`config --validate` found an error or could not read the file, `daemon
--resign` or `--rescue` could not run), `2` bad usage (unknown flag / view /
theme, bad value), `3` no server (or no query file yet), `4` the query file is
malformed.

| Group | Commands |
|---|---|
| view | `--open NAME`, `--hide NAME`, `--toggle NAME` (NAME = `tree` / `grid` / `rail`); modifiers `--edge top\|bottom\|left\|right` (rail only), `--loading MS` (tree only), `--pos-x --pos-y --width --height` (tree only, all four) |
| workspace | `--focus N\|NAME\|next\|prev\|recent`, `--layout MODE`, `--retile`, `--balance`, `--rotate 90\|180\|270`, `--mirror horizontal\|vertical`, `--add`, `--remove current\|N`, `--rename NAME`, `--move N` |
| section | `--focus N\|LABEL`, `--rename N LABEL`, `--match N EXPR` |
| window | `--move-to N [--follow]`, `--mark` / `--focus-mark` / `--unmark NAME`, `--tag` / `--untag` / `--toggle-tag NAME`, `--retag OLD NEW`, `--toggle-float`, `--toggle-sticky`, `--focus DIR`, `--move DIR`, `--toggle-orientation`, `--cycle-stack next\|prev`, `--grow-master`, `--shrink-master`, `--inc-master`, `--dec-master` |
| scratchpad | `--stash NAME`, `--toggle NAME`, `--release NAME` |
| query | `--status`, `--windows [--filter EXPR]`, `--tags` |
| config | `--validate`, `--emit-schema` |
| daemon | `--theme NAME`, `--reload`, `--quit`, `--resign`, `--rescue` |
| (none) | `--version`, `--help`; `facet <domain> --help` for one domain |

Layout modes: `bsp`, `stack`, `master-left`, `master-right`, `master-top`,
`master-bottom`, `master-center`, `grid`, `spiral`, `float`.

Known drift at this baseline: `--help` lists 13 themes, one of them retired
(`catppuccin-latte`), while sill 9.0.0 ships 35 plus `random`. Fixed by t-z4p5:
`--help` now builds the list from sill's `canonicalThemeNames`
(`FacetApp.themeSummary`, held by `CLIDispatchTests`).

## 7. Configuration keys

`~/.config/facet/config.toml`; the template is [`config.toml`](../config.toml),
the schema sidecar `config.schema.json` is written next to the user's file at
startup. An out-of-range value clamps, and a block facet cannot use is thrown
away; `config --validate` reports each as an error and exits 1. Hot reload on
file change and on `daemon --reload`.

A file that is not valid TOML, not UTF-8 or not readable is refused whole. A
running facet keeps the config in force and logs `config: reload refused`; one
that starts with such a file manages no mac desktop until the file is fixed.

| Table | Key | Domain | Default |
|---|---|---|---|
| `[theme]` | `name` | theme catalog (35) + `random` | `terminal` |
| `[theme]` | `color-cycle-ms` | 1000–120000 | — |
| `[window]` | `raise-on-open` | `raise` / `activate` / `off` | `raise` |
| `[tree]` | `preview-mode` | `popover` / `mirror` | `popover` |
| `[tree]` | `theme` | theme catalog + `random` + `""` (= `[theme] name`) | `""` |
| `[tree]` | `pos-x`, `pos-y`, `width`, `height` | integers (seed geometry) | — |
| `[tree]` | `line-pets` | array of `chomp` / `ghost` | — |
| `[tree]` | `pet-scale` | ≥ 0.1 | `0.9` |
| `[tree]` | `pet-lap-seconds` | ≥ 0.5 | `8` |
| `[grid]` | `cols` | 1–12 | `4` |
| `[grid]` | `label-position` | `up` / `down` | `up` |
| `[grid]` | `thumbnail-refresh-seconds` | 0–60 | `4` |
| `[grid]` | `theme` | as `[tree] theme` | `""` |
| `[rail]` | `edge` | `top` / `bottom` / `left` / `right` | `bottom` |
| `[rail]` | `cells` | 1–20 | `7` |
| `[rail]` | `strip` | 8–50 (% of the short edge) | `30` |
| `[rail]` | `theme` | as `[tree] theme` | `""` |
| `[layout]` | `default` | a layout mode | `float` |
| `[layout]` | `inner-gap`, `outer-gap` | 0–1000 px | `0` |
| `[layout]` | `outer-gap-top` / `-bottom` / `-left` / `-right` | 0–1000 px | — |
| `[layout]` | `smart-gaps` | bool | `false` |
| `[animation]` | `enabled` | bool | `false` |
| `[animation]` | `duration-ms` | 80–800 | — |
| `[animation]` | `curve` | `cubic` / `spring` / `silky` / `snappy` / `random` | `cubic` |
| `[animation]` | `event-driven` | bool | `true` |
| `[border]` | `effect` | 16 effects + `random` + `off` | `off` |
| `[border]` | `glow` | bool | `true` |
| `[border]` | `width` | 0.5–30 | `1.5` |
| `[border]` | `min-width`, `max-width` | 0.5–30 (width breathing) | — |
| `[border]` | `color-cycle-ms` | 1000–120000 | — |
| `[config]` | `export-path` | path (snapshot target); `config.toml` itself is an error | — |
| `[config]` | `auto-promote` | bool | `false` |
| `[tags]` | `defined` | array of tag names | — |
| `[alias]` | `NAME = 'expr'` | open map of facet filter aliases | — |
| `[[exclude]]` | `app`, `title`, `role`, `subrole`, `max-width`, `max-height`, `action` (`float` / `ignore` / `manage`, default `float`) | | |
| `[[rule]]` | `match`, `workspace`, `tags`, `floating`, `sticky`, `master` | | |
| `[desktop.N]` | `type` (`workspace` / `isolate`, required), `label`, `match`, `layout`, `show-non-matching` | | |
| `[[desktop.N.section]]` | `label`, `layout` | | |

A key, table or name that facet does not have must stay a loud error (never
silent). That includes three that earlier versions had: `type = "lens"` (reported
with the list of types), `unassigned` on a section, `[[desktop.N.tab]]`.

A `[desktop.N]` table that has keys but no `type`, or is `isolate` without
`match`, is dropped together with its `[[desktop.N.section]]` rows.

Any `[desktop.N]` or `[[desktop.N.section]]` block makes facet manage only the
configured mac desktops.

## 8. Distribution

| Route | Built by | What the user gets |
|---|---|---|
| Homebrew | [the formula](../packaging/homebrew/facet.rb), copied to `akira-toriyama/homebrew-tap` when a release is published, builds from the release tarball with its OWN install steps (it does not run `package.sh`): `swift build -c release`, assembles `Facet.app`, stamps the version, ad-hoc signs, installs `setup-signing-cert.sh` and the `app.vars` it reads under `share/`, links `bin/facet` | `Facet.app` + the CLI; `facet daemon --resign` after each install / upgrade swaps in the persistent signing identity |
| Prebuilt `Facet.zip` | the release workflow (glyph's reusable `release.yml`) runs `package.sh` with `RELEASE_TAG` and zips the app | ad-hoc signed, not notarized |
| Local release / dev build | `./package.sh` (`Facet.app`, `com.facet.app`) or `./package.sh --dev` (`Facet-dev.app`, `com.facet.app.dev`); `./run.sh` builds + relaunches; `./install-cli.sh` links `facet` onto `PATH` unless another `facet` is installed | signed with `$CODESIGN_ID` or `.signing-id`, else ad-hoc |

No SwiftPM resource bundle ships in any route: since sill 9.0.0 no dependency
builds one, and facet reads its icons from the binary. The formula and
`package.sh` are two separate build paths, so every check of "the release
works" has to run against both.

## 9. AppKit inventory (where each class goes)

The AppKit view / window classes in `Sources` at this baseline, and the task on
the board ([projects](https://github.com/akira-toriyama/projects)) that removes
each. "Floor" means it survives as one of sill's three AppKit floors, through a
sill part.

| Class | File | Today | Goes to | Task |
|---|---|---|---|---|
| `SidebarView` | `FacetViewTree/SidebarView*.swift` | removed by t-67th: its live outputs moved to `Controller` (`treeKbNav`, `loadingSkeleton`, `showTreeRowMenu`), `PanelHost` (`isSearching`, `handleOrdinal`) and `TreeViewModel` (`captionIndex`) | deleted | t-67th |
| `SearchBar` (+ `SearchFieldDelegate`) | `FacetViewTree/SearchBar.swift` | removed by t-67th (never instantiated) | deleted | t-67th |
| `HandleBar` | `FacetViewTree/HandleBar.swift` | removed by t-yv9m: SwiftUI `DesktopBandView` | deleted | t-yv9m |
| `TreeSkeletonView` | `FacetApp/PanelHost.swift` | removed by t-czwh: a SwiftUI view of the same name over sill `ThemedSkeletonView` | deleted | t-czwh |
| `PetWindowView` | `FacetApp/PetWindowView.swift` | removed by t-yv9m: sill `LinePetsView` in a sill `OverlayShell` | deleted | t-yv9m |
| `PredictionView` | `FacetView/DndPredictionOverlay.swift` | removed by t-yv9m: SwiftUI `DndPredictionView` in a sill `OverlayShell` | deleted | t-yv9m |
| `KeyablePanel` | `FacetView/KeyablePanel.swift` | removed by t-yv9m: the tree panel is sill's `makeWindowShell` / `ShellPanel` (floor) | deleted | t-yv9m |
| `ThemedScroller` | `FacetView/ThemedScroller.swift` | removed by t-2d89 (the edit panels scroll inside sill's `ThemedListView`) | deleted | t-2d89 |
| `FlippedClipView` | `FacetView/FlippedClipView.swift` | removed by t-2d89 (no `NSScrollView` left in facet) | deleted | t-2d89 |
| `TagEditListView`, `TagEditContainerView` | `FacetView/TagEditPanel.swift` | removed by t-2d89: SwiftUI over sill parts, behaviour in `TagEditState` | deleted | t-2d89 |
| `SectionRenameContainerView`, `AliasPickListView` | `FacetView/SectionRenamePanel.swift` | removed by t-2d89: SwiftUI over sill parts, behaviour in `SectionEditState` | deleted | t-2d89 |
| `PopupMenuView` | `FacetView/PopupMenu.swift` | removed by t-5yt5: sill `ThemedMenu`, opened by `ViewContextMenu` | deleted | t-5yt5 |
| `TreeHostingView` | `FacetApp/PanelHost.swift` | removed by t-97k7: right-click is sill's `ThemedListView.onSecondaryClick`; the first click and the open hand on the blank area are SwiftUI (`allowsWindowActivationEvents`, `pointerStyle`) in `TreePanelView` | deleted | t-97k7 |
| `DesktopBandHostingView` | `FacetApp/PanelHost.swift` | removed by t-97k7: the band takes the first click and shows its cursor in SwiftUI, and `PanelHost`'s mouse monitor runs the drag, the double-click and the right-click | deleted | t-97k7 |

AppKit that is not its own class but is not a sill part either:

| What | Where | Note | Task |
|---|---|---|---|
| tree border: `CALayer` + `BorderFX` | `FacetApp/PanelHost.swift`, `FacetView/BorderFX.swift` | removed by t-97k7: sill's `AnimatedBorderView`, as in the grid and the rail | t-97k7 |
| tree backdrop: `NSVisualEffectView` (behind-window blur) + plain `NSView` | `FacetApp/PanelHost.swift` | removed by t-97k7: sill's `ThemedBackdropView`, which blurs what is behind the window for a palette with a vibrancy material | t-97k7 |
| `NSPanel.clickThroughOverlay` factory | `FacetView/OverlayPanel.swift` | removed by t-yv9m: sill's `WindowShellSpec.overlay` | t-yv9m |
| hover preview `NSPanel` + `NSImageView` | `FacetView/PreviewOverlay.swift` | removed by t-yv9m: sill `OverlayShell` + SwiftUI | t-yv9m |
| line-pet `NSPanel` | `FacetApp/PanelHost.swift` | removed by t-yv9m: sill `OverlayShell` + `ChildOverlayGlue` | t-yv9m |
| context-menu `NSPanel` | `FacetView/PopupMenu.swift` | removed by t-5yt5: `ThemedMenu` has its own panel; `PopupGeometry`, which placed this one and the inline editors, went with it for sill's `popupFrame` | t-5yt5 |
| drag-card `NSWindow` | `FacetViewTree/SidebarView.swift` | removed with `SidebarView` | t-67th |
