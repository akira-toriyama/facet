// The `facet --help` reference text.
//
// It lives in FacetCore, not in the FacetApp executable that prints it, so
// the test suite can read exactly what the user reads (no test target links
// FacetApp). FacetCore's no-AppKit rule holds: this is a pure string.
//
// A list the code already holds is DERIVED here, never typed: the `--theme`
// row is built from sill's `canonicalThemeNames`, the same list
// `canonicalTheme` validates against. Until t-z4p5 that row was a hand-typed
// literal; sill grew its catalog from 13 to 35 and retired one of the 13
// (`catppuccin-latte`), so the help advertised a name the CLI rejected with
// exit 2 and hid 23 it accepted. `CLIHelpTests` holds the row to the catalog.

import Palette

public enum CLIHelp {

    /// The full `facet --help` text, as printed.
    public static let text = """
        facet — Swift workspace + window manager for macOS.

        USAGE
          facet [COMMAND]                    client mode (post to server)
          facet                              server mode (start the app)

        VIEW OPERATIONS                      NAME ∈ tree | grid | rail
          facet --view NAME                  open NAME (idempotent)
          facet --hide NAME                  close NAME
          facet --toggle NAME                toggle NAME

          --view tree opens directly in keyboard nav: facet takes key
          focus immediately (Spotlight-style) so the arrow keys,
          Enter and search (s) work the moment it appears. Acting on a
          window — click a row or Enter a selection — hands key back
          first, so same-app focus still works. (Right-clicking the
          "Desktop N" header also opens Search.)

          --edge top|bottom|left|right is a --view rail modifier:
          dock the rail's workspace strip against that screen edge
          (default bottom, or [rail] edge in config). Top/bottom
          browse with ←/→, left/right with ↑/↓. Example:
            facet --view rail --edge left

          --loading MS is a --view tree modifier: paint a loading
          skeleton over the tree, cleared as soon as new content
          loads OR after MS milliseconds (0 = off), whichever comes
          first — so MS is just a safety cap. Fire it just BEFORE a
          mac-desktop switch (bind it ahead of your switch hotkey) so
          the panel shows a placeholder during the switch instead of
          the previous mac desktop's tree. Only valid with
          --view tree; grid / rail exit 2.
          Example:
            facet --view tree --loading 2000

          GEOMETRY MODIFIERS (--view tree only; grid ignores)
            --pos-x N --pos-y N --width N --height N
              Place the tree panel at exact screen coords with explicit
              size. TOP-LEFT origin: (0,0) = top-left of the main
              screen, x right, y DOWN. Coords may be negative (an off-
              main screen). All four are required together (none / all).
              Use case: screenshot automation, deterministic UI tests.
              (Persist via `[tree]` config.)
              Example (8 px in from the top-left):
                facet --view tree --pos-x 8 --pos-y 8 \\
                       --width 400 --height 600

          NAME is required for every view op (no implicit "tree").
          Shell aliases handle shorthand if you want it:
            alias fa='facet --view tree'
            alias fg='facet --view grid'

        WORKSPACE                            (active / target workspace)
          facet workspace --focus N          switch to workspace N
                                             (1-indexed; idempotent)
          facet workspace --focus NAME       switch by name (stable
                                             across reorder)
          facet workspace --focus next       step to next / previous
          facet workspace --focus prev       workspace (wraps)
          facet workspace --focus recent     return to the previous one
          facet workspace --layout NAME      set the workspace's layout
                                             (bsp | stack | master-left |
                                             master-right | master-top |
                                             master-bottom | master-center |
                                             grid | spiral | float)
          facet workspace --retile           re-apply the layout
                                             (no-op when float)
          facet workspace --balance          reset master ratio / count
                                             to the even baseline
          facet workspace --rotate 90|180|270  rotate the bsp tree
                                             clockwise (bsp only)
          facet workspace --mirror horizontal|vertical  flip the bsp
                                             tree left↔right / top↔bottom
          facet workspace --add              append a new workspace
          facet workspace --remove TARGET    remove a workspace — TARGET is
                                             `current` (the active one) or a
                                             1-based index; its windows move
                                             to a neighbour
          facet workspace --rename NAME      rename the active workspace
          facet workspace --move N           move the active workspace to
                                             position N (reorder)

        SECTION                              (address a section by index/label)
          facet section --focus N            focus the Nth section in tree
                                             order (1-based; a workspace switches,
                                             an isolate desktop's synthesized
                                             section focuses its first window)
          facet section --focus LABEL        focus the section labelled LABEL
                                             (numeric = index; else label)
          facet section --rename N LABEL     rename the Nth section. A workspace
                                             takes the catalog name; an isolate
                                             desktop's MATCHED section renames the
                                             DESKTOP itself ([desktop.N] label) —
                                             the twin of --match, which can already
                                             retarget what it holds. Session-only,
                                             persisted via the snapshot if [config]
                                             export-path is set (same terms as
                                             --match). Empty LABEL reverts. The
                                             holding section refuses — it is the
                                             match's complement and has no name
                                             to give
          facet section --match N PREDICATE  set the Nth section's match to a
                                             `facet filter` predicate, live — on a
                                             isolate desktop this retargets what it
                                             tiles vs parks (session-only; the tree
                                             re-filters at once; empty PREDICATE
                                             reverts to the config match;
                                             relaunch resets, `reload` keeps)
        WINDOW                               (focused window)
          facet window --move-to N           move it to workspace N
          facet window --move-to N --follow  …and switch there too
          facet window --mark NAME           tag it with a mark (label;
                                             1:1 — one mark per window)
          facet window --focus-mark NAME     jump focus to the marked
                                             window (switches WS if needed)
          facet window --unmark NAME         remove a mark
          facet window --tag NAME            add tag NAME (creates NAME if
                                             new; #-prefix ok, e.g. --tag
                                             #190). Tags are a free-form window
                                             attribute an isolate desktop can
                                             select on: `match='tag~=NAME'`.
          facet window --untag NAME          remove tag NAME (rejects an
                                             unknown tag)
          facet window --toggle-tag NAME     add / remove tag NAME
                                             (creates NAME if new)
          facet window --retag OLD NEW       replace tag OLD with NEW in
                                             one step (OLD must exist;
                                             creates NEW; OLD==NEW is a
                                             no-op)
          facet window --toggle-float        flip its float flag
          facet window --toggle-sticky       pin it across every workspace
                                             (PiP / timer / chat); flip off
                                             to drop it as a tiled window
          facet window --focus DIR           move focus to the tiled
                                             neighbour up|down|left|right
                                             (no-op at an edge)
          facet window --move DIR            swap the focused window with
                                             that neighbour (up|down|
                                             left|right)
          facet window --toggle-orientation  bsp: rotate the focused
                                             window's parent split
          facet window --cycle-stack next    rotate stack to next member
          facet window --cycle-stack prev    rotate stack to previous
                                             member (stack only)
          facet window --grow-master         widen the master area +0.05
          facet window --shrink-master       narrow the master area -0.05
          facet window --inc-master          one more window in master
          facet window --dec-master          one fewer window in master
                                             (master-* engines only)

        SCRATCHPAD                           (named hidden shelves)
          facet scratchpad --stash NAME      park the focused window onto
                                             a named shelf (hides it)
          facet scratchpad --toggle NAME     summon it onto the current
                                             workspace, or re-park it if
                                             already visible here
          facet scratchpad --release NAME    drop it off the shelf as a
                                             tiled window of this workspace

          facet doesn't bind keyboard shortcuts. Wire one up with
          your shortcut tool of choice (skhd, Karabiner-Elements,
          hammerspoon, …):
            # ~/.config/skhd/skhdrc
            ctrl + alt - 1 : facet workspace --focus 1
            ctrl + alt - 2 : facet workspace --focus 2
            ctrl + shift + alt - 1 : facet window --move-to 1

        QUERY
          facet query                        print server's view of the
                                             world: backend, theme,
                                             workspaces (active marker +
                                             window counts), last error,
                                             snapshot timestamp. Reads
                                             /tmp/facet-status.json
                                             (server writes atomically).
                                             Greppable line format.
          facet query --windows              print EVERY window as a flat
                                             JSON array — raw props +
                                             per-window facet state (or
                                             null when unmanaged), across
                                             all mac desktops. Pipe to jq:
                                               facet query --windows \\
                                                 | jq '.[]
                                                   | select(.facet.tags[]?
                                                            == "190")'
          facet query --windows --filter EXPR
                                             post-filter that array with a
                                             facet filter expression (a
                                             WHERE clause): field op value
                                             atoms (= ~= ^= $= *= |=), bare
                                             presence (tag / floating / …),
                                             joined by and / or / not / ().
                                             Case-insensitive (trailing ` s`
                                             = sensitive). LOUD-but-non-fatal
                                             — a bad expression prints a
                                             caret to stderr and shows all
                                             windows (exit 0). Examples:
                                               facet query --windows \\
                                                 --filter 'app=Safari'
                                               facet query --windows \\
                                                 --filter 'tag~=web and not floating'
          facet query --tags                 print the defined tag
                                             vocabulary as a JSON array
                                             (declaration order); [] when
                                             no tags are defined.

        SERVER CONTROLS
          facet --theme NAME                 \(themeCell)
          facet --quit                       terminate the server
          facet --reload                     re-read config.toml + apply
                                             (theme / preview-mode). The
                                             server also auto-reloads on
                                             file edits via FSEvents — this
                                             flag is the explicit trigger
                                             for scripts that want a
                                             deterministic moment.
          facet --resign                     re-sign Facet.app with the
                                             persistent "facet Local
                                             Signing" identity + restart
                                             (run once after `brew install`
                                             / upgrade — Homebrew sandbox
                                             can't set up the cert itself)
          facet --rescue                     recover after a crash: move
                                             windows stranded in the
                                             screen corner back on-screen
                                             (current desktop only; re-run
                                             per desktop). A clean quit
                                             restores them automatically

          facet --version                    print the version + exit
          facet --help                       this help

        EXIT CODES
          0   success (DNC posted, server started, or query printed;
              `config --validate` = structurally valid)
          1   `--resign` codesign failed, or `config --validate` found
              schema violations / a DROPPED block (see stderr)
          2   unknown flag / view / theme name, a bad value, a missing
              argument, or a dropped legacy `--flag=VALUE` form (stderr
              lists what was expected)
          3   no server running for the requested client-mode action
              (start one with ./run.sh); also: `facet query` when
              the data file is missing
          4   query data present but malformed (server bug —
              `./stop.sh && ./run.sh`)

        CONFIG
          facet config --validate            check ~/.config/facet/config.toml —
                                             the strict counterpart to the
                                             lenient load. Answers "what will
                                             facet actually DO with this file?",
                                             so it reports both what is
                                             MALFORMED (wrong type / bad enum /
                                             out-of-range / typo'd key) and what
                                             facet THREW AWAY (an isolate desktop
                                             with no `match`, a `[[rule]]` with
                                             no apply key, an `[[exclude]]` with
                                             no constraint, a section carrying the
                                             RETIRED `unassigned` key — each
                                             schema-perfect and each discarded
                                             whole).
                                             exit 0 valid, 1 violation or dropped
                                             block, 2 unparseable TOML. Clamped
                                             values are warnings — they print but
                                             never fail the check, because a typo
                                             can never break the layout.

          ~/.config/facet/config.toml is the single source of truth.
          Install template:
          https://github.com/akira-toriyama/facet/blob/main/config.toml

        DOCS
          https://github.com/akira-toriyama/facet
        """

