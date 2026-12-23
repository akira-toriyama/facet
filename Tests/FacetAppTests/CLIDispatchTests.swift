import CLIKit
import DaemonKit
import FacetCore
import Foundation
import Palette
import Testing
@testable import FacetApp

/// facet's command line through sill CLIKit, exactly as `main` runs it minus
/// the exit (`CLIKit.finish`): data in, data out. The rules themselves (one
/// verb per domain, duplicate flags, hints, help layout) are pinned in sill's
/// CLIKitTests; what is pinned here is facet's table, its wire strings and
/// what it refuses.
///
/// No test dispatches a well-formed posting verb: with a server running on
/// this Mac it would reach it. The wire is read from `controlCommand(for:)`.
@Suite struct CLIDispatchTests {

    private func invocation(_ argv: [String]) throws -> CLIKit.Invocation {
        guard case .run(let inv) = try CLIKit.resolve(argv, FacetApp.grammar).get() else {
            throw ValueError("\(argv) is not a command")
        }
        return inv
    }

    private func wire(_ argv: [String]) throws -> String {
        try FacetApp.controlCommand(for: invocation(argv))
    }

    // MARK: - The wire

    /// Every posting verb and the string it sends. FROZEN: an old CLI must
    /// drive a new server and back.
    private static let wires: [(argv: [String], wire: String)] = [
        (["view", "--open", "tree"], "view:tree"),
        (["view", "--open", " TREE "], "view:tree"),
        (["view", "--open", "rail", "--edge", "Left"], "view:rail+edge:left"),
        (["view", "--open", "tree", "--loading", "5000"], "view:tree+loading:5000"),
        (["view", "--height", "600", "--pos-y", "-1440", "--loading", "0", "--open", "tree",
          "--pos-x", "8", "--width", "400"], "view:tree+loading:0+geom:8,-1440,400,600"),
        (["view", "--hide", "grid"], "hide:grid"),
        (["view", "--toggle", "rail"], "toggle:rail"),
        (["workspace", "--focus", "2"], "workspace:2"),
        (["workspace", "--focus", "Next"], "workspace:next"),
        (["workspace", "--focus", "Web"], "workspace:name:Web"),
        (["workspace", "--layout", "BSP"], "set-layout:bsp"),
        (["workspace", "--retile"], "retile"),
        (["workspace", "--balance"], "workspace-balance"),
        (["workspace", "--rotate", "270"], "workspace-rotate:270"),
        (["workspace", "--mirror", "vertical"], "workspace-mirror:vertical"),
        (["workspace", "--add"], "workspace-add"),
        (["workspace", "--remove", "current"], "workspace-remove:"),
        (["workspace", "--remove", "3"], "workspace-remove:3"),
        (["workspace", "--rename", "Mail"], "workspace-rename:Mail"),
        (["workspace", "--move", "1"], "workspace-move:1"),
        (["section", "--focus", "2"], "section-focus:index:2"),
        (["section", "--focus", "My Web: 1"], "section-focus:label:My Web: 1"),
        (["section", "--rename", "2", "a: b"], "section-rename:2:a: b"),
        (["section", "--rename", "2", ""], "section-rename:2:"),
        (["section", "--match", "1", "tag~=web"], "section-match:1:tag~=web"),
        (["section", "--match", "1", ""], "section-match:1:"),
        (["window", "--move-to", "4"], "window-move:4"),
        (["window", "--follow", "--move-to", "4"], "window-move-follow:4"),
        (["window", "--mark", "a"], "window-mark:a"),
        (["window", "--focus-mark", "a"], "window-focus-mark:a"),
        (["window", "--unmark", "a"], "window-unmark:a"),
        (["window", "--tag", "#190"], "window-tag:190"),
        (["window", "--untag", "web"], "window-untag:web"),
        (["window", "--toggle-tag", "web"], "window-toggle-tag:web"),
        (["window", "--retag", "old", "#new"], "window-retag:old:new"),
        (["window", "--toggle-float"], "window-toggle-float"),
        (["window", "--toggle-sticky"], "window-toggle-sticky"),
        (["window", "--focus", "left"], "window-focus-dir:left"),
        (["window", "--move", "down"], "window-move-dir:down"),
        (["window", "--toggle-orientation"], "window-toggle-orientation"),
        (["window", "--cycle-stack", "prev"], "window-cycle-stack:prev"),
        (["window", "--grow-master"], "window-grow-master"),
        (["window", "--shrink-master"], "window-shrink-master"),
        (["window", "--inc-master"], "window-inc-master"),
        (["window", "--dec-master"], "window-dec-master"),
        (["scratchpad", "--stash", "term"], "scratchpad-stash:term"),
        (["scratchpad", "--toggle", "term"], "scratchpad-toggle:term"),
        (["scratchpad", "--release", "term"], "scratchpad-release:term"),
        (["daemon", "--theme", "Dracula"], "theme:dracula"),
        (["daemon", "--reload"], "reload"),
        (["daemon", "--quit"], "quit"),
    ]

