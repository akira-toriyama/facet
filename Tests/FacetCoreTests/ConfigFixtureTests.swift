import Foundation
import Testing
@testable import FacetCore

/// What a whole config.toml decodes to, and what the user is told about it. Each
/// file of `Tests/Fixtures/config` has a `.txt` beside it with the answer, and
/// `template.txt` is the answer for the config.toml that facet ships, so a change
/// of the decode shows in the diff of those files, key by key.
///
/// To accept a change, write the answers again and read the diff:
/// `FACET_WRITE_FIXTURES=1 swift test --filter ConfigFixtureTests`.
struct ConfigFixtureTests {

    private static let tests = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // Tests/FacetCoreTests
        .deletingLastPathComponent()   // Tests
    private static let fixtures = tests.appendingPathComponent("Fixtures/config")

    // bite-exempt: pins the decode as it is, for the change of it to be read as a diff
    @Test(arguments: [
        "every-key.toml", "below-range.toml", "above-range.toml", "wrong-type.toml",
        "unknown-names.toml", "spellings.toml", "partial.toml", "blocks.toml",
        "not-toml.broken",
    ])
    func decodesAsWritten(_ name: String) throws {
        let file = Self.fixtures.appendingPathComponent(name)
        try Self.check(file, against: file.deletingPathExtension().lastPathComponent)
    }

    // bite-exempt: as above
    @Test func shippedTemplateDecodesAsWritten() throws {
        let template = Self.tests.deletingLastPathComponent().appendingPathComponent("config.toml")
        try Self.check(template, against: "template")
    }

    private static func check(_ file: URL, against name: String) throws {
        let answer = answer(to: try String(contentsOf: file, encoding: .utf8))
        let expected = fixtures.appendingPathComponent("\(name).txt")
        if ProcessInfo.processInfo.environment["FACET_WRITE_FIXTURES"] != nil {
            try answer.write(to: expected, atomically: true, encoding: .utf8)
        }
        #expect(answer == (try String(contentsOf: expected, encoding: .utf8)))
    }

    /// The reports, then one line for each value that facet runs on. A value stands
    /// under its name in the file, so the answers outlive a rename in the code.
    private static func answer(to source: String) -> String {
        let file = FacetConfig.file(at: "/tmp/facet/config.toml").load(text: source)
        let c = FacetConfig(file, isOnDisk: true)
        let reports = c.diagnostics.map { "\($0.severity.rawValue): \($0.message)" }
        return (reports + [""] + values(c) + [""] + blocks(c)).joined(separator: "\n") + "\n"
    }

    private static func values(_ c: FacetConfig) -> [String] {
        func line(_ key: String, _ value: Any?) -> String {
            "\(key) = \(value.map { "\($0)" } ?? "nil")"
        }
        return [
            line("theme.name", c.theme),
            line("theme.color-cycle-ms is set", c.themeColorCycleMs != nil),
            line("theme.color-cycle-ms in seconds", c.effectiveThemeCycleSeconds),
            line("window.raise-on-open", c.raiseOnOpen),
            line("grid.cols", c.gridCols),
            line("grid.label-position", c.gridLabelPosition),
            line("grid.thumbnail-refresh-seconds", c.effectiveThumbnailRefreshInterval),
            line("grid.theme", c.effectiveGridTheme),
            line("rail.edge", c.railEdge),
            line("rail.cells", c.railCells),
            line("rail.strip", c.railStrip),
            line("rail.theme", c.effectiveRailTheme),
            line("tree.preview-mode", c.treePreviewMode),
            line("tree.theme", c.effectiveTreeTheme),
            line("tree frame", c.effectiveTreeGeometry),
            line("tree.line-pets", c.treeLinePets),
            line("tree.pet-scale", c.treePetScale),
            line("tree.pet-lap-seconds", c.treePetLapSeconds),
            line("layout.default", c.defaultLayout),
            line("layout.inner-gap", c.innerGap),
            line("layout.outer-gap-top", c.effectiveOuterGapTop),
            line("layout.outer-gap-bottom", c.effectiveOuterGapBottom),
            line("layout.outer-gap-left", c.effectiveOuterGapLeft),
            line("layout.outer-gap-right", c.effectiveOuterGapRight),
            line("layout.smart-gaps", c.smartGaps),
            line("animation.enabled", c.animationsEnabled),
            line("animation.duration-ms", c.animationDurationMs),
            line("animation.curve", c.animationCurve),
            line("animation.event-driven", c.effectiveAnimationEventDriven),
            line("border.effect", c.borderEffect),
            line("border.glow", c.borderGlow),
            line("border.width", c.borderWidth),
            line("border.color-cycle-ms is set", c.borderColorCycleMs != nil),
            line("border.color-cycle-ms in seconds", c.effectiveBorderCycleSeconds),
            line("border.min-width", c.borderMinWidth),
            line("border.max-width", c.borderMaxWidth),
            line("config.export-path", c.effectiveExportPath),
            line("config.auto-promote", c.autoPromote),
            line("tags.defined", c.effectiveDefinedTags),
        ]
    }

    private static func blocks(_ c: FacetConfig) -> [String] {
        c.filterAliasConfigs.sorted { $0.key < $1.key }.map { "alias.\($0) = \($1)" }
            + c.exclusionRules.enumerated().map { "exclude \($0): \($1)" }
            + c.rules.enumerated().map { "rule \($0): \($1)" }
            + c.macDesktopMetaConfigs.sorted { $0.key < $1.key }.map { "desktop \($0): \($1)" }
            + c.macDesktopSectionOrigins.sorted { $0.key < $1.key }.flatMap { ordinal, rows in
                rows.map { "desktop \(ordinal) section: \($0)" }
            }
            + ["refused = \(c.isRejected)",
               "managed desktops of 1...13 = "
                   + (1...13).filter { c.isMacDesktopManaged(ordinal: $0) }.map(String.init)
                       .joined(separator: " ")]
    }
}
