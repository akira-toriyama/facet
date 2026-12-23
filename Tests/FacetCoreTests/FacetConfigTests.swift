import Testing
import Foundation
import CoreGraphics
@testable import FacetCore

/// What facet makes of the values it decoded. Which value each key decodes to, with
/// its range and its names, is `ConfigFixtureTests`.
struct FacetConfigTests {

    @Test func effectiveThumbnailRefreshInterval() {
        var c = FacetConfig()
        #expect(c.effectiveThumbnailRefreshInterval == 4)
        c.thumbnailRefreshSeconds = 0
        #expect(c.effectiveThumbnailRefreshInterval == nil,
                "0 disables background capture")
    }

    @Test func effectiveWorkspaceListSectionInactiveYieldsDefaults() {
        // No section model on a desktop → defaultWorkspaceCount unnamed slots.
        let c = FacetConfig()
        let list = c.effectiveWorkspaceList(forMacDesktopOrdinal: 1)
        #expect(list.count == FacetConfig.defaultWorkspaceCount)
        #expect(list.allSatisfy { $0.config.name.isEmpty })
        #expect(list.allSatisfy { $0.config.layout == nil })
    }

    @Test func exclusionRulesParsedFromTOML() {
        let rules = FacetConfig.load(source: """
            [[exclude]]
            app = "com.apple.finder"
            action = "float"

            [[exclude]]
            title = "^$"
            max-width = 400
            action = "ignore"

            [[exclude]]
            subrole = "AXDialog"
            """).exclusionRules
        #expect(rules.count == 3)
        #expect(rules[0].matcher.app == "com.apple.finder")
        #expect(rules[0].action == .float)
        #expect(rules[1].matcher.title == "^$")
        #expect(rules[1].matcher.maxWidth == 400)
        #expect(rules[1].action == .ignore)
        // No explicit action → defaults to float.
        #expect(rules[2].matcher.subrole == "AXDialog")
        #expect(rules[2].action == .float)
    }

    @Test func exclusionRuleWithNoMatchKeyDropped() {
        // A `[[exclude]]` with only `action` (no match key) is a
        // mistake and is dropped (it would match nothing anyway).
        let rules = FacetConfig.load(source: """
            [[exclude]]
            action = "ignore"

            [[exclude]]
            app = "x"
            """).exclusionRules
        #expect(rules.count == 1)
        #expect(rules[0].matcher.app == "x")
    }

    @Test func exclusionRulesEmptyWhenAbsent() {
        let c = FacetConfig()
        #expect(c.effectiveExclusionRules.isEmpty)
        #expect(FacetConfig.load(source: """
            [grid]
            cols = 2
            """).exclusionRules.isEmpty)
    }

    // MARK: - Per-mac-desktop sections

    @Test func effectiveWorkspaceListPerOrdinal() {
        // Desktop 1 has a section model (2 workspace sections); desktop 2 has
        // none → its own default slots. The workspace sections carry no label,
        // so their names are EMPTY (unnamed → displayed by 1-based index, §B;
        // the `[desktop.N]` by-name seed was retired).
        var c = FacetConfig()
        c.macDesktopSectionConfigs = [1: [
            DesktopSection(),
            DesktopSection(layout: "bsp"),
        ]]

        // Section-active ordinal → one slot per workspace section.
        let configured = c.effectiveWorkspaceList(forMacDesktopOrdinal: 1)
        #expect(configured.count == 2)
        #expect(configured.map(\.config.layout) == [nil, "bsp"])
        #expect(configured.allSatisfy { $0.config.name.isEmpty })  // unnamed (§B)
        // Unconfigured ordinal → defaultWorkspaceCount unnamed slots.
        let unconfigured = c.effectiveWorkspaceList(forMacDesktopOrdinal: 2)
        #expect(unconfigured.count == FacetConfig.defaultWorkspaceCount)
        #expect(unconfigured.allSatisfy { $0.config.name.isEmpty })
        // nil ordinal → default slots (section model never activates).
        let nilList = c.effectiveWorkspaceList(forMacDesktopOrdinal: nil)
        #expect(nilList.count == FacetConfig.defaultWorkspaceCount)
    }

    @Test func emptyTOMLYieldsAllDefaults() {
        let c = FacetConfig.load(source: "")
        #expect(c.theme == "terminal")
        #expect(c.gridCols == 4)
    }

    @Test func loadFallsBackToDefaultsForMissingConfig() {
        let tmp = NSTemporaryDirectory()
            + "facet-test-\(UUID().uuidString)/missing.toml"
        defer {
            let dir = (tmp as NSString).deletingLastPathComponent
            try? FileManager.default.removeItem(atPath: dir)
        }
        let c = FacetConfig.load(path: tmp)
        #expect(c.theme == "terminal",
                "missing config → default-init'd config")
    }

    @Test func effectiveTreeGeometryNeedsAllFour() {
        var c = FacetConfig()
        #expect(c.effectiveTreeGeometry == nil, "all unset → nil")
        c.treePosX = 10; c.treePosY = 20; c.treeWidth = 300; c.treeHeight = 400
        #expect(c.effectiveTreeGeometry ==
                CGRect(x: 10, y: 20, width: 300, height: 400))
        c.treeHeight = nil
        #expect(c.effectiveTreeGeometry == nil, "one missing → nil")
    }

    @Test func effectiveTreeGeometryRejectsNonPositiveSize() {
        var c = FacetConfig()
        c.treePosX = 0; c.treePosY = 0; c.treeWidth = 0; c.treeHeight = 400
        #expect(c.effectiveTreeGeometry == nil, "width 0 → nil")
        c.treeWidth = 300; c.treeHeight = 0
        #expect(c.effectiveTreeGeometry == nil, "height 0 → nil")
    }

    @Test func theCyclesOfBorderAndThemeAreIndependent() {
        var c = FacetConfig()
        #expect(c.effectiveBorderCycleSeconds == 6)
        #expect(c.effectiveThemeCycleSeconds == 6)
        c.borderColorCycleMs = 120_000
        c.themeColorCycleMs = 1000
        #expect(c.effectiveBorderCycleSeconds == 120)
        #expect(c.effectiveThemeCycleSeconds == 1)
    }

    @Test func perViewThemeInheritsAndOverrides() {
        var c = FacetConfig()
        c.theme = "dracula"
        #expect(c.effectiveTreeTheme == "dracula", "unset → inherit")
        c.gridTheme = ""
        #expect(c.effectiveGridTheme == "dracula", "\"\" → inherit")
        c.railTheme = "github-light"
        #expect(c.effectiveRailTheme == "github-light", "override wins")
    }
}
