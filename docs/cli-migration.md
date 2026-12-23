# CLI migration

Three breaking changes to the command line, newest first. None left a
compatibility form: a spelling from before v9 exits `2`.

## `query --tags` prints objects (v10)

Each element was a tag's name. It is an object with the name and the number of
windows that carry the tag:

| | `facet query --tags` |
|---|---|
| Old | `["190", "web"]` |
| New | `[{"name": "190", "windows": 2}, {"name": "web", "windows": 5}]` |

- `jq '.[].name'` prints what `jq '.[]'` printed.
- The tags come from the rows of `facet query --windows`, so those of every
  mac desktop are listed. The old form listed the active mac desktop's only.
- `/tmp/facet-status.json` has no `tags` key.

## Every command has a domain (v9)

The top-level flags moved under two domains, `view` and `daemon`, so that
every command reads `facet <domain> --<verb>`.

| Old | New |
|---|---|
| `facet --view NAME` | `facet view --open NAME` |
| `facet --hide NAME` | `facet view --hide NAME` |
| `facet --toggle NAME` | `facet view --toggle NAME` |
| `facet --view rail --edge left` | `facet view --open rail --edge left` |
| `facet --view tree --loading 2000` | `facet view --open tree --loading 2000` |
| `facet --theme NAME` | `facet daemon --theme NAME` |
| `facet --reload` | `facet daemon --reload` |
| `facet --quit` | `facet daemon --quit` |
| `facet --resign` | `facet daemon --resign` |
| `facet --rescue` | `facet daemon --rescue` |
| `facet query` | `facet query --status` |

What else changed:

- **Check every hotkey binding.** chord and skhd do not show a command's
  exit code, so a binding with an old spelling does nothing, silently.
- `facet query` needs a running server (exit `3` without one). It used to
  print what the last server had left behind.
- A second `facet` server refuses to start (exit `1`) while one runs.
- **Restart the server after the upgrade.** The client finds a server by the
  lock it holds, and a v8 server holds none, so every command exits `3`
  until a v9 server runs.
- A flag given twice is an error; it used to be "the last one wins".
  `--pos-x`, `--pos-y`, `--width` and `--height` are refused on the grid and
  the rail, which used to ignore them.
- `--help` and `--version` stand alone, or `--help` follows a domain
  (`facet view --help`). They used to work anywhere on the line.
- Exit codes: `2` is a usage error and `3` is "no server running", nothing
  else. `daemon --resign` without an app or an identity, `daemon --rescue`
  without the Accessibility grant, and `config --validate` on a file it
  cannot read or parse now exit `1`.

The DNC strings on the wire did not change.

## `--flag=VALUE` → `--flag VALUE` (#227)

> The "new" column below is the spelling of that release. The section above
> is what came after it.

facet's CLI moved from GNU-style `--flag=VALUE` (equals sign) to
**yabai-style space-separated values** (`--flag VALUE`). This is a
**hard cutover**: the old `=` form is no longer accepted — it exits `2`
with an "unknown flag" error. There is no compatibility shim.