    @Test(arguments: wires)
    func everyPostingVerbSendsItsFrozenWire(argv: [String], wire expected: String) throws {
        #expect(try wire(argv) == expected)
    }

    /// The table above misses no verb: every one either posts or is a handler
    /// that runs in the client.
    @Test func everyVerbIsAccountedFor() {
        let local: Set = [
            "query --status", "query --windows", "query --tags",
            "daemon --resign", "daemon --rescue", "config --validate", "config --emit-schema",
        ]
        let posted = Set(Self.wires.compactMap { row -> String? in
            guard let inv = try? invocation(row.argv) else { return nil }
            return "\(inv.domain) \(inv.verb)"
        })
        let declared = Set(FacetApp.grammar.domains.flatMap { d in
            d.verbs.map { "\(d.name) \($0.flag)" }
        })
        #expect(posted.isDisjoint(with: local))
        #expect(posted.union(local) == declared)

        // CLIKit cannot catch a missing `needsDaemon` here: facet gives exit 3 a
        // meaning of its own.
        let needsDaemon = Set(FacetApp.grammar.domains.flatMap { d in
            d.verbs.filter(\.needsDaemon).map { "\(d.name) \($0.flag)" }
        })
        #expect(needsDaemon == posted.union(local.filter { $0.hasPrefix("query ") }))
    }

    /// Only a flag that some domain knows is told to name its domain.
    @Test @MainActor func aFlagBeforeTheDomainIsNamedForWhatItIs() {
        func reason(_ flag: String) -> String {
            CLIKit.dispatch([flag], FacetApp.grammar)?.stderr ?? ""
        }
        #expect(reason("--foo").contains("unknown flag '--foo'"))
        #expect(reason("--reload").contains("needs a domain before it: `facet daemon --reload`"))
    }

    @Test func theLinkKeepsTheFrozenNames() {
        #expect(FacetApp.link.controlName == "com.facet.app.control")
        #expect(FacetApp.link.statusPath == "/tmp/facet-status.json")
        #expect(FacetApp.link.lockPath == "/tmp/facet.lock")
    }

    // MARK: - Values facet refuses (exit 2, before any server is looked for)

    @Test(arguments: [
        (["view", "--open", "dock"], "unknown view 'dock', expected tree, grid, rail"),
        (["view", "--open", "tree", "--edge", "left"], "--edge has no effect on the tree"),
        (["view", "--open", "grid", "--loading", "5"], "--loading has no effect on the grid"),
        (["view", "--open", "rail", "--pos-x", "1"], "--pos-x has no effect on the rail"),
        (["view", "--open", "tree", "--loading", "-1"], "--loading needs milliseconds"),
        (["view", "--open", "tree", "--width", "9"], "got 1 of the 4"),
        (["view", "--open", "tree", "--width", "0"], "--width needs an integer above 0, got '0'"),
        (["view", "--open", "rail", "--edge", "middle"], "unknown edge 'middle'"),
        (["workspace", "--focus", "-x"], "invalid workspace name '-x'"),
        (["workspace", "--layout", "tall"], "unknown layout 'tall'"),
        (["workspace", "--rotate", "45"], "unknown angle '45', expected 90, 180, 270"),
        (["workspace", "--remove", "next"], "needs `current` or a workspace index"),
        (["workspace", "--move", "0"], "needs an index (1-based), got '0'"),
        (["section", "--focus", ""], "needs an index or a label"),
        (["section", "--rename", "2", "--focus"], "invalid label '--focus'"),
        (["section", "--match", "1", "--focus"], "needs a `facet filter` predicate"),
        (["section", "--match", "1", "nosuch=1"], "no such filter field: nosuch"),
        (["window", "--mark", "a b"], "invalid mark name 'a b'"),
        (["window", "--tag", "_x"], "invalid tag name '_x'"),
        (["window", "--focus", "north"], "unknown direction 'north'"),
        (["scratchpad", "--stash", ""], "invalid scratchpad name ''"),
        (["daemon", "--theme", "draclua"], "unknown theme 'draclua' (did you mean 'dracula'?)"),
    ])
    @MainActor
    func aBadValueIsAUsageError(argv: [String], reason: String) throws {
        let out = try #require(CLIKit.dispatch(argv, FacetApp.grammar))
        #expect(out.exitCode == 2)
        #expect(out.stderr.hasPrefix("facet: "))
        #expect(out.stderr.contains(reason), "\(out.stderr)")
        #expect(out.stderr.hasSuffix("See `facet \(argv[0]) --help`.\n"))
    }