    /// Column where the help's right-hand description column starts.
    static let descriptionColumn = 37

    /// Widest description cell, so the theme list keeps the help's widest
    /// line (77 columns) and fits an 80-column terminal.
    static let descriptionWidth = 40

    /// The description cell of the `--theme NAME` row: every theme the CLI
    /// accepts, wrapped two spaces in from the description column, then the
    /// `random` meta-name. The first line follows the command on its row;
    /// the rest carry the column indent themselves.
    static var themeCell: String {
        let names = canonicalThemeNames.filter { $0 != "random" }
        var lines = [
            "set the theme for this session only",
            "(edit config.toml to keep it). NAME is",
            "one of these \(names.count) themes:",
        ]
        lines += wrap(names, width: descriptionWidth - 2).map { "  " + $0 }
        if canonicalThemeNames.contains("random") {
            lines.append(#"or "random" (any of them but system)."#)
        }
        let indent = String(repeating: " ", count: descriptionColumn)
        return lines.enumerated()
            .map { $0.offset == 0 ? $0.element : indent + $0.element }
            .joined(separator: "\n")
    }

    /// Wrap `items` into comma-separated lines no wider than `width`,
    /// breaking only between items: a theme name keeps its hyphens on one
    /// line. An item wider than `width` gets a line of its own.
    static func wrap(_ items: [String], width: Int) -> [String] {
        var lines: [String] = []
        var line = ""
        for (i, item) in items.enumerated() {
            let word = i == items.count - 1 ? item : item + ","
            if line.isEmpty {
                line = word
            } else if line.count + 1 + word.count <= width {
                line += " " + word
            } else {
                lines.append(line)
                line = word
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }
}
