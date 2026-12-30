import Testing
import Foundation
@testable import FacetCore
import Toml

/// B4 (t-hdxb): the pure `ConfigSnapshot.render` — surgical session-override →
/// config.toml back-mapping. The riskiest piece: the workspace slot
/// vs `rawOrdinal` (raw array-of-tables position) diverge under header-spelling
/// merge and duplicate-label drop, so these fixtures pin that the RIGHT
/// `[[desktop.N.section]]` element is edited every time. EVERY section is a
/// workspace SPATIAL cell — the snapshot writes workspace `label`/`layout` (by
/// wsSlot); it never writes a section `match`. An isolate desktop's retargeted
/// match (`[desktop.N] match=`, a single std table — not a section) is written
/// via `isolateMatch` (t-sgqk).
struct ConfigSnapshotTests {

    /// Re-parse a rendered snapshot back into origins for value assertions.
    private func origins(_ text: String, ordinal: Int) -> [DesktopSectionOrigin] {
        FacetConfig.load(source: text).macDesktopSectionOrigins[ordinal] ?? []
    }

    /// Round-trip stability: a rendered snapshot re-parses to itself (byte id).
    private func assertStable(_ text: String,
                              sourceLocation: SourceLocation = #_sourceLocation) {
        guard let dom = try? Toml.Annotated(parsing: text) else {
            Issue.record("rendered snapshot does not parse",
                         sourceLocation: sourceLocation)
            return
        }
        #expect(dom.render() == text, "snapshot is round-trip stable",
                sourceLocation: sourceLocation)
    }

    // MARK: - workspace slot ≠ rawOrdinal: duplicate-label drop

    @Test func duplicateLabelDropShiftsRawOrdinal() {
        // Survivors: Web(wsSlot 0, rawOrdinal 0), Code(wsSlot 1,
        // rawOrdinal 2) — the 2nd block (dup "Web") is dropped from the
        // projection but still occupies raw ordinal 1. Editing Code's layout by
        // its wsSlot (1) must land on rawOrdinal 2, NOT the dropped middle.
        let cfg = """
        [[desktop.1.section]]
        label = "Web"
        layout = "a"

        [[desktop.1.section]]
        label = "Web"
        layout = "b"

        [[desktop.1.section]]
        label = "Code"
        layout = "c"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.workspaceLayout = [1: [1: "xcode"]]  // wsSlot 1 = Code (survivor)
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)

        // The THIRD block (Code) must be edited, NOT the second (dup Web).
        #expect(out.contains(#"layout = "xcode""#))
        #expect(out.contains(#"layout = "b""#),
                "the dropped dup-Web block is untouched")
        #expect(!(out.contains(#"layout = "c""#)), "Code's old layout replaced")
        assertStable(out)
    }

    // MARK: - header-spelling variant (desktop.01)

    @Test func zeroPaddedHeaderSpellingResolves() {
        let cfg = """
        [[desktop.01.section]]
        label = "Web"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.workspaceLabel = [1: [0: "Browsers"]]  // Int("01") == ordinal 1
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)

        #expect(out.contains(#"label = "Browsers""#),
                "the desktop.01 spelling is addressed by its own path")
        #expect(!(out.contains(#"label = "Web""#)))
        assertStable(out)
    }

    // MARK: - workspace label override

    @Test func workspaceLabelOverride() {
        let cfg = """
        [[desktop.1.section]]
        label = "Web"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.workspaceLabel = [1: [0: "Browsers"]]        // wsSlot 0 = the Web cell
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)

        #expect(out.contains(#"label = "Browsers""#))
        #expect(!(out.contains(#"label = "Web""#)))
        assertStable(out)
    }

    // MARK: - workspace label + layout: positional wsSlot mapping

    @Test func workspaceLabelAndLayoutPositional() {
        // Every section is a workspace SPATIAL cell now (t-ec9s): the k-th cell
        // ↔ wsSlot k, in declaration order. Slots map positionally.
        let cfg = """
        [[desktop.1.section]]
        label = "One"

        [[desktop.1.section]]
        label = "Two"

        [[desktop.1.section]]
        layout = "bsp"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.workspaceLabel = [1: [0: "First", 1: "Second", 2: "Third"]]
        ov.workspaceLayout = [1: [0: "stack", 1: "float", 2: "grid"]]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)

        let secs = origins(out, ordinal: 1).map(\.section)
        #expect(secs[0].label == "First")
        #expect(secs[0].layout == "stack")
        #expect(secs[1].label == "Second")
        #expect(secs[1].layout == "float")
        #expect(secs[2].label == "Third")
        #expect(secs[2].layout == "grid")
        assertStable(out)
    }

    /// A row the decode drops (here for its label, used twice) between two that stay:
    /// the second workspace is `wsSlot 1`, and its edit must land on the THIRD
    /// element of the array, not on the dropped one.
    @Test func aDroppedRowShiftsNeitherTheSlotNorTheDOMTarget() {
        let cfg = """
        [[desktop.1.section]]
        label = "A"

        [[desktop.1.section]]
        label = "A"
        layout = "stack"

        [[desktop.1.section]]
        label = "B"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.workspaceLabel = [1: [0: "First", 1: "Second"]]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)

        #expect(out == """
        [[desktop.1.section]]
        label = "First"

        [[desktop.1.section]]
        label = "A"
        layout = "stack"

        [[desktop.1.section]]
        label = "Second"
        """)
    }

    @Test func workspaceEmptyNameIsNotWritten() {
        let cfg = """
        [[desktop.1.section]]
        layout = "bsp"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.workspaceLabel = [1: [0: ""]]  // empty name → leave unnamed
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(!(out.contains("label =")),
                "an empty workspace name adds no label line")
        assertStable(out)
    }

    @Test func tagsDefinedUnionsWithExisting() {
        let cfg = """
        [tags]
        defined = ["web", "code"]
        """
        var ov = ConfigSnapshot.Overrides()
        ov.definedTags = ["code", "chat"]  // "code" already present
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)

        let c = FacetConfig.load(source: out)
        #expect(c.effectiveDefinedTags == ["web", "code", "chat"],
                "existing-first union, first-wins dedup")
        assertStable(out)
    }

    @Test func tagsTableCreatedWhenAbsent() {
        let cfg = """
        [theme]
        name = "terminal"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.definedTags = ["web"]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)

        #expect(out.contains("[tags]"), "a [tags] table is created")
        #expect(FacetConfig.load(source: out).effectiveDefinedTags == ["web"])
        #expect(out.contains(#"name = "terminal""#), "theme preserved")
        assertStable(out)
    }

    /// The tag editor's Rename / Delete (t-czh7): the edited vocabulary replaces the
    /// config's list, and the in-use names still join it.
    @Test func anEditedVocabularyReplacesTheExistingOne() {
        let cfg = """
        [tags]
        defined = ["web", "code"]
        """
        let ov = ConfigSnapshot.Overrides(definedTags: ["chat"], tagVocabulary: ["www"])
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(FacetConfig.load(source: out).effectiveDefinedTags == ["www", "chat"])
        assertStable(out)
    }

    /// Deleting the last name is an edit, not "nothing to bake".
    @Test func aVocabularyEmptiedByDeleteIsWritten() {
        let cfg = """
        [tags]
        defined = ["web"]
        """
        let ov = ConfigSnapshot.Overrides(tagVocabulary: [])
        #expect(!ov.isEmpty)
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(FacetConfig.load(source: out).effectiveDefinedTags == [])
        #expect(out.contains("defined = []"))
        assertStable(out)
    }

    @Test func emptyDefinedTagsLeavesTagsUntouched() {
        let cfg = """
        [tags]
        defined = ["web"]
        """
        let out = ConfigSnapshot.render(configText: cfg,
                                        overrides: ConfigSnapshot.Overrides())
        #expect(out == cfg, "no in-use tags → [tags] byte-identical")
    }

    // MARK: - [desktop.N] isolate-desktop LABEL (t-j7ps)
    //
    // The twin of the `match` writer, and the whole point of t-j7ps: `--match`
    // could already retarget an isolate desktop AND persist, while `--rename` was
    // gated in the CLI and dropped on the floor in the GUI (the snapshot writer
    // baked labels by walking authored `[[desktop.N.section]]` rows — and an
    // isolate desktop has NONE). So the desktop's name stayed frozen at "Web"
    // over a set of editors: the label LIED about what the desktop held.

    @Test func isolateLabelWritesOntoItsTable() {
        let cfg = """
        [desktop.2]
        type = "isolate"
        label = "Web"
        match = 'app~=Chrome'
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateLabel = [2: "Editors"]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(out == cfg.replacingOccurrences(of: #"label = "Web""#,
                                                with: #"label = "Editors""#),
                "only the label value token changes")
        assertStable(out)
    }

    /// ⬅ THE trap. A label-only rename must not be classified as "nothing to
    /// bake". Two gates could swallow it — `Overrides.isEmpty` (the caller skips
    /// the disk write entirely) and the writer's own outer `if` — and BOTH used to
    /// ask only about `isolateMatch` / `definedTags` / the workspace maps.
    @Test func aLabelOnlyRenameStillWrites() {
        var ov = ConfigSnapshot.Overrides()
        ov.isolateLabel = [2: "Editors"]
        #expect(!ov.isEmpty, "a label-only edit is NOT 'nothing to bake'")

        let cfg = """
        [desktop.2]
        type = "isolate"
        label = "Web"
        match = 'app~=Chrome'
        """
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(out.contains(#"label = "Editors""#))
        #expect(out.contains("match = 'app~=Chrome'"), "the match is untouched")
    }

    /// A rename and a retarget in the same session both land, on the same table.
    @Test func labelAndMatchBothLandOnTheSameTable() {
        let cfg = """
        [desktop.2]
        type = "isolate"
        label = "Web"
        match = 'app~=Chrome'
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateLabel = [2: "Editors"]
        ov.isolateMatch = [2: "app~=Code"]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(out.contains(#"label = "Editors""#))
        #expect(out.contains(#"match = "app~=Code""#))
        assertStable(out)
    }

    /// Empty = REVERT: the Controller removes the key, and even a stray `""` bakes
    /// nothing (the config label shows through).
    @Test func isolateLabelEmptyIsNothingToBake() {
        let cfg = """
        [desktop.2]
        type = "isolate"
        label = "Web"
        match = 'app~=Chrome'
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateLabel = [2: ""]
        #expect(ov.isEmpty)
        #expect(ConfigSnapshot.render(configText: cfg, overrides: ov) == cfg)
    }

    /// The label write reuses the match writer's two guards verbatim — it shares
    /// the loop, so it cannot drift from them.

    @Test func isolateLabelSkipsNonIsolateOrdinals() {
        // A stale ordinal (the desktop was re-typed between edits) must not
        // conjure a `[desktop.N]` table out of thin air.
        let cfg = """
        [desktop.2]
        type = "workspace"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateLabel = [2: "Editors"]
        #expect(ConfigSnapshot.render(configText: cfg, overrides: ov) == cfg)
    }

    @Test func isolateLabelResolvesZeroPaddedSpelling() {
        // `[desktop.02]` decodes to ordinal 2 but its DOM path is ["desktop","02"];
        // a canonical-spelling write would CREATE a junk `[desktop.2]` table.
        let cfg = """
        [desktop.02]
        type = "isolate"
        label = "Web"
        match = 'app~=Chrome'
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateLabel = [2: "Editors"]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(out.contains(#"label = "Editors""#))
        #expect(!out.contains("[desktop.2]"), "no junk table conjured")
        assertStable(out)
    }

    // MARK: - [desktop.N] isolate-desktop match (t-sgqk)

    @Test func isolateMatchWritesOntoItsTable() {
        // The live-retargeted match lands on the single [desktop.N] table;
        // only the match VALUE token changes — every other byte (comments,
        // the section blocks, quoting of other keys) survives verbatim.
        let cfg = """
        [[desktop.1.section]]
        label = "Main"

        [desktop.2]
        type = "isolate"
        label = "Web"
        match = 'app=Safari or app~=Chrome'
        layout = "bsp"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateMatch = [2: "tag~=web"]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)

        #expect(out == cfg.replacingOccurrences(
            of: "match = 'app=Safari or app~=Chrome'",
            with: #"match = "tag~=web""#),
            "only the match value token changes")
        assertStable(out)
    }

    @Test func isolateMatchAliasRefIsWrittenVerbatim() {
        // t-5312: a `--match "@web"` override snapshots as the REFERENCE, never
        // its expansion — expanding would erase the alias indirection the user
        // asked for (and de-sync from a later `[alias]` edit).
        let cfg = """
        [alias]
        web = 'app~=Chrome or app~=Safari'

        [desktop.2]
        type = "isolate"
        match = 'app=Safari'
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateMatch = [2: "@web"]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(out.contains(#"match = "@web""#), "the reference, verbatim")
        #expect(!out.contains(#"match = "app~=Chrome"#), "never the expansion")
        assertStable(out)
    }

    @Test func isolateMatchEmptyIsNothingToBake() {
        // An empty predicate means "reverted to the config match" — the config
        // text already spells it, so the render is byte-identical. (The
        // Controller removes the key on revert; the empty-string spelling is
        // the defensive twin.) It also counts as nothing-to-bake for isEmpty.
        let cfg = """
        [desktop.2]
        type = "isolate"
        match = 'app=Safari'
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateMatch = [2: ""]
        #expect(ConfigSnapshot.render(configText: cfg, overrides: ov) == cfg)
        #expect(ov.isEmpty, "an empty predicate alone is nothing to bake")
    }

    @Test func isolateMatchSkipsNonIsolateOrdinals() {
        // Ordinal 1 is a workspace desktop (sections-only) and ordinal 3 has
        // no [desktop.N] table at all — a stale session override (the config
        // was re-typed / re-shaped between edits) must neither edit a
        // workspace desktop nor conjure a [desktop.3] table out of thin air.
        let cfg = """
        [[desktop.1.section]]
        label = "Main"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateMatch = [1: "tag~=x", 3: "tag~=y"]
        #expect(ConfigSnapshot.render(configText: cfg, overrides: ov) == cfg)
    }

    @Test func isolateMatchResolvesZeroPaddedSpelling() {
        // `[desktop.02]` decodes to ordinal 2 but its DOM path is
        // ["desktop","02"] — the write must target the LITERAL spelling, or
        // settingValue's create-if-missing would append a junk `[desktop.2]`
        // table (which would then last-wins-shadow the real meta on the next
        // load). Mirrors `zeroPaddedHeaderSpellingResolves` for sections.
        let cfg = """
        [desktop.02]
        type = "isolate"
        match = 'app=Safari'
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateMatch = [2: "tag~=web"]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(out == cfg.replacingOccurrences(
            of: "match = 'app=Safari'", with: #"match = "tag~=web""#),
            "the zero-padded table is edited in place — no new table")
        assertStable(out)
    }

    @Test func isolateMatchAmbiguousSpellingsSkip() {
        // TWO header spellings decoding to the same ordinal (hand-broken
        // config): which table "wins" is last-wins nondeterministic at decode,
        // so the write is ambiguous — skip, byte-identical (the same verdict
        // the section loop's pathSafe guard reaches).
        let cfg = """
        [desktop.2]
        type = "isolate"
        match = 'app=Safari'

        [desktop.02]
        type = "isolate"
        match = 'app=Mail'
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateMatch = [2: "tag~=web"]
        #expect(ConfigSnapshot.render(configText: cfg, overrides: ov) == cfg)
    }

    @Test func isolateDesktopWithoutMatchIsDroppedSoSkipped() {
        // A [desktop.N] isolate table WITHOUT a match is dropped by the decode
        // (match is REQUIRED on an isolate desktop), so `desktopIsolate` is nil and
        // the renderer must not append a match key onto a dropped desktop.
        let cfg = """
        [desktop.2]
        type = "isolate"
        layout = "bsp"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.isolateMatch = [2: "tag~=web"]
        #expect(ConfigSnapshot.render(configText: cfg, overrides: ov) == cfg)
    }

    // MARK: - multi-desktop + everything-else byte identity

    @Test func multipleDesktopsEachApplied() {
        let cfg = """
        [[desktop.1.section]]
        label = "Web"

        [[desktop.2.section]]
        label = "Chat"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.workspaceLabel = [1: [0: "Browsers"], 2: [0: "Slack"]]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)

        #expect(out.contains(#"label = "Browsers""#))
        #expect(out.contains(#"label = "Slack""#))
        assertStable(out)
    }

    // MARK: - other ways to write the same rows

    /// A quoted key is the same path, so both blocks are rows of desktop 1 and each
    /// slot's edit lands on its own block.
    @Test func quotedHeaderSpellingIsTheSameRows() {
        let cfg = """
        [[desktop.1.section]]
        label = "Web"
        layout = "stack"

        [[desktop."1".section]]
        label = "Docs"
        layout = "grid"
        """
        var ov = ConfigSnapshot.Overrides()
        ov.workspaceLayout = [1: [1: "bsp"]]
        let out = ConfigSnapshot.render(configText: cfg, overrides: ov)
        #expect(origins(out, ordinal: 1).map(\.section.layout) == ["stack", "bsp"])
        assertStable(out)
    }

    /// Inline rows and an inline desktop have no header to edit. Writing one beside
    /// them would define the table twice, which is not valid TOML.
    @Test func inlineTablesAreSkippedNotDuplicated() {
        let cfg = """
        [desktop]
        1 = { section = [{ label = "Web" }] }
        2 = { type = "isolate", match = 'app=Safari' }
        """
        var ov = ConfigSnapshot.Overrides()
        ov.workspaceLabel = [1: [0: "Browsers"]]
        ov.isolateMatch = [2: "tag~=web"]
        #expect(ConfigSnapshot.render(configText: cfg, overrides: ov) == cfg)
    }

    @Test func emptyOverridesReturnsInputUnchanged() {
        let cfg = """
        [[desktop.1.section]]
        label = "Web"
        """
        #expect(ConfigSnapshot.Overrides().isEmpty)
        // Even a non-empty-but-irrelevant override leaves an unrelated section be.
        let out = ConfigSnapshot.render(configText: cfg,
                                        overrides: ConfigSnapshot.Overrides())
        #expect(out == cfg)
    }

    /// `isEmpty` uses `allSatisfy { $0.value.isEmpty }`, so an ordinal key that
    /// maps to an EMPTY inner dict is still "empty" — nothing to bake. Regressing
    /// to a bare outer `.isEmpty` would flip these and cause spurious disk writes.
    /// (The existing no-op test only exercises the all-defaults case.)
    @Test func isEmptyIgnoresEmptyInnerDicts() {
        #expect(ConfigSnapshot.Overrides(workspaceLabel: [1: [:]]).isEmpty,
                "outer key present but inner dict empty → still empty")
        #expect(!ConfigSnapshot.Overrides(workspaceLabel: [1: [0: "a"]]).isEmpty,
                "a non-empty inner dict makes it non-empty")
        #expect(ConfigSnapshot.Overrides(workspaceLayout: [1: [:]]).isEmpty,
                "same for workspaceLayout's empty inner dict")
    }

    @Test func unparseableConfigReturnedUnchanged() {
        let cfg = "this is = = not valid TOML ]["
        let out = ConfigSnapshot.render(configText: cfg,
                                        overrides: ConfigSnapshot.Overrides(
                                            definedTags: ["web"]))
        #expect(out == cfg, "fail-soft: emit an unedited copy")
    }
}
