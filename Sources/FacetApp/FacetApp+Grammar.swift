// facet's whole command line, declared once (sill CLIKit): how argv
// resolves, which handler runs, `--help` (whole and per domain), the usage
// errors and the EXIT CODES table all come from this one table. facet keeps
// the vocabulary, the summaries, what a value means, and the handlers. A new
// flag is a new row here, plus its wire string in `controlCommand(for:)` when
// it is posted to the server.
//
// Help fits an 80-column terminal: the longest usage line puts the summary
// column at 44, so a summary line holds at most 36 characters
// (CLIDispatchTests).

import CLIKit
import FacetCore
import Foundation
import Palette

extension FacetApp {

    static let grammar = CLIKit.Grammar(
        tool: "facet", version: bundleVersion(executable: Bundle.main.executableURL),
        summary: "Swift workspace + window manager for macOS",
        bare: "run the server (opens no panel)",
        domains: [viewDomain, workspaceDomain, sectionDomain, windowDomain,
                  scratchpadDomain, queryDomain, daemonDomain, configDomain],
        exitCodes: [
            1: "the command failed (stderr says why): `config --validate` found\n"
                + "a violation or a dropped block, or could not read or parse the\n"
                + "file; `daemon --resign` or `--rescue` could not run; or bare\n"
                + "`facet` found another server running",
            3: "also: `query` before the server has written its first data",
            4: "`query` data is malformed (a server bug: restart the server)",
        ],
        footer: """
            KEYBOARD SHORTCUTS
              facet binds none. Wire a command to a key with your shortcut tool
              (chord, skhd, Karabiner-Elements, …), for example in skhd:
                ctrl + alt - 1         : facet workspace --focus 1
                ctrl + shift + alt - 1 : facet window --move-to 1

            CONFIG
              ~/.config/facet/config.toml is the single source of truth.
              Template: https://github.com/akira-toriyama/facet/blob/main/config.toml

            DOCS
              https://github.com/akira-toriyama/facet
            """)

    // MARK: - Domains

    private static let viewDomain = CLIKit.Domain(
        "view", "panels; NAME is tree, grid or rail (needs a running server)",
        verbs: [
            CLIKit.Verb(
                "--open", .takes("NAME"),
                "open NAME (idempotent). The tree\nopens in keyboard nav: arrows, Enter\nand search (s) work at once",
                modifiers: ["--edge", "--loading", "--pos-x", "--pos-y", "--width", "--height"],
                needsDaemon: true, run: post),
            CLIKit.Verb("--hide", .takes("NAME"), "close NAME", needsDaemon: true, run: post),
            CLIKit.Verb("--toggle", .takes("NAME"), "open NAME, or close it when open", needsDaemon: true, run: post),
        ],
        modifiers: [
            CLIKit.Modifier(
                "--edge", .takes("SIDE"),
                "rail only: dock against top, bottom,\nleft or right (default: [rail] edge)"),
            CLIKit.Modifier(
                "--loading", .takes("MS"),
                "tree only: cover the tree with a\nskeleton until new content loads,\nor for MS at most (0 = off). Send it\njust before a mac-desktop switch"),
            CLIKit.Modifier(
                "--pos-x", .takes("N"),
                "tree only: left edge, in points from\nthe main screen's top-left corner\n(negative = a screen to its left)"),
            CLIKit.Modifier("--pos-y", .takes("N"), "tree only: top edge, y downward"),
            CLIKit.Modifier("--width", .takes("N"), "tree only: panel width"),
            CLIKit.Modifier(
                "--height", .takes("N"),
                "tree only: panel height. Give all\nfour of --pos-x --pos-y --width\n--height, or none"),
        ])

