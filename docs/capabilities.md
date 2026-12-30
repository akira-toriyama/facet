# facet — capability table

What facet can do, surface by surface. The rule the table serves: **a change
never removes a capability by accident.** A row leaves only by a decision of the
maintainer, recorded in the commit that removes it. A change that replaces a
surface or a part copies that part's rows into its acceptance list, ports the
behaviour into tests before it deletes the old implementation, and corrects any
row it proves wrong in the same pull request.

- **Checked for:** release `v10.0.0`, on sill `14.2.0`.
- **How:** §6 against `facet --help`, §7 against
  [`config.schema.json`](../config.schema.json), the rest against the source.
  Seven profiles of [capsule](https://github.com/akira-toriyama/capsule)
  (`facet` and `facet-*`) drive the built app in a macOS virtual machine, and the
  head comment of each driver lists what it checks. A row that no driver covers
  was read from the source only.

Terms follow [glossary.md](glossary.md).

## 1. Surfaces and what renders them

Every surface is a SwiftUI view or a sill part. Where AppKit is needed, it is one
of sill's floors: the IME edit core and the non-activating window shell.

| Surface | What the user sees | Rendered by |
|---|---|---|
| tree view panel | the long-lived panel: pinned "Desktop N" band, search field, sections and window rows | sill `makeWindowShell` panel (`ShellPanel`, `resizable`, key gated by `keyMode`) → one `NSHostingView` of SwiftUI `TreePanelView`: sill `ThemedBackdropView`, `DesktopBandView`, `TreeContentView` → sill `ThemedListView`, sill `AnimatedBorderView` |
| "Desktop N" band | grip dots + desktop label + hairline; drag moves the panel, double-click resets it, right-click opens the desktop menu | SwiftUI `DesktopBandView` (`GripDots`), which also takes the first click and shows the open hand; the three gestures run in `PanelHost`'s mouse monitor |
| search field | type-to-filter, IME-aware, clear button | sill `ThemedTextField` (AppKit IME floor) |
| loading skeleton | grey bars over the tree while a mac-desktop switch settles | SwiftUI `TreeSkeletonView` over sill `ThemedSkeletonView`, an overlay of the list in `TreePanelView` |
| line pets | arcade sprites walking the tree panel's border | sill `LinePetsView(lapSeconds:)` in a sill `OverlayShell` riding the panel through `ChildOverlayGlue` |
| hover preview | a captured image of the window under the tree cursor / pointer | `PreviewOverlay`: SwiftUI `PreviewCard` in a sill `OverlayShell` |
| real-window DnD prediction | while a real window is dragged: the layout the drop would produce | `DndPredictionOverlay`: SwiftUI `DndPredictionView` (`Canvas`) over the pure `dndPredictionSlots`, in a sill `OverlayShell` |
| context menus | every right-click / `m` menu, on all three facet views, and the tag editor's Rename / Delete | sill `ThemedMenu`, a new one per open; `ViewContextMenu` builds the rows and holds the one open menu |
| tag editor | per-window tag checklist, tag create / rename / delete | `TagEditPanel`: SwiftUI over sill `ThemedTextFieldView` (IME floor, driven through its handle) + `ThemedListView`, in a sill `makeWindowShell` panel (`EditPopover`); behaviour in the pure `TagEditState` |
| section rename / match editor | rename a section; for an isolate desktop's matched section also edit `match` with an alias checklist | `SectionRenamePanel`: the same parts and shell; behaviour in the pure `SectionEditState` |
| grid view | full-screen overlay, one cell per section with live thumbnails | sill `makeWindowShell` + SwiftUI `GridContentView` over sill `ThemedGridView`, sill `AnimatedBorderView` |
| rail view | full-screen overlay: hero + carousel strip | sill `makeWindowShell` + SwiftUI `RailContentView`, sill `AnimatedBorderView` |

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

What facet does besides drawing its views.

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

A click outside the menu or panel closes it; a right-click on another row or cell opens
that one's menu instead. During an IME composition, a click in the candidate list of
macOS's Japanese input leaves the editor open. An editor that closes gives the keyboard
back to the tree (to its search field during a search), or to the app that had it when
the tree was passive; a click that activates another app leaves it with that app. An
editor also closes when `view --open tree` gives the keyboard to the tree. A menu
also closes when the view it was opened from goes away or loses key, on
`workspace --remove` / `--move`, and when the mac desktop changes; it stays where it is
while the tree panel moves or changes size, which the panel does when a row is added or
removed. A window menu stays open when its window closes, and its entries then do
nothing. The tag editor and the section rename / match editor are one slot: opening
either closes the other.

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

## 7. Configuration keys

`~/.config/facet/config.toml`; the template is [`config.toml`](../config.toml),
the schema sidecar `config.schema.json` is written next to the user's file at
startup. An out-of-range value clamps, and a block facet cannot use is thrown
away; `config --validate` reports each as an error and exits 1. Hot reload on
file change and on `daemon --reload`, except for two things that wait for a
restart: the `type` of a `[desktop.N]`, which facet logs, and any change to its
`[[desktop.N.section]]` blocks, because they only seed the workspaces.

A file that is not valid TOML, not UTF-8 or not readable is refused whole. A
running facet keeps the config in force and logs `config: reload refused`; one
that starts with such a file manages no mac desktop. Until the file is fixed,
`last error` in `query --status` starts with the reason that `config --validate`
gives; a command's error comes after it.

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

No SwiftPM resource bundle ships in any route: no dependency builds one, and
facet reads its icons from the binary. The formula and
`package.sh` are two separate build paths, so every check of "the release
works" has to run against both.

## 9. AppKit in facet

No class in `Sources` derives from `NSView`, `NSPanel` or `NSWindow`, and none
overrides `draw(_:)`. What facet still calls AppKit for:

| What | Where | Why |
|---|---|---|
| hosting: `NSHostingView`, `NSHostingController` | `PanelHost`, `Controller+Grid`, `Controller+Rail`, `EditPopover` | puts the SwiftUI view into sill's window shell |
| local `NSEvent` monitors | the three views (`EditPopover` only logs with its own, under `FACET_DEBUG`) | keyboard navigation, so sill's own key handling never acts too; the rail's scroll wheel; right-clicks in the grid and the rail, because SwiftUI cannot raise sill's menu there; in the tree also the panel move and the band's gestures, because `performDrag` needs the event |
| global `NSEvent` monitors | `RealWindowDrag`, `EditPopover`, `PanelPointerReentry` | drags and clicks in other apps |
| `PanelPointerReentry`, an `NSResponder` | `FacetApp` | owns a tracking area. It gives the tree panel its hover back after another app's window is dropped with the pointer over the panel; its file comment has the measurements |
| `NSCursor` | the grid's and the rail's headers and thumbnails, the tree panel | the open hand, the closed hand during a drag, and the resize cursors |
| `NSMenu`, the main menu | `Main` | ⌘Q, and the editing shortcuts (⌘A, ⌘C, ⌘V, …) that reach the focused text field |
| activation policy, `NSWorkspace`, `NSScreen` | `Controller`, `PanelHost`, `FacetAccessibility`, `FacetAdapterNative` | key focus for the tree, app launch and quit, display frames |
