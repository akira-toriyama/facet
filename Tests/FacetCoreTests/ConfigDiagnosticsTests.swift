import ConfigSchema
import Foundation
import Testing
@testable import FacetCore

/// t-r5yz — every way config.toml can lose something the user WROTE, and the promise
/// that each one says so (`FacetConfig.diagnostics`).
///
/// What facet does not run on as written is an `.error`, and `config --validate`
/// exits 1 on it. What it took although part of it can have no effect is a `.warning`.
/// The daemon logs both and boots.
struct ConfigDiagnosticsTests {

    private func errors(_ toml: String) -> [String] {
        FacetConfig.load(source: toml).diagnostics
            .filter { $0.severity == .error }.map(\.message)
    }
    private func warnings(_ toml: String) -> [String] {
        FacetConfig.load(source: toml).diagnostics
            .filter { $0.severity == .warning }.map(\.message)
    }
    private func expectError(_ toml: String, contains needle: String,
                             _ comment: Comment? = nil,
                             sourceLocation: SourceLocation = #_sourceLocation) {
        let found = errors(toml)
        #expect(found.contains { $0.contains(needle) }, comment ?? "\(found)",
                sourceLocation: sourceLocation)
    }

    // MARK: - [desktop.N] — the drop that started the task

    /// The reported symptom: `--validate` said "valid — 0 configured desktop(s)"
    /// while the whole table was in the bin.
    @Test func isolateDesktopWithoutMatchIsAnError() {
        expectError("""
        [desktop.2]
        type = "isolate"
        label = "Web"
        """, contains: "needs a non-empty `match`")
    }

    /// A missing `type` drops the table AND silently discards the `label` with
    /// it — doubly invisible.
    @Test func desktopWithoutTypeIsAnError() {
        expectError("""
        [desktop.2]
        label = "Web"
        """, contains: "desktop.2 (config.toml:1:1): 'label' requires 'type'")
    }

    @Test func unknownDesktopTypeIsAnError() {
        expectError("""
        [desktop.2]
        type = "board"
        """, contains: "desktop.2.type (config.toml:2:8): 'board' not in [workspace, isolate]")
    }

    /// A stray isolate-only key on a WORKSPACE desktop is the other severity:
    /// the table SURVIVES, facet just ignores the key. Warning → exit 0.
    @Test func strayIsolateKeyOnAWorkspaceDesktopIsOnlyAWarning() {
        let toml = """
        [desktop.1]
        type = "workspace"
        match = 'app~=Chrome'
        """
        #expect(warnings(toml).contains { $0.contains("`match` is isolate-only") })
        #expect(errors(toml).isEmpty, "the desktop still decodes — nothing was lost")
        #expect(FacetConfig.load(source: toml).macDesktopMetaConfigs[1] != nil)
    }

    /// `[desktop.0]` / `[desktop.foo]` — addressed to facet, names no ordinal.
    /// Was a bare `continue`: the table simply never existed.
    @Test func nonOrdinalDesktopHeaderIsAnError() {
        expectError("""
        [desktop.0]
        type = "workspace"
        """, contains: "'0' does not match the required pattern")
        expectError("""
        [desktop.foo]
        type = "workspace"
        """, contains: "'foo' does not match the required pattern")
    }

    /// 🔴 The non-deterministic one. `Int` accepts a zero-pad, so `[desktop.01]`
    /// and `[desktop.1]` are the SAME ordinal — one of the user's two tables was
    /// overwritten, and WHICH one depended on the per-process Dictionary hash
    /// seed. Now the survivor is deterministic (sorted header order) AND the
    /// collision is loud. Run it twice: the winner may not wobble.
    @Test func collidingDesktopSpellingsAreLoudAndDeterministic() {
        let toml = """
        [desktop.1]
        type = "workspace"
        label = "One"

        [desktop.01]
        type = "isolate"
        label = "Zero"
        match = 'app~=Chrome'
        """
        expectError(toml, contains: "both name mac desktop 1")
        let a = FacetConfig.load(source: toml).macDesktopMetaConfigs[1]
        let b = FacetConfig.load(source: toml).macDesktopMetaConfigs[1]
        #expect(a?.label == b?.label, "the winner must not depend on the hash seed")
        #expect(a?.label == "Zero", "sorted header order: desktop.01 < desktop.1")
    }

    /// ⬅ The bug the FIRST cut of this feature shipped, caught by adversarial
    /// review running the real binary. The collision guard claimed the ordinal
    /// BEFORE the table was known to parse, so a broken spelling that sorts first
    /// evicted a perfectly valid sibling — and then, because the new opt-in rule
    /// says "declared but nothing decoded → manage nothing", facet went
    /// completely dead on a config the user had gotten right. A dropped table
    /// claims nothing.
    @Test func aDroppedSpellingDoesNotEvictAValidSibling() {
        let toml = """
        [desktop.01]
        type = "isolate"
        label = "Bad"

        [desktop.1]
        type = "workspace"
        label = "Good"
        """
        let c = FacetConfig.load(source: toml)
        #expect(c.macDesktopMetaConfigs[1]?.label == "Good",
                "the valid table must survive its broken twin")
        #expect(c.isMacDesktopManaged(ordinal: 1))
        // The [desktop.01] drop is reported against its LITERAL header — sending
        // the user to `[desktop.1]` would point at the line that is FINE.
        #expect(errors(toml).contains { $0.contains("desktop.01 (config.toml:1:1): isolate desktop") })
        // …and no collision is claimed, because there wasn't one: only one table
        // ever held the ordinal.
        #expect(!errors(toml).contains { $0.contains("both name mac desktop") })
    }

    @Test func duplicateSectionLabelIsAnError() {
        expectError("""
        [[desktop.1.section]]
        label = "Code"

        [[desktop.1.section]]
        label = "Code"
        """, contains: "duplicate label")
    }

    @Test func nonOrdinalSectionHeaderIsAnError() {
        expectError("""
        [[desktop.0.section]]
        label = "Code"
        """, contains: "'0' does not match the required pattern")
    }

    /// An isolate desktop has no sections. The DESKTOP survives, but every
    /// section block written under it is discarded → error, not warning.
    @Test func sectionsUnderAnIsolateDesktopAreAnError() {
        expectError("""
        [desktop.2]
        type = "isolate"
        match = 'app~=Chrome'

        [[desktop.2.section]]
        label = "Code"
        """, contains: "an isolate desktop has no sections")
    }

    // MARK: - [[rule]] / [[exclude]] — the three that logged NOTHING at all

    @Test func ruleWithoutMatchIsAnError() {
        expectError("""
        [[rule]]
        tags = ["web"]
        """, contains: "rule[0] (config.toml:1:1): required key 'match' is missing")
    }

    /// Two ways to have no apply op, and both used to vanish without a trace:
    /// a typo'd key (`tag`, singular) …
    @Test func ruleWithNoApplyKeyIsAnError() {
        expectError("""
        [[rule]]
        match = 'app~=Chrome'
        tag = "web"
        """, contains: "rule[0] (config.toml:1:1): at least one of [workspace, tags, floating, sticky, master]")
    }

    /// … and the RIGHT key with the wrong shape. `tags` takes an array; a bare
    /// string yields no op, so the rule was dropped and the user's windows simply
    /// never got tagged. (Found by this very test file getting it wrong.)
    @Test func ruleWithAScalarTagsValueIsAnError() {
        expectError("""
        [[rule]]
        match = 'app~=Chrome'
        tags = "web"
        """, contains: "rule[0].tags (config.toml:3:8): expected array of strings")
    }

    @Test func exclusionWithNoConstraintIsAnError() {
        expectError("""
        [[exclude]]
        action = "ignore"
        """, contains: "exclude[0] (config.toml:1:1): at least one of [app, title,")
    }

    // MARK: - match GRAMMAR (D1) — not a drop, but worse: a DEAD desktop

    /// The block survives, so this is outside "block-drop" — and it is worse. The
    /// tree paints a caret while the park side silently does nothing, so the
    /// desktop tiles nothing and parks nothing. `--validate` never looked at the
    /// predicate's syntax at all.
    @Test func malformedIsolateMatchIsAnError() {
        expectError("""
        [desktop.2]
        type = "isolate"
        match = 'app~'
        """, contains: "the predicate does not parse")
    }

    @Test func malformedRuleMatchIsAnError() {
        expectError("""
        [[rule]]
        match = 'tag~'
        tags = ["web"]
        """, contains: "the predicate does not parse")
    }

    /// An unknown FIELD is soft — the predicate parses and commits, it just
    /// selects nothing. Same verdict `classifyMatchPredicate` gives the live
    /// editor, so `--validate` and the GUI can never disagree.
    @Test func unknownMatchFieldIsOnlyAWarning() {
        let toml = """
        [desktop.2]
        type = "isolate"
        match = 'bogus=1'
        """
        #expect(warnings(toml).contains { $0.contains("unknown field") })
        #expect(errors(toml).isEmpty)
    }

    // MARK: - TOML syntax — the loudest hole of all

    /// A file that is not TOML is refused whole: nothing of it is used, no mac
    /// desktop is managed, and the report names the line. A partial read would run
    /// on half of what the user wrote.
    @Test func unparseableTOMLIsRefusedWhole() {
        let c = FacetConfig.load(source: """
        [grid]
        cols = 6

        [theme]
        name = "terminal
        """)
        #expect(c.isRejected)
        #expect(c.gridCols == 4, "nothing before the broken line is used")
        #expect(!c.isMacDesktopManaged(ordinal: 1))
        #expect(c.diagnostics.map(\.severity) == [.error])
        #expect(c.refusal?.hasPrefix("not valid TOML (config.toml:5)") == true, "\(c.refusal ?? "")")
    }

    /// A value of the wrong type is reported, and costs only itself.
    @Test func aWrongTypeCostsOnlyItself() {
        let c = FacetConfig.load(source: "[grid]\ncols = \"six\"\nlabel-position = \"down\"\n")
        #expect(!c.isRejected)
        #expect(c.gridCols == 4)
        #expect(c.gridLabelPosition == "down")
    }

    /// A blank `match` and values that all come to nothing: only facet knows, so
    /// the decode says it.
    @Test func ruleThatComesToNothingIsAnError() {
        expectError("[[rule]]\nmatch = '  '\nfloating = true\n", contains: "rule[0] (config.toml:1:1): blank `match`")
        expectError("[[rule]]\nmatch = 'app=x'\nworkspace = ''\n", contains: "sets nothing")
        expectError("[[rule]]\nmatch = 'app=x'\ntags = ['a:b']\n",
                    contains: "\"a:b\" is not a valid tag name")
    }

    /// ⬅ Also from the review. The grammar check used to number `[[rule]] #N` over
    /// the SURVIVORS while the drop diagnostics numbered by FILE position — so one
    /// dropped rule made every later rule's match error point at the wrong table.
    /// In the one tool whose job is "which block of my file is broken", naming the
    /// wrong block is worse than saying nothing.
    @Test func ruleDiagnosticsAreNumberedByFilePositionNotBySurvivors() {
        let found = errors("""
        [[rule]]
        match = 'app~=Chrome'
        tag = "web"

        [[rule]]
        match = 'app~'
        tags = ["x"]
        """)
        #expect(found.contains { $0.contains("rule[0] (config.toml:1:1): at least one of [workspace,") })
        #expect(found.contains { $0.contains("rule[1].match") },
                "the malformed predicate is the file's SECOND rule: \(found)")
        #expect(!found.contains { $0.contains("rule[0].match") })
    }

    /// A tag name that fails `TagName` policy yields no op. The rule SURVIVED one
    /// tag short and nothing said so.
    @Test func aRejectedTagNameIsReported() {
        let found = errors("""
        [[rule]]
        match = 'app=Safari'
        tags = ["ok", "bad:tag"]
        """)
        #expect(found.contains { $0.contains("\"bad:tag\" is not a valid tag name") })
        // The rule itself lives — one good tag is still worth applying.
        let c = FacetConfig.load(source: """
        [[rule]]
        match = 'app=Safari'
        tags = ["ok", "bad:tag"]
        """)
        #expect(c.rules.count == 1)
        #expect(c.rules.first?.apply == [.addTag("ok")])
    }

    // MARK: - what is an error and what is a warning

    /// Every report of sill is an error but the one a `finish` only notes: a value that
    /// is not the one facet runs on is no "config valid".
    @Test(arguments: [
        ("[grid]\ncols = 99\n", "grid.cols (config.toml:2:8): must be ≤ 12"),
        ("[theme]\nname = \"draclua\"\n", "did you mean 'dracula'?"),
        ("[layout]\ndefault = \"bps\"\n", "layout.default"),
        ("[[desktop.1.section]]\nlayout = \"bps\"\n", "desktop.1.section[0].layout"),
        ("[desktop.2]\ntype = \"isolate\"\nmatch = 'app=x'\nlayout = \"bps\"\n",
         "desktop.2.layout"),
    ])
    func aValueFacetDoesNotRunOnIsAnError(source: String, needle: String) {
        expectError(source, contains: needle)
        #expect(errors(source).count == 1)
        #expect(warnings(source).isEmpty)
    }

    /// facet has no key with a grammar of its own yet, so the spec here is not
    /// `configSpec`: a text that `parse:` refuses (`refused`) is not used either.
    @Test func aRefusedTextIsAnError() {
        let spec = ConfigSchema.Spec<FacetConfig>(title: "", sections: [
            .init("theme", fields: [.string("name", \.theme, default: "", parse: { _ in nil })]),
        ])
        let file = ConfigFile("config.toml", seed: FacetConfig(), spec: spec)
            .load(text: "[theme]\nname = \"x\"\n")
        #expect(file.errors.map(\.rule) == [.refused(key: "name")])
        #expect(FacetConfig(file, isOnDisk: false).diagnostics.map(\.severity) == [.error])
    }

    /// Three of the four keys of the frame do nothing, and the fourth is not a typo.
    @Test func aPartOfTheTreeFrameIsAWarning() {
        let c = FacetConfig.load(source: "[tree]\npos-x = 10\ntheme = \"dracula\"\n")
        #expect(c.diagnostics.map(\.severity) == [.warning])
        #expect(c.treeTheme == "dracula", "the rest of the table stays")
        #expect(FacetConfig.load(source: """
            [tree]
            pos-x = 10
            pos-y = 20
            width = 300
            height = 400
            """).diagnostics.isEmpty)
    }

    // MARK: - the unreadable file (the last door out of the opt-in flip)

    /// ⬅ From the review. `load(path:)` collapsed "file exists but can't be read"
    /// (bad perms, saved in a non-UTF-8 encoding — plausible: this config carries
    /// Japanese comments) into a bare default config — which declares no desktop
    /// blocks — so facet concluded nobody had ever configured it and seized EVERY
    /// mac desktop. Bit-for-bit the destructive flip (c) exists to close.
    /// `--validate` already refused this path (exit 2, its comment calls the
    /// lenient collapse "a trap"); the daemon walked straight into it.
    @Test func anUnreadableConfigManagesNothing() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("facet-unreadable-\(getpid())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("config.toml")
        // Lone 0xFF — not valid UTF-8, so `String(data:encoding:)` returns nil.
        try Data([0xFF, 0xFE, 0xFD]).write(to: path)

        let c = FacetConfig.load(path: path.path)
        #expect(c.isRejected)
        #expect(c.declaresDesktopBlocks, "an existing config is a configured user")
        #expect(!c.isMacDesktopManaged(ordinal: 1),
                "facet must not seize desktops because it failed to read the file")
        #expect(!c.isMacDesktopManaged(ordinal: Int?.none))
        #expect(c.diagnostics.hasErrors)
        #expect(c.diagnostics.contains { $0.message.contains("cannot read \(path.path)") })
    }

    /// The contrast, and the case this must not break: NO config file at all is a
    /// fresh install, not a broken one → every mac desktop managed with defaults.
    @Test func aMissingConfigStillManagesEveryDesktop() {
        let c = FacetConfig.load(path: "/nonexistent/facet/config.toml")
        #expect(!c.declaresDesktopBlocks)
        #expect(c.isMacDesktopManaged(ordinal: 1))
        #expect(c.diagnostics.isEmpty)
    }

    // MARK: - `[config] export-path` = config.toml

    private func load(_ source: String, at path: String) -> FacetConfig {
        FacetConfig(FacetConfig.file(at: path).load(text: source), isOnDisk: true)
    }

    /// Every writer refuses this target, so the `[config]` feature is off, and
    /// `--validate` used to call the file valid.
    @Test(arguments: ["config.toml", "./config.toml", "../facet/config.toml",
                      "/tmp/facet/config.toml"])
    func exportPathNamingTheConfigIsAnError(raw: String) {
        let source = "[config]\nexport-path = \"\(raw)\"\n"
        let found = load(source, at: "/tmp/facet/config.toml").diagnostics
        #expect(found.map(\.severity) == [.error])
        #expect(found.first?.message.contains("is config.toml itself") == true, "\(found)")
    }

    @Test func exportPathToAnotherFileIsClean() {
        for raw in ["config.snapshot.toml", "~/facet/snap.toml", ""] {
            let source = "[config]\nexport-path = \"\(raw)\"\nauto-promote = true\n"
            #expect(load(source, at: "/tmp/facet/config.toml")
                .diagnostics.isEmpty, "\(raw)")
        }
    }

    /// The daemon's own load reports it too, through a symlink as well: the
    /// guards compare resolved paths.
    @Test func loadFromDiskReportsAnExportPathLinkedToTheConfig() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("facet-export-self-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("config.toml").path
        try Data("[config]\nexport-path = \"link.toml\"\n".utf8)
            .write(to: URL(fileURLWithPath: path))
        try FileManager.default.createSymbolicLink(
            atPath: dir.appendingPathComponent("link.toml").path,
            withDestinationPath: path)
        #expect(FacetConfig.load(path: path).diagnostics.hasErrors)
    }

    // MARK: - a clean config stays clean

    /// The whole point of the severity split: everything facet ships as an
    /// example must decode with ZERO errors, or `--validate` becomes noise the
    /// user learns to ignore.
    @Test func aValidConfigHasNoDiagnostics() {
        let c = FacetConfig.load(source: """
        [[desktop.1.section]]
        label = "Code"

        [[desktop.1.section]]
        layout = "bsp"

        [desktop.2]
        type = "isolate"
        label = "Web"
        match = 'app=Safari or app~=Chrome'
        layout = "bsp"
        show-non-matching = true

        [[exclude]]
        app = "com.apple.systempreferences"
        action = "float"

        
        """)
        #expect(c.diagnostics.isEmpty, "\(c.diagnostics.map(\.message))")
        #expect(c.isMacDesktopManaged(ordinal: 1))
        #expect(c.isMacDesktopManaged(ordinal: 2))
        #expect(!c.isMacDesktopManaged(ordinal: 3))
    }
}