    /// A retired theme gets sill's own account of it, not a nearest-name guess.
    @Test func aRetiredThemeSaysWhy() throws {
        let tomb = try #require(retiredThemeNames.first)
        #expect(throws: ValueError("daemon --theme: '\(tomb.name)' was \(tomb.story)")) {
            try wire(["daemon", "--theme", tomb.name])
        }
    }

    /// The caret points into the predicate, so nothing may follow it on its line.
    @Test @MainActor func aMalformedPredicateKeepsItsCaretLine() throws {
        let out = try #require(CLIKit.dispatch(["section", "--match", "1", "app="], FacetApp.grammar))
        let lines = out.stderr.split(separator: "\n").map(String.init)
        #expect(lines.count == 4)
        #expect(lines[1] == "app=")
        #expect(lines[2].hasPrefix("    ^ "))
        #expect(lines[3] == "See `facet section --help`.")
    }

    // MARK: - Help and version

    @Test @MainActor func helpFitsAnEightyColumnTerminal() throws {
        let topics = [["--help"]] + FacetApp.grammar.domains.map { [$0.name, "--help"] }
        for argv in topics {
            let out = try #require(CLIKit.dispatch(argv, FacetApp.grammar))
            #expect(out.exitCode == 0)
            for line in out.stdout.split(separator: "\n") {
                #expect(line.count <= 80, "\(argv): \(line.count) columns: \(line)")
            }
        }
    }

    /// The `--theme` list was once typed by hand; it named a retired theme and
    /// hid 23 live ones (t-z4p5).
    @Test func themeHelpListsExactlyTheNamesTheCLIAccepts() {
        let listed = FacetApp.themeSummary.split(separator: "\n")
            .filter { $0.hasPrefix("  ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: " ")
            .components(separatedBy: ", ")
        #expect(listed + ["random"] == canonicalThemeNames)
        #expect(FacetApp.themeSummary.contains("or random"))
    }

    @Test func wrapBreaksOnlyBetweenItems() {
        #expect(FacetApp.wrap(["aurora-flux", "neon-noir", "shades-of-purple", "tron"], width: 24)
            == ["aurora-flux, neon-noir,", "shades-of-purple, tron"])
        #expect(FacetApp.wrap(["ab", "a-very-long-theme-name", "cd"], width: 8)
            == ["ab,", "a-very-long-theme-name,", "cd"])
        #expect(FacetApp.wrap([], width: 40).isEmpty)
    }

    /// Homebrew links `bin/facet` into the bundle; the version is the bundle's
    /// however the binary was reached.
    @Test func theVersionIsReadThroughASymlink() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("facet-version-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        let macOS = dir.appendingPathComponent("Facet.app/Contents/MacOS")
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        let binary = macOS.appendingPathComponent("facet")
        try Data().write(to: binary)
        #expect(FacetApp.bundleVersion(executable: binary) == "(development build)")

        try PropertyListSerialization
            .data(fromPropertyList: ["CFBundleShortVersionString": "9.8.7"], format: .xml, options: 0)
            .write(to: dir.appendingPathComponent("Facet.app/Contents/Info.plist"))
        let link = dir.appendingPathComponent("facet")
        try fm.createSymbolicLink(at: link, withDestinationURL: binary)
        #expect(FacetApp.bundleVersion(executable: binary) == "9.8.7")
        #expect(FacetApp.bundleVersion(executable: link) == "9.8.7")
        #expect(FacetApp.bundleVersion(executable: nil) == "(development build)")
    }
}