    private static let workspaceDomain = CLIKit.Domain(
        "workspace", "the active workspace (needs a running server)",
        verbs: [
            CLIKit.Verb(
                "--focus", .takes("TARGET"),
                "switch to TARGET: a 1-based index,\na name, next, prev or recent",
                needsDaemon: true, run: post),
            CLIKit.Verb(
                "--layout", .takes("NAME"),
                "set the layout, one of:\n"
                    + wrap(canonicalLayoutModes, width: 34).map { "  " + $0 }.joined(separator: "\n"),
                needsDaemon: true, run: post),
            CLIKit.Verb("--retile", "re-apply the layout", needsDaemon: true, run: post),
            CLIKit.Verb("--balance", "reset the master ratio and count", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--rotate", .takes("DEGREES"),
                "rotate the bsp tree clockwise by 90,\n180 or 270", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--mirror", .takes("AXIS"),
                "flip the bsp tree: horizontal\n(left ↔ right) or vertical (top ↔\nbottom)",
                needsDaemon: true, run: post),
            CLIKit.Verb("--add", "append a workspace", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--remove", .takes("TARGET"),
                "remove a workspace: `current` or an\nindex. Its windows go to a neighbour",
                needsDaemon: true, run: post),
            CLIKit.Verb("--rename", .takes("NAME"), "rename it", needsDaemon: true, run: post),
            CLIKit.Verb("--move", .takes("N"), "move it to position N", needsDaemon: true, run: post),
        ])

    private static let sectionDomain = CLIKit.Domain(
        "section", "a section, by its order in the tree (needs a running server)",
        verbs: [
            CLIKit.Verb(
                "--focus", .takes("TARGET"),
                "focus TARGET: a 1-based index or a\nlabel. Switches to a workspace; on\nan isolate desktop, focuses the\nsection's first window",
                needsDaemon: true, run: post),
            CLIKit.Verb(
                "--rename", .takes("N", "LABEL"),
                "rename the Nth section: a workspace,\nor the isolate desktop itself. ''\ngoes back to the configured label",
                needsDaemon: true, run: post),
            CLIKit.Verb(
                "--match", .takes("N", "PREDICATE"),
                "retarget an isolate desktop with a\n`facet filter` predicate, for this\nsession. '' goes back to the config",
                needsDaemon: true, run: post),
        ])

    private static let windowDomain = CLIKit.Domain(
        "window", "the focused window (needs a running server)",
        verbs: [
            CLIKit.Verb(
                "--move-to", .takes("N"), "move it to workspace N",
                modifiers: ["--follow"], needsDaemon: true, run: post),
            CLIKit.Verb("--mark", .takes("NAME"), "mark it NAME (one mark per window)", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--focus-mark", .takes("NAME"),
                "focus the window marked NAME, on any\nworkspace", needsDaemon: true, run: post),
            CLIKit.Verb("--unmark", .takes("NAME"), "remove the mark NAME", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--tag", .takes("NAME"),
                "add the tag NAME. An isolate desktop\ncan select on it: match='tag~=NAME'",
                needsDaemon: true, run: post),
            CLIKit.Verb("--untag", .takes("NAME"), "remove the tag NAME", needsDaemon: true, run: post),
            CLIKit.Verb("--toggle-tag", .takes("NAME"), "add or remove the tag NAME", needsDaemon: true, run: post),
            CLIKit.Verb("--retag", .takes("OLD", "NEW"), "replace the tag OLD with NEW", needsDaemon: true, run: post),
            CLIKit.Verb("--toggle-float", "flip its float flag", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--toggle-sticky",
                "pin it across every workspace, or\nunpin it as a tiled window", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--focus", .takes("DIR"),
                "focus the tiled neighbour: up, down,\nleft or right", needsDaemon: true, run: post),
            CLIKit.Verb("--move", .takes("DIR"), "swap it with that neighbour", needsDaemon: true, run: post),
            CLIKit.Verb("--toggle-orientation", "bsp: rotate its parent split", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--cycle-stack", .takes("DIR"),
                "stack: show the next or prev member", needsDaemon: true, run: post),
            CLIKit.Verb("--grow-master", "master-*: widen the master by 0.05", needsDaemon: true, run: post),
            CLIKit.Verb("--shrink-master", "master-*: narrow the master by 0.05", needsDaemon: true, run: post),
            CLIKit.Verb("--inc-master", "master-*: one more window in master", needsDaemon: true, run: post),
            CLIKit.Verb("--dec-master", "master-*: one fewer window in master", needsDaemon: true, run: post),
        ],
        modifiers: [
            CLIKit.Modifier("--follow", "switch to workspace N too"),
        ])

