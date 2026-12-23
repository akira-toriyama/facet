import ConfigSchema
import Foundation
import Testing
@testable import FacetCore

/// What sill reports about a file by facet's `configSpec`: the keys, tables and rows
/// that do not fit it. `ConfigDiagnosticsTests` has what facet says to the user.
struct ConfigValidateTests {

    private func rules(_ source: String) -> [ValidationError.Rule] {
        FacetConfig.file().load(text: source).errors.map(\.rule)
    }

    /// The committed `config.toml` template MUST validate with zero errors —
    /// the safety net proving facet's bespoke `[[exclude]]` / `[[rule]]` /
    /// `[[desktop.N.section]]` blocks don't trip the strict validator.
    @Test func committedTemplateValidatesClean() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Tests/FacetCoreTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // <repo root>
        let url = repoRoot.appendingPathComponent("config.toml")
        let source = try String(contentsOf: url, encoding: .utf8)
        #expect(FacetConfig.file().load(text: source).messages == [])
    }

    /// An empty document (the missing-file case → all defaults) is valid.
    @Test func emptyDocumentIsValid() throws {
        #expect(rules("") == [])
    }

    /// A misspelled table, with and without a key in it.
    @Test(arguments: ["[gird]\ncols = 4\n", "[gird]\n"])
    func unknownTableIsReported(source: String) {
        #expect(rules(source) == [.unknownKey(key: "gird")])
        #expect(FacetConfig.load(source: source).diagnostics
            == [.init(.error, "gird (config.toml:1:1): unknown table 'gird'")])
    }

    @Test func unknownKeyIsReported() throws {
        let found = rules("""
        [grid]
        cols = 4
        bogus-key = 1
        """)
        #expect(found.contains {
            if case .unknownKey(let k) = $0 { return k == "bogus-key" }
            return false
        }, "unknown key should be reported; got \(found)")
    }

    /// `[grid].cols` is an integer; a string is a type mismatch.
    @Test func wrongTypeIsReported() throws {
        let found = rules("""
        [grid]
        cols = "four"
        """)
        #expect(found.contains {
            if case .typeMismatch(let k, _) = $0 { return k == "cols" }
            return false
        }, "type mismatch should be reported; got \(found)")
    }

    // MARK: - Rows and named tables

    @Test func excludeArrayOfTablesUnknownKeyIsReported() throws {
        let found = rules("""
        [[exclude]]
        app = "Safari"
        bogus-key = 1
        """)
        #expect(found.contains {
            if case .unknownKey(let k) = $0 { return k == "bogus-key" }
            return false
        }, "got \(found)")
    }

    @Test func desktopSectionUnknownKeyIsReported() throws {
        let found = rules("""
        [[desktop.1.section]]
        type = "workspace"
        not-a-real-key = 1
        """)
        #expect(found.contains {
            if case .unknownKey(let k) = $0 { return k == "not-a-real-key" }
            return false
        }, "got \(found)")
    }

    /// The keys of `[desktop.N]` and `[[rule]]` mean nothing on a section, which stays a
    /// workspace cell.
    @Test func keysOfOtherTablesAreUnknownOnASection() {
        let source = """
        [[desktop.1.section]]
        label = "Web"
        type = "isolate"
        match = "tag~=web"
        apply = { tags = ["web"] }
        """
        #expect(rules(source) == ["type", "match", "apply"].map { .unknownKey(key: $0) })
        #expect(FacetConfig.load(source: source).macDesktopSectionConfigs[1]
            == [DesktopSection(label: "Web")])
    }

    /// The ordinal key must match `^0*[1-9][0-9]*$` (mirrors the runtime
    /// `Int(mid) >= 1` guard): a non-numeric desktop key is rejected.
    @Test func desktopNonOrdinalKeyIsReported() throws {
        let found = rules("""
        [[desktop.foo.section]]
        type = "workspace"
        """)
        #expect(found.contains {
            if case .unknownKey(let k) = $0 { return k == "foo" }
            return false
        }, "non-ordinal desktop key should be reported; got \(found)")
    }

    /// `[desktop.0]` is out of the ordinal domain (runtime drops `0`) — the
    /// pattern rejects it so the editor can't silently accept a dead key.
    @Test func desktopZeroOrdinalIsReported() throws {
        let found = rules("""
        [[desktop.0.section]]
        type = "workspace"
        """)
        #expect(found.contains {
            if case .unknownKey(let k) = $0 { return k == "0" }
            return false
        }, "`[desktop.0]` should be reported; got \(found)")
    }

    // MARK: - `[desktop.N]` needs `type`

    /// The decoder drops a `[desktop.N]` table without `type`; the schema used to
    /// call the same table valid, so the editor stayed green over it.
    @Test(arguments: ["label = \"Web\"", "match = 'app=Safari'", "layout = \"bsp\"",
                      "show-non-matching = true"])
    func desktopKeyWithoutTypeIsReported(line: String) throws {
        let key = String(line.prefix { $0 != " " })
        for source in ["[desktop.1]\n\(line)\n",
                       "[desktop.1]\n\(line)\n[[desktop.1.section]]\nlabel = \"Code\"\n"] {
            #expect(rules(source).contains(
                .dependency(key: key, needs: "type")), "\(source)")
            #expect(FacetConfig.load(source: source).macDesktopMetaConfigs.isEmpty,
                    "the decoder agrees: \(source)")
        }
    }

    /// A bare `[desktop.1]` is dropped too. Beside section rows only facet can see it.
    @Test func emptyDesktopTableIsReported() {
        #expect(rules("[desktop.1]\n") == [.anyOfRequired(keys: ["type", "section"])])
        let beside = "[desktop.1]\n[[desktop.1.section]]\nlabel = \"Code\"\n"
        #expect(rules(beside) == [])
        #expect(FacetConfig.load(source: beside).diagnostics.map(\.message)
            == ["desktop.1: missing `type` (expected workspace / isolate) — dropping the "
                + "[desktop.1] table"])
    }

    /// Section rows alone imply a workspace desktop, so a plain
    /// `required: ["type"]` would reject a valid config.
    @Test func sectionsOnlyDesktopNeedsNoType() throws {
        let source = "[[desktop.1.section]]\nlabel = \"Code\"\n"
        #expect(rules(source) == [])
        #expect(FacetConfig.load(source: source).diagnostics.isEmpty)
    }

    // MARK: - A1: schema warnings recorded on the LOAD path (data-on-config)
}
