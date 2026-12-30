# facet

![platform](https://img.shields.io/badge/platform-macOS%2026%2B-lightgrey)
![swift](https://img.shields.io/badge/Swift-6.0-orange)
![license](https://img.shields.io/badge/license-MIT-blue)
![status](https://img.shields.io/badge/status-alpha-orange)

A Swift workspace + window manager for macOS. The same workspace
model viewed through pluggable surfaces — a translucent tree
sidebar, a full-screen overview grid, and future docks / hovers /
palettes — all driven by a native AX/CGS backend with no external
dependency. See [docs/architecture.md](docs/architecture.md) for
the layer diagram.

## What it does

facet runs as a menu-bar-less agent (`LSUIElement`) and surfaces
your workspaces through one of its views — tree, grid, or the rail
overview, each summoned on demand (`facet view --open tree|grid|rail`):

- **Tree** — a translucent always-on-top sidebar listing every
  workspace and its windows as a tree. Click rows to focus, drag a
  window row to move it between workspaces, drag a workspace header
  (grip on the left) to change the order of the workspaces, hover for
  a live on-screen preview.
- **Grid** — a full-screen overview with one cell per workspace,
  real ScreenCaptureKit thumbnails, and DnD between cells: drag a
  window thumb to move it, drag a cell's header to reorder the cells.
  The grid is summoned on demand (`facet view --open grid`) and dismissed
  with Esc / backdrop click.
- **Rail** — a full-screen Mission-Control-style workspace switcher: an
  active-centred **carousel** of window-thumbnail mini-screens in a
  strip along one screen edge, with the browsed workspace shown large in
  the centre. The active workspace is pinned to the strip centre and the
  rest fan out around it; the browse arrow keys (←/→ on a top/bottom
  rail, ↑/↓ on a left/right one) **rotate the strip** to bring another
  workspace to the centre, Return or a click switches to the centred one,
  Esc dismisses. Drag a window to another workspace, or a header to
  reorder the workspaces.
  Dock the strip with `--edge top|bottom|left|right` (default bottom).
  The thumbnails are justified to fill the strip with even gaps; `[rail]
  strip` caps their size (a percentage of the short screen edge — the
  hero fills the rest), so the split stays balanced in any orientation or
  on any display size. `[rail] cells` caps how many show at once; past
  that, workspaces rotate through (peeking at both ends). Summoned with
  `facet view --open rail`.

A mac desktop may be **typed** with a single `[desktop.N]` table
(`type = "workspace"` or `"isolate"`; the hierarchy is *mac desktop ▸ section ▸
window*). An **isolate desktop** is an **always-on focus space**: while you are
on it, facet tiles the windows matching its `match` with its `layout` and
slides the rest to a corner (a dwm-style declutter, sticky windows exempt) —
no toggle, entering the desktop *is* the focus. The tree shows the matched
section; `show-non-matching = true` adds a second "holding" section listing
the parked rest (making the tree a full inventory). It is **tree-only**:
`view --open grid` / `view --open rail` are
rejected there, since an isolate desktop's membership is dynamic — there is no
fixed picture to thumbnail. Workspace-structure commands (`facet workspace
--add` / `--remove` / `--move` / `--rename` / `--focus`, plus `--layout`) are
rejected there too — an isolate desktop is a single always-on workspace, so there
is nothing to add, switch to, or re-declare a layout for (tile-refinement
`--retile` / `--balance` / `--rotate` / `--mirror` still work). A `workspace`
desktop (the implied type of a sections-only config) behaves exactly as before.

Drag-and-drop follows one model across the views: the **grabbed
target decides the action** — drag a window to move it, drag a
workspace header to change the order in which all three views list the
workspaces. No modifier keys. The order lasts for the session. The number
on a header is its place in that order, which `facet section --focus N`
takes; `facet workspace --focus N` goes to the same workspace whatever
the order.

Two gestures swap the contents of two workspaces instead: `Space` on a
workspace header in the grid or the rail, and a header drag in the tree
when config.toml has no `[[desktop.N.section]]` for that mac desktop.

All views share the same backend and the same theme, switchable live:
any of sill's built-in themes, or `random` (`facet --help` lists every
name).

## Layouts

Each workspace runs a layout, set at runtime with
`facet workspace --layout NAME` (per-WS, never persisted — set a
per-mac-desktop startup layout via a `[[desktop.N.section]]` block in
[`config.toml`](config.toml), e.g. `type = "workspace"` with `layout =
"bsp"`). facet
never hides windows, so a layout only *positions* them and the
focused window is always raised. Diagrams use four windows; **1** is
the master / focus where that matters.

The master sits on any of five edges — pick one directly with
`--layout master-EDGE`. They share one geometry (opposite edges are
mirror images), differing only in where the master docks.

### `master-left` — master on the left
dwm `tile` / xmonad `Tall`. Master fills the left column (a tunable
fraction of the width); the rest stack as rows on the right. The
ultrawide bread-and-butter.

```
┌────────────┬───────────┐
│            │     2     │
│            ├───────────┤
│     1      │     3     │
│  (master)  ├───────────┤
│            │     4     │
└────────────┴───────────┘
```

### `master-right` — master on the right
`master-left` mirrored: master fills the right column, the stack rows
on the left.

```
┌───────────┬────────────┐
│     2     │            │
├───────────┤            │
│     3     │     1      │
├───────────┤  (master)  │
│     4     │            │
└───────────┴────────────┘
```

### `master-top` — master on top
`master-left` rotated 90°: master is the top row, the rest become
columns below.

```
┌─────────────────────────┐
│        1 (master)       │
├───────┬───────┬─────────┤
│   2   │   3   │    4    │
└───────┴───────┴─────────┘
```

### `master-bottom` — master on the bottom
`master-top` mirrored: master is the bottom row, the stack columns
above.

```
┌───────┬───────┬─────────┐
│   2   │   3   │    4    │
├───────┴───────┴─────────┤
│        1 (master)       │
└─────────────────────────┘
```

### `master-center` — master in the middle
dwm `centeredmaster` / xmonad ThreeColMid. Master centred; the rest
split between the left and right side columns (right fills first).
Built for ultrawide.

```
┌───────┬───────────────┬───────┐
│       │               │   2   │
│   4   │   1 (master)  ├───────┤
│       │               │   3   │
└───────┴───────────────┴───────┘
```

### `grid` — even tiles
awesome `grid`. A near-square grid (`ceil(√N)` columns); the last row
widens to fill.

```
 2 windows         3 windows          4 windows
┌─────┬─────┐    ┌─────┬─────┐      ┌─────┬─────┐
│  1  │  2  │    │  1  │  2  │      │  1  │  2  │
└─────┴─────┘    ├─────┴─────┤      ├─────┼─────┤
                 │     3     │      │  3  │  4  │
                 └───────────┘      └─────┴─────┘
```

### `spiral` — fibonacci
dwm `fibonacci`. Each new window halves the remaining space, winding
clockwise inward.

```
┌────────────┬───────────┐
│            │     2     │
│     1      ├─────┬─────┤
│            │  4  │  3  │
└────────────┴─────┴─────┘
```

### `bsp` — binary splits
bspwm-style. Each new window splits the focused tile in half
(auto-balanced by aspect); `--toggle-orientation` rotates the focused
split.

```
┌────────────┬───────────┐
│            │     2     │
│     1      ├─────┬─────┤
│            │  3  │  4  │
└────────────┴─────┴─────┘
```

### `stack` — full-screen focus
One window fills the screen; the rest are parked off-screen.
`--cycle-stack next|prev` rotates which one is on top.

```
┌─────────────────────────┐    others (2, 3, 4) parked
│                         │    off-screen; cycle-stack
│       1  (front)        │    brings the next one forward
│                         │
└─────────────────────────┘
```

`float` (the default) applies no layout — windows stay where you put
them.

### Master-stack operations

The `master-*` layouts are adjustable at runtime (per workspace).
**Promote** the focused window to the master slot:

```
  before (focus 3)            after --promote (menu)
┌────────────┬───────┐      ┌────────────┬───────┐
│            │   2   │      │            │   1   │
│     1      ├───────┤  →   │     3      ├───────┤
│  (master)  │   3   │      │  (master)  │   2   │
└────────────┴───────┘      └────────────┴───────┘
```

**Resize** the master (`--grow-master` / `--shrink-master`, ±0.05)
and change **how many** windows share it (`--inc-master` /
`--dec-master`):

```
  --grow-master              --inc-master (2 masters)
┌──────────────┬─────┐      ┌────────────┬───────────┐
│              │  2  │      │     1      │     3     │
│      1       ├─────┤  →   │  (master)  ├───────────┤
│   (master)   │  3  │      │     2      │     4     │
└──────────────┴─────┘      │  (master)  │           │
                            └────────────┴───────────┘
```

## Interactions

| Action | Result |
|---|---|
| Click a window row (tree) | switch to its workspace + focus that exact window |
| Hide a window (⌘H / ⌘M) | tiled neighbours reclaim its slot; it stays in the tree dimmed with a `hidden` badge — click the row to restore it |
| Click a workspace header (tree) | switch to that workspace |
| Drag a window row onto another workspace (tree) | move that window in the background — no switch, focus stays put |
| Drag a workspace header (tree, grid, rail) | reorder the workspaces (in the tree without `[[desktop.N.section]]`: swap the two workspaces' contents) |
| Drag empty space, or ⌘-drag anywhere (tree) | reposition the panel (session-only — set `[tree]` geometry in config to pin it) |
| Double-click the panel header (tree) | reset position + size to the `[tree]` config geometry (or the built-in default) |
| Right-click (tree) | context menu, by target: window row → actions · workspace header → `Rename` and the layouts · `Desktop N` band → Search (the `s` mode) |
| Right-click (grid, rail) | context menu, by target: window thumb → actions · workspace header → the layouts |
| Hover a window row (tree) | live preview — small popover next to the row by default; switch to `mirror` in `[tree] preview-mode` for full-size at the would-be on-screen frame |
| Click a cell (grid) | switch to that workspace |
| Click a window thumb (grid) | switch + focus that window |
| Drag a thumb to another cell (grid) | move that window to that workspace |

Show / hide / toggle and keyboard mode are driven entirely from
the CLI — see [CLI](#cli) below.

### Keyboard navigation

The tree opens directly in keyboard nav — facet takes key focus
the moment it appears (Spotlight-style), so the arrow keys,
`Return` and search (`s`) work right away.
Trade-off: facet briefly becomes the active app (Dock + Cmd-Tab)
while the panel is up. Acting on a window — click a row or press
`Return` on a selection — hands key **back** first, so focusing a
same-app window still works; facet then drops to the background.
`Esc` backs out of search / the context menu but **stays in the
tree**.

You can also **right-click the `Desktop N` header** for a menu with
**Search** (`s`).

| Key | Action |
|---|---|
| `↓`/`↑`, `Ctrl-N`/`Ctrl-P`, `j`/`k` | move between rows |
| `Tab`/`⇧Tab`, `→`/`←`, `l`/`h` | jump to the prev/next workspace |
| `s` | type-to-filter: fuzzy-search windows across all workspaces (real text field, IME works) |
| `Space` | lift the selected row for drag-and-drop — a window row or a workspace header, with the same result as a drag; then arrows aim the target, `Return`/`Space` commits, `Esc` cancels |
| `m` | open the selected row's context menu (keyboard-navigable: `↑↓`/`Return`/`Esc`) |
| `Return` | commit a lift, or (not lifting) switch + focus like a click |
| `Esc` | back out one level — cancel a lift, else clear the filter, else exit search to nav; never leaves the tree (click away / `Return` on a window to leave nav) |

Window titles are resolved via Accessibility (`kAXTitle`, matched
by CGWindowID, short-TTL cached). Rows without a resolvable title
stay compact. Requires Accessibility (same grant as clicks).

### Grid overview keyboard

| Key | Action |
|---|---|
| Arrows | move the cell cursor |
| `Tab` / `⇧Tab` | cycle the cursor through the header + windows of the current cell |
| `Space` | lift the selection for keyboard DnD — a window (move) or the header slot (whole-cell swap); arrows re-aim, `Return`/`Space` commits |
| `Return` | commit a lift / switch when not lifted |
| `Esc` | cancel a lift / dismiss the overlay |

Cells paint with **ScreenCaptureKit thumbnails** (Screen Recording
grant); a background refresh keeps them warm
so the overlay opens with real screenshots, not icon fallbacks.

### Rail switcher keyboard

The rail takes key focus while it's up. Arrows browse along the
strip axis — `←`/`→` when docked top/bottom, `↑`/`↓` when docked
left/right.

| Key | Action |
|---|---|
| Arrows | rotate the strip — bring the prev/next workspace to the centre (or re-aim the target while carrying a lift) |
| `Tab` / `⇧Tab` | cycle the selection through the centred workspace's header + windows |
| `Space` | lift the selection for keyboard DnD — a window (move) or the header slot (whole-workspace swap); while carrying, `Space` drops |
| `Return` | commit a lift, or switch to the centred workspace |
| `Esc` | cancel a lift, then dismiss the rail |

## Install

```sh
brew install akira-toriyama/tap/facet

# Drop a fully-commented config into place (sane defaults) — do this
# BEFORE the first launch so facet reads it straight away:
curl --create-dirs -o ~/.config/facet/config.toml \
  https://raw.githubusercontent.com/akira-toriyama/facet/main/config.toml

# facet is a GUI agent — installing doesn't launch it. Open the app once:
open "$(brew --prefix)/opt/facet/Facet.app"
```

On first launch, grant **Accessibility** to *facet* (System
Settings → Privacy & Security → Accessibility) or clicks/drags
won't work; grant **Screen Recording** too if you want grid-view
thumbnails.

The `curl` line drops a fully-commented [config.toml](config.toml)
into place. facet opens no panel at launch: summon a view with
`facet view --open tree`, and bind that to a key
([Hotkey integration](#hotkey-integration)). The file's comments
describe each option. The shipped template **enables config
auto-persistence by default** (`[config]`, see [Configuration](#configuration)):
facet keeps your session edits across restarts. Comment out that
block if you'd rather facet never write to your config.toml.

## Configuration

facet reads `~/.config/facet/config.toml` (single source of truth)
and never writes to it — save one opt-in exception, startup
`[config] auto-promote` (below). See [config.toml](config.toml) at the
repo root for every option + inline docs. Runtime CLI overrides
(`facet daemon --theme dracula` etc.) apply for the current session only;
edit the file to make a change stick — or opt into config
auto-persistence (`[config]` below) to have facet keep your session
edits for you. A running facet applies the file each time you save it.
Two things wait for a restart: the `type` of a `[desktop.N]`, and any change to
its `[[desktop.N.section]]` blocks.

facet takes nothing from a file that is not valid TOML. A running facet keeps
the config it has; one that starts with such a file manages no mac desktop.
Until the file is fixed, `last error` in `facet query --status` gives the
reason. A date or a multi-line string (`"""`) is refused the same way, although
it is valid TOML. In any other file, a bad value or block costs only itself.
`facet config --validate` lists every problem in the file.

Frequently-touched keys:

- `[theme] name` — any name `facet --help` lists under `daemon --theme`
  (`terminal` is the default), or `random`
  (picks one at each launch / `daemon --reload`, excluding `system`)
- `[tree]` table — `preview-mode` (`popover` / `mirror`), plus the
  panel geometry seed `pos-x` / `pos-y` / `width` / `height` (screen
  points, **top-left origin**: 0,0 = top-left of the main screen, y
  down; all four needed). Authoritative each launch / `daemon --reload`;
  drags / CLI geom are session-only, so set it here to pin the panel.
  Same coords as `facet view --open tree --pos-x/...`. Also `line-pets` —
  opt-in arcade sprites (`chomp` / `ghost`) that walk the **tree panel's
  outer border** (riding a transparent overlay just in front of the
  frame); a shared decoration from the sill theming library (the same
  pets ride halo's focus ring). Tune with `pet-scale` (default 0.9) and
  `pet-lap-seconds` (default 8). Empty = off.
- `[layout]` table — `inner-gap` (space between tiled windows) and
  `outer-gap` (distance from the screen edges), in points. `outer-gap`
  sets all four edges; `outer-gap-top` / `-bottom` / `-left` /
  `-right` override individual edges. All default 0 (flush tiling);
  clamp to [0, 1000]. Applies to every layout; floating windows excluded.
  `smart-gaps` (default `false`) drops the outer gap when a workspace
  holds a single tiled window, so a lone window goes edge-to-edge.
- `[animation]` table — animate transitions instead of snapping.
  `enabled` (default `false` — opt in by setting `true`) is the master
  switch; `curve` picks the feel: `cubic` (default, ease-out), `spring`
  (bouncy), `silky` (smooth, longer), `snappy` (crisp), or `random` (one
  per transition). `duration-ms` overrides the length (clamp [80, 800]);
  unset = each curve's own default. `event-driven` (default `true` when
  the master is on) covers the background open / close reflow — set it
  to `false` to keep WS-switch + user-triggered retile animated but
  snap on background opens / closes. Covers the workspace switch
  (directional filmstrip slide), retile / layout change (in-place
  reflow), stack cycle (old top slides out / next slides in), and
  window open / close (existing tiled windows glide to their new sizes;
  the new window snaps to its tile slot). Pure public AX; macOS
  "Reduce motion" forces instant transitions regardless.
- `[border]` table — a neon border on every view (tree panel, plus a
  screen-edge frame on the grid overview + rail), layered on top of
  `theme`. `effect` = `off` (default), `random` or one of sill's
  effects (`neon`, `cyber`, `rainbow`, …; the editor completes the names);
  `glow` (default `true`) toggles the bloom; `width` sets the line width (px, clamp 0.5–30,
  default 1.5).
  The border flashes a neon burst on a workspace switch. `color-cycle-ms`
  (clamp 1000–120000, default 6000 — lower is faster) is the period of the
  continuous animation: `rainbow`'s hue rotation, and — when
  `min-width`/`max-width` are both set (max > min, each 0.5–30) — a
  width breath that oscillates the border between them (any effect,
  overriding the fixed `width`). Off shows a plain theme-accent border.
- `[window]` table — `raise-on-open` controls how a freshly-opened
  **floating** window (a sheet / dialog / palette, an
  `[[exclude]]`-floated window, or any window facet auto-floats) is
  surfaced on first sight, since it can be born *under* the tiled
  layout. A one-shot nudge on the window's open, not a continuous pin
  (a pre-existing float isn't touched on a desktop switch): `raise`
  (default) lifts it to the front of its own app's window stack without
  stealing focus; `activate` brings the owning app frontmost on
  every fresh float (this *does* steal focus each time — pick it when
  `raise` can't surface floats that open under a different app); `off`
  leaves it where the app placed it. Only floating windows are touched.
- `[[exclude]]` rules — keep popups / unnamed / auxiliary windows out
  of the tiling layout. Match by `app` (bundle-id regex), `title`
  (regex; `^$` = unnamed), `role` / `subrole` (exact AX), and/or
  `max-width` / `max-height` (points). Keys within a rule AND; rules
  OR (first match wins). `action = "float"` (default) keeps the window
  tracked but untiled; `"ignore"` drops it entirely; `"manage"`
  force-tiles a window the allowlist floated / ignored (the escape
  hatch for an app that mislabels a real window with a non-standard
  subrole). The template ships three rules: System Settings floats, and
  facet ignores Chrome's transient pop-ups and the Accessibility prompt.
  (System sheets / dialogs / palettes are auto-floated by AX role
  regardless.)
- `[[rule]]` adopt-rules — set facets on a window the moment facet
  adopts it. Each rule is a `match` (a facet filter WHERE-clause, e.g.
  `app=Safari and not floating`) plus the facets to set: `workspace`
  (move to a named workspace), `tags`, and `floating` / `sticky` /
  `master`. A global, top-level block like `[[exclude]]` (fires on
  every mac desktop), evaluated in declaration order; a window picks up
  every matching rule's facets. The declarative successor to the
  retired `[[assign]]`. A malformed `match` is loud + non-fatal (that
  rule is skipped; the rest still run).
- `[alias]` filter aliases — name a filter expression once
  (`web = 'app~=Chrome or app~=Safari'`) and reference it as `@web`
  anywhere a filter appears: `[desktop.N] match`, `[[rule]] match`,
  `facet section --match`, `facet query --filter`. Names are
  kebab-case, references case-insensitive, nesting allowed (cycles are
  rejected loudly). A `match` referencing a missing alias drops that
  desktop / rule with an error (`config --validate` exits 1) — never a
  silent never-match. An isolate desktop whose `match` is a single
  alias reference and whose `label` is omitted shows the alias name as
  its section header.
- `[[desktop.N.section]]` blocks — the per-mac-desktop section model
  (`N` = the mac desktop's Mission Control position). An ordered list of
  **workspace spatial cells** describes that desktop; each is
  `{ label, layout }`. `label` names the workspace (optional,
  else unnamed and shown by its 1-based index); `layout` is an optional
  layout seed; the count of these is that desktop's workspace count. A
  window's membership changes only by drag or `facet window --move-to N`.
  A section has no other key: any other one is ignored on load, the row
  stays a workspace, and `config --validate` reports the key and exits 1.
  To filter windows across workspaces, make the whole desktop an **isolate
  desktop** (`[desktop.N] type = "isolate"`, below).
  `facet workspace --rename` overrides a label at
  runtime. Two modes: **no** `[[desktop.N.section]]` anywhere → every mac
  desktop gets the default workspaces automatically; **any** present →
  **opt-in**: facet manages only the mac desktops that have a section
  block; a mac desktop without one is left untouched (windows as-is, panel
  hidden there). **A block facet cannot decode does not hand the other
  desktops back**: if every declared block is dropped (say, the only
  `[desktop.N]` has a typo in its `type`), facet manages **nothing**
  and tells you why — run `facet config --validate`. Being opt-in is what
  you *wrote*, not what survived; a broken block must never promote facet
  to seizing desktops you never gave it. All three views render the same section list, with exactly
  one workspace highlighted; on the rail the active workspace is the centre
  hero.
- `[desktop.N]` table — the **typed desktop**: `type = "workspace"` or
  `"isolate"` (one ordinal = one desktop = one type; a sections-only config
  implies `workspace`). An **isolate desktop** writes its single always-on `match`
  directly on the table: `match` (required, a facet-filter WHERE-clause),
  optional `layout` (the engine that tiles the matched windows; `"float"`
  leaves them floating), optional `show-non-matching` (default `false`;
  `true` adds a "holding" tree section listing the parked rest), optional
  `label`. It has no `[[desktop.N.section]]` blocks and no sub-workspaces,
  and renders in the tree only. A table that has keys but no `type`, or an
  isolate desktop without `match`, is dropped, and so are the
  `[[desktop.N.section]]` rows under it.
- **Per-window tags** are free-form strings attached at **runtime**
  (session-only) with `facet window --tag NAME` (and `--untag` /
  `--toggle-tag` / `--retag`). An isolate desktop or `[[rule]]` whose `match`
  contains `tag~=NAME` targets every window carrying NAME; `facet query
  --tags` lists every tag currently in use. Optionally, `[tags] defined
  = ["web", "code", …]` seeds a **vocabulary** — names offered as
  autocomplete in the tree's tag editor (`t`) before any window uses them
  (names only; tag colors stay runtime). The editor's Rename and Delete act on
  every window that carries the tag and on this vocabulary, for the session;
  `[config]` below keeps the result.
- `[config]` table — **opt-in config auto-persistence**. Set
  `export-path` and facet auto-*exports* a live snapshot of your effective
  config (renames, isolate `match` edits, layout changes, tag vocabulary) to
  that separate file on every session edit — surgically, leaving
  config.toml untouched. Add `auto-promote = true` and the next launch
  promotes a snapshot that is newer than config.toml onto it (the one
  sanctioned write; a hand-edit between sessions still wins). No UI — fully
  automatic. The code default is off, but the **shipped template turns
it on** — comment out `[config]` to opt out.

## CLI

facet is **CLI-driven**: `facet <domain> --<verb>` posts a distributed
notification to the running server, and exits `3` when none runs. Bind
these from whatever hotkey tool you already use (skhd, Karabiner,
Raycast, Hammerspoon, macOS Shortcuts, …). Full cheatsheet:
`facet --help`.

```sh
# Per-view ops — NAME ∈ tree | grid | rail, required for every op.
facet view --open NAME            # open NAME (idempotent)
facet view --open rail --edge left  # dock the rail strip (top|bottom|left|right)
facet view --hide NAME            # close NAME
facet view --toggle NAME          # toggle NAME

# Tiling
facet workspace --layout NAME     # bsp | stack | master-left | master-right | master-top | master-bottom | master-center | grid | spiral | float
facet workspace --retile          # re-apply active WS's layout (any tiling mode)
facet workspace --balance         # reset master ratio / count to the even baseline
facet workspace --rotate 90|180|270        # rotate the bsp tree clockwise (bsp only)
facet workspace --mirror horizontal|vertical # flip the bsp tree left↔right / top↔bottom
facet window --toggle-float          # flip focused window float flag
facet window --toggle-sticky         # pin it across every workspace (PiP / timer /
                                     # chat); flip off → drops it as a tiled window
                                     # of the workspace you're on. session-only,
                                     # per mac desktop.
facet window --toggle-orientation    # bsp: rotate the focused window's parent split
facet window --cycle-stack next|prev # rotate stack to next / previous member
facet window --grow-master|--shrink-master   # master width ±0.05 (master-* engines)
facet window --inc-master|--dec-master       # master window count ±1 (master-* engines)

# view --open tree opens directly in keyboard nav: facet takes focus
# immediately (Spotlight-style) so the arrows / Return / search (s)
# work at once. Acting on a window (click a row or Return) hands key
# back first, so same-app focus still works. You can also right-click
# the "Desktop N" header for Search. The grid and the rail take key focus
# when they open, and keep it until they close.

# Workspace ops
facet workspace --focus N               # switch to workspace N (1-indexed)
facet workspace --focus NAME            # switch by name (stable across reorder)
facet workspace --focus next|prev|recent # step (wraps) / return to previous
facet workspace --add                   # append a new workspace
facet workspace --remove TARGET         # remove WS (current | index N); windows → neighbour
facet workspace --rename NAME           # rename the active workspace
facet workspace --move N                # move active workspace to position N
facet window --move-to N          # move focused window to workspace N
facet window --move-to N --follow # …and switch to N too (send-and-follow)
facet window --mark NAME          # tag the focused window with a mark
facet window --focus-mark NAME    # jump focus to that window (switches WS)
facet window --unmark NAME        # remove a mark
                                  # 1:1 — a window holds one mark; reassigning
                                  # a name moves it off the old window.
                                  # session-only, per mac desktop.

# Section — address ANY section (a workspace, or an isolate desktop's
# synthesized section) by its 1-based tree index or its label. `--focus`
# activates it (switch to the workspace, or focus an isolate-desktop section's
# first window). `--rename` sets its display label at runtime; on an ISOLATE
# desktop it renames the DESKTOP itself (`[desktop.N] label`) — the symmetric
# twin of `--match`, which can already retarget what that desktop holds, so a
# frozen name would end up lying about it. Session-only by default (reset on
# relaunch, NOT on `facet daemon --reload`), and persisted through the snapshot if
# `[config] export-path` is set, exactly like `--match`. An empty label reverts.
# The holding section refuses — it is synthesized from the match's complement
# and has no name to give. You can also rename from the tree: right-click a
# section header → Section ▸ Rename.
facet section --focus N            # focus the Nth section in tree order
facet section --focus LABEL        # focus the section labelled LABEL
facet section --rename N "label"   # rename the Nth section's display label

# `--match` retargets an ISOLATE DESKTOP's filter (the `facet filter` predicate)
# live, session-only (same lifetime as --rename: reset on relaunch, kept on
# `daemon --reload`). Isolate-desktop-only — a workspace section is rejected.
# An empty PREDICATE reverts to the config match. You can also edit from the
# tree: right-click the isolate-desktop header → Section ▸ Edit match (or press `m`).
facet section --match N "tag~=web" # retarget the isolate desktop, re-tiles at once
facet section --match N ""          # revert the isolate desktop's match to config

# Scratchpad — named hidden shelves (dropdown-terminal / notes pattern)
facet scratchpad --stash NAME     # park the focused window onto a named
                                  # shelf (hides it off-screen)
facet scratchpad --toggle NAME    # summon it onto the current workspace as
                                  # a floating overlay — or re-park it to the
                                  # shelf if it's already visible here
facet scratchpad --release NAME   # drop it off the shelf as a normal tiled
                                  # window of the workspace you're on
                                  # no spawn (existing windows only); 1:1
                                  # name↔window; session-only, per mac desktop.
facet query --status              # snapshot: backend, theme, workspaces,
                                  # stashed shelves, last error, timestamp
facet query --windows             # every window as flat JSON (all mac
                                  # desktops) — raw props + per-window
                                  # facet state, or null when unmanaged.
                                  # Filter with jq:
                                  #   facet query --windows \
                                  #     | jq '.[] | select(.facet.tags[]? == "190")'
facet query --windows --filter EXPR  # post-filter that array with a
                                  # facet filter expr (a WHERE clause):
                                  # field op value (= ~= ^= $= *= |=) +
                                  # bare presence (tag/floating/…) joined
                                  # by and/or/not/(). Bad expr is loud-
                                  # but-non-fatal: caret to stderr, shows
                                  # all windows (exit 0). e.g.:
                                  #   facet query --windows \
                                  #     --filter 'tag~=web and not floating'
facet query --tags                # every tag in use, sorted by name, with
                                  # the number of windows that carry it:
                                  #   [{"name":"190","windows":2}]
                                  # It counts the rows of `query --windows`,
                                  # so a hidden window and one on another mac
                                  # desktop count. [] until a window is tagged

# Config — it loads the file the way the server does and answers "what will
# facet actually DO with this file?", so it reports BOTH what breaks the schema
# (wrong type / unknown name / out-of-range / unknown key or table / a `[[rule]]`
# with no apply key / an `[[exclude]]` with no constraint) AND what facet throws
# AWAY although the schema allows it: an `[desktop.N] type = "isolate"` with no
# `match`, a `match` that names an alias you never defined. The schema is the one
# that powers editor completion, so the editor (taplo) marks the same violations.
# CI-friendly exit codes: 0 valid, 1 violation, dropped block or unparseable
# TOML. WARNINGS print but never fail the check: a partial `[tree]` geometry, a
# key that does nothing where it stands, a filter field facet does not have.
facet config --validate           # lint the config file

# Server controls
facet daemon --theme NAME         # session-only theme (--help lists every NAME)
facet daemon --reload             # re-read config.toml now (saving the
                                  # file does it too)
facet daemon --quit               # terminate the running server
facet daemon --resign             # re-sign Facet.app (after brew install)
facet daemon --rescue             # recover windows stranded after a crash
facet --help                      # full reference
facet view --help                 # one domain's part of it
```

Unknown flag / view / theme names exit `2` with a stderr
message — typos fail loudly rather than silently no-op. Shorthand
(shell aliases / hotkey bindings) is your environment's job, not
facet's.

### Crash recovery

facet hides a window by parking it in the bottom-right **corner of its
screen** (macOS doesn't allow a window fully off-screen without
SIP-off, so facet keeps a 1-px sliver on-screen). With the Dock at the
bottom or on the right, macOS stops the sliver at the Dock's edge
instead.

A **clean quit** (`facet daemon --quit` or Cmd+Q) restores every parked
window to where it was — automatically. But if facet **crashes** (or is
`kill`ed), those windows stay stranded in the corner.

To recover, run:

```sh
facet daemon --rescue
```

It moves any corner-stranded window back on-screen. Notes:

- **Current desktop only** — macOS lets an app move windows on the
  *active* Space only, so run `daemon --rescue` on each desktop that has a
  stranded window (switching to a desktop also auto-heals it the moment
  facet sees it).
- Works whether or not facet is running (it's a one-shot — it doesn't
  start the server).
- Windows return to a visible position, not necessarily their exact
  pre-crash spot.

### Window tags

A window can carry any number of **free-form string tags** — created
on first use, session-only, attached live from the CLI. They feed
`match` predicates: an isolate desktop or `[[rule]]` whose `match` contains
`tag~=NAME` (see [Configuration](#configuration)) targets every window
carrying NAME.

```sh
facet window --tag NAME           # add a tag to the focused window
facet window --untag NAME         # remove a tag from the focused window
facet window --toggle-tag NAME    # flip a tag on the focused window
facet window --retag OLD NEW      # replace one tag with another on it
facet query --tags                # every tag in use + its window count (JSON)
```

### Hotkey integration

facet exposes only a CLI surface — pick whatever hotkey tool
you already trust. Quick examples:

**[chord](https://github.com/akira-toriyama/chord)** — sibling
TOML-driven keyboard + mouse hotkey daemon for macOS. Same
hexagonal Swift shape as facet; one config file, no GUI.

```toml
[[bindings]]
name   = "facet workspace 1"
input  = "ctrl + alt - 1"
action-shell = "/opt/homebrew/bin/facet workspace --focus 1"

[[bindings]]
name   = "move focused window to workspace 1"
input  = "ctrl + shift + alt - 1"
action-shell = "/opt/homebrew/bin/facet window --move-to 1"
```

**skhd** (`~/.config/skhd/skhdrc`):

```
ctrl + alt - 1          : facet workspace --focus 1
ctrl + alt - 2          : facet workspace --focus 2
ctrl + shift + alt - 1  : facet window --move-to 1
ctrl + shift + alt - 2  : facet window --move-to 2
```

**Karabiner-Elements**: bind shell commands via the *Complex
Modifications* JSON (`shell_command`: `/opt/homebrew/bin/facet
workspace --focus 1`).

**Hammerspoon**: `hs.hotkey.bind({"ctrl","alt"}, "1", function()
hs.execute("/opt/homebrew/bin/facet workspace --focus 1") end)`.

#### Bonus: a loading skeleton for mac-desktop switches

For the flicker-obsessed — you know who you are. macOS hands out no
"a mac-desktop switch is *about* to start" hook, so facet only hears about
the move *after* the slide — just late enough that the incoming
mac desktop flashes the previous mac desktop's tree for a frame. Not the
fix we'd frame and hang on the wall.

But if that single-frame blink nags at you the way it nagged at us:
have your hotkey tool fire `facet view --open tree --loading 2000` *right
before* the mac-desktop-switch keys. facet lays a skeleton over the tree,
holds it through the slide, and lifts it the instant the new mac
desktop's workspaces load (or at 2 s — whichever comes first). With
[chord](https://github.com/akira-toriyama/chord), `action-shell`
runs first and `action-keys` forwards the real keystroke through:

```toml
[[bindings]]
name         = "space-left + facet tree"
input        = "ctrl + fn - left"
action-shell = "facet view --open tree --loading 2000"
action-keys  = "ctrl + fn - left"
```

> **Upgrading from v8 or older?** Every command now starts with a domain:
> `facet --view tree` is `facet view --open tree`, and the old form is a
> hard error (`exit 2`). A chord / skhd `action-shell` swallows that exit
> code silently, so a stale `facet --view tree --loading 2000` binding
> would quietly stop painting the skeleton with no visible failure.
> Re-check your bindings against the table in
> [docs/cli-migration.md](docs/cli-migration.md).

A hack? Absolutely. A tiny love letter to everyone who notices
single frames? Also that. 💙

## Debugging

Set `FACET_DEBUG=1` to mirror everything that goes into
`/tmp/facet.log` to stderr as well, and to turn on verbose
tracing (refresh ticks, backend commands, focus retries, grid
DnD events, …). `./run.sh` sets it for you; for a raw binary
prefix the command:

```sh
FACET_DEBUG=1 .build/release/facet              # foreground — events scroll live
FACET_DEBUG=1 .build/release/facet 2>&1 | tee bug.log   # capture for an issue
```

`FACET_DEBUG` is read once at server startup. Without it the app
stays quiet on stderr and `log.debug` calls are zero-cost — so a
brew-installed `facet` never pollutes your shell. (There is no
`--debug` flag: passing one exits `2` like any unknown flag.)

## Build from source

```sh
./run.sh             # build release → kill any running instance → launch Facet.app
./run.sh --dev       # same but builds Facet-dev.app (parallel bundle id;
                     #   coexists with a Homebrew install for TCC isolation)
./stop.sh            # kill any running facet (release / dev / raw SwiftPM)
```

`./run.sh` is the day-to-day rebuild loop — bumps the bundle,
swaps it in, brings it on screen. `./stop.sh` is the "I lost
track of what's running" escape hatch.

`./install-cli.sh` puts the `facet` command of this build on your
PATH. It links `Facet.app/Contents/MacOS/facet` into the first
writable directory of `/opt/homebrew/bin`, `/usr/local/bin` and
`~/.local/bin`, and links nothing when another `facet` is already
installed (Homebrew's, for example). To run this build beside
another `facet`, call it by its path:

```sh
./Facet.app/Contents/MacOS/facet view --open tree
```

Just verifying without a bundle:

```sh
swift build          # compile only
swift test           # XCTest — needs Xcode (CLT has none)
```

## Honest limitations

- **Apple Silicon only**. Intel Macs are out of scope.
- **Multi-display layout / preview positioning is lightly tested**
  — the primary dev box is single-display. File issues with repro
  steps if you hit oddness on multi-monitor setups.
- **Window preview** needs Screen Recording.
- **Ad-hoc signed builds re-prompt** for Accessibility on every
  rebuild. Run `./setup-signing-cert.sh` once, in a terminal, for a
  persistent self-signed identity that keeps the TCC grant stable
  across rebuilds; it asks for your login password once so that
  `codesign` can use the key without a dialog (Homebrew install gets
  ad-hoc — re-prompts on upgrade — because the install subprocess
  can't reach the login keychain).
- **Drop target is by vertical band of a workspace** in the
  tree view; dropping onto an empty workspace works (its header
  band is the target).
- **WS-wide preview** (hovering a workspace header) renders one
  overlay per window in that workspace, captured in parallel —
  cost scales with window count; 10+ windows briefly spike CPU
  on first hover.
- **Tunables live in `Sources/Facet*/Tunables.swift`** per
  module. Prefer adjusting those constants over scattering
  literals.

## Why "facet"

The user views every workspace as **the same data, just shown from
different angles**: a row in a sidebar, a tile in a grid, a chip in
a dock, etc. Each surface is a **facet** of the workspace model.
The architecture mirrors that: one core, many adapters, many views.

## License

[MIT](LICENSE) © akira-toriyama