Why: facet's command structure already mirrors yabai's `-m DOMAIN`
(`window` / `workspace` / `section` / `scratchpad` / `query` / `config`);
bare-word values complete more naturally in a shell; and it matches the
family CLI convention. See [glossary](glossary.md#cli-grammar---flag-value) and
[architecture](architecture.md) → *CLI surface* for the design.

### ⚠️ Silent-break warning for chord / skhd / hammerspoon bindings

A hotkey tool's `action-shell` (chord, skhd) runs the command
**fire-and-forget** — it does not surface a non-zero exit code. So a
stale binding using the old `=` form will **fail silently**: the
command exits `2` and nothing happens, with no visible error. The most
load-bearing case is the loading-skeleton chord
(`facet --view=tree --loading=2000`), which would quietly stop masking
mac-desktop switches. **Re-check every binding** against the table
below.

### Grammar rules (the one model)

- Each value-bearing flag consumes its next token **unconditionally**
  (strict consumption / lookahead-zero). So negative coordinates read
  fine: `--pos-x -1440`.
- `=` is gone. There is no `--` sentinel and no quoting need — names
  forbid the characters that would require escaping.
- **No optional-value flags.** `--loading` and `workspace --remove`
  now take a required argument (see breaking changes).
- A missing value is a loud `exit 2` (`"<flag>: missing argument"`),
  never a silent mis-parse.

### Name policy (tags / marks / scratchpad / workspace names)

Names must be **non-empty**, must **not** start with `-`, and must
**not** contain spaces or any of `:` `=` `,`. Tags additionally strip a
leading `#` and reject a leading `_` (reserved for the `_default`
floor). The GUI tag box and config `[[tag]] name` normalize internal
spaces to `-` (so `"my tag"` → `my-tag`); on the CLI a space inside a
name is impossible (the shell already split it).

### Command translation

The table below is **illustrative, not exhaustive** — *every*
value-bearing flag migrated to the space form, not just the rows shown.

| Old (`=` form) | New (space form) |
|---|---|
| `facet --view=tree` | `facet --view tree` |
| `facet --hide=grid` | `facet --hide grid` |
| `facet --toggle=rail` | `facet --toggle rail` |
| `facet --view=rail --edge=left` | `facet --view rail --edge left` |
| `facet --view=tree --loading=2000` | `facet --view tree --loading 2000` |
| `facet --view=tree --pos-x=8 --pos-y=8 --width=400 --height=600` | `facet --view tree --pos-x 8 --pos-y 8 --width 400 --height 600` |
| `facet --theme=dracula` | `facet --theme dracula` |
| `facet workspace --focus=2` | `facet workspace --focus 2` |
| `facet workspace --focus=next` | `facet workspace --focus next` |
| `facet workspace --layout=bsp` | `facet workspace --layout bsp` |
| `facet workspace --rotate=90` | `facet workspace --rotate 90` |
| `facet workspace --mirror=horizontal` | `facet workspace --mirror horizontal` |
| `facet workspace --rename=work` | `facet workspace --rename work` |
| `facet workspace --move=3` | `facet workspace --move 3` |
| `facet workspace --remove` (active) | `facet workspace --remove current` |
| `facet workspace --remove=2` | `facet workspace --remove 2` |
| `facet window --move-to=1 --follow` | `facet window --move-to 1 --follow` |
| `facet window --mark=a` | `facet window --mark a` |
| `facet window --focus=left` | `facet window --focus left` |
| `facet window --cycle-stack=next` | `facet window --cycle-stack next` |
| `facet window --tag=web` | `facet window --tag web` |
| `facet scratchpad --stash=notes` | `facet scratchpad --stash notes` |
| `facet status` | `facet query` |

### Breaking changes beyond the `=` → space mechanics

1. **`facet status` → `facet query`.** The read verb was renamed (the
   snapshot output is identical). A bare `facet status` now exits `2`.
2. **`--loading` requires a value** (`--loading MS`); `0` disables it.
   The bare `--loading` (defaulted to 500 ms) is gone.
3. **`workspace --remove` requires a target**: `current` (the active
   workspace — what bare `--remove` used to mean) or a 1-based index.
   `next` / `prev` / `recent` / name targets are not supported here.
4. **Stricter names.** A leading `-`, an internal space, or any of
   `:` `=` `,` is now rejected for tag / mark / scratchpad / workspace
   names (previously some slipped through).

### Unchanged

- The DNC control strings on the wire (`view:rail+edge:left`,
  `workspace:name:NAME`, …) are **byte-identical** — only the
  user-facing grammar changed, not the server protocol.
- `--help` / `--version` / `--resign` still work anywhere on the
  command line (global, by convention).
- TOML config keys are unaffected (this migration is CLI-only).