    private static let scratchpadDomain = CLIKit.Domain(
        "scratchpad", "named hidden shelves (needs a running server)",
        verbs: [
            CLIKit.Verb(
                "--stash", .takes("NAME"), "hide the focused window on it", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--toggle", .takes("NAME"),
                "summon its window here, or put it\nback when it is already here",
                needsDaemon: true, run: post),
            CLIKit.Verb(
                "--release", .takes("NAME"),
                "take it off the shelf as a tiled\nwindow of this workspace", needsDaemon: true, run: post),
        ])

    private static let queryDomain = CLIKit.Domain(
        "query", "what the server sees, read-only (needs a running server)",
        verbs: [
            CLIKit.Verb(
                "--status",
                "backend, theme, workspaces, last\nerror and timestamp, one per line",
                needsDaemon: true, run: query),
            CLIKit.Verb(
                "--windows",
                "every window on every mac desktop,\nas a JSON array (`facet` is null for\nan unmanaged one)",
                modifiers: ["--filter"], needsDaemon: true, run: query),
            CLIKit.Verb(
                "--tags",
                "every tag in use, sorted by name,\nand how many windows carry it, as\nJSON: [{\"name\":\"190\",\"windows\":2}]",
                needsDaemon: true, run: query),
        ],
        modifiers: [
            CLIKit.Modifier(
                "--filter", .takes("EXPR"),
                "keep the windows a `facet filter`\nexpression matches, for example\n'tag~=web and not floating'. A bad\nEXPR warns and keeps every window"),
        ])

    private static let daemonDomain = CLIKit.Domain(
        "daemon", "the server",
        verbs: [
            CLIKit.Verb("--theme", .takes("NAME"), themeSummary, needsDaemon: true, run: post),
            CLIKit.Verb(
                "--reload",
                "re-read config.toml now (saving the\nfile does it too)", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--quit", "stop the server and put every parked\nwindow back", needsDaemon: true, run: post),
            CLIKit.Verb(
                "--resign",
                "re-sign Facet.app with the \"facet\nLocal Signing\" identity and restart.\nRun it once after `brew install` or\n`brew upgrade`; needs no server",
                run: resign),
            CLIKit.Verb(
                "--rescue",
                "after a crash: move the windows left\nin a screen corner of this mac\ndesktop back on screen; needs no\nserver",
                run: rescue),
        ])

    private static let configDomain = CLIKit.Domain(
        "config", "~/.config/facet/config.toml (needs no server)",
        verbs: [
            CLIKit.Verb(
                "--validate",
                "report what facet cannot use as\nwritten (exit 1) and what has no\neffect (a warning, exit 0)",
                run: validateConfig),
            CLIKit.Verb(
                "--emit-schema", "print its JSON Schema (Draft-07)", run: emitSchema),
        ])

    // MARK: - Derived help text

    /// The `--theme NAME` row. The list is DERIVED from the names
    /// `classifyThemeName` accepts, never typed: a hand-typed one once named a
    /// retired theme and hid 23 live ones (t-z4p5).
    static var themeSummary: String {
        let names = canonicalThemeNames.filter { $0 != "random" }
        var lines = ["set the theme for this session (edit", "config.toml to keep it), one of:"]
        lines += wrap(names, width: 34).map { "  " + $0 }
        if canonicalThemeNames.contains("random") {
            lines.append("or random (any of them but system)")
        }
        return lines.joined(separator: "\n")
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

    // MARK: - Version

    /// `CFBundleShortVersionString` of the .app that `executable` sits in, or
    /// a development build for a bare binary (`.build/…/facet`). The symlinks
    /// are resolved first: started through Homebrew's `bin/facet`,
    /// `Bundle.main` is the link's directory and holds no Info.plist.
    static func bundleVersion(executable: URL?) -> String {
        guard let contents = executable?.resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent(),
            let plist = NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist")),
            let version = plist["CFBundleShortVersionString"] as? String
        else { return "(development build)" }
        return version
    }
}
