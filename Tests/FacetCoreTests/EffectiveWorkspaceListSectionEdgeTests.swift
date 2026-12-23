import Testing
@testable import FacetCore

/// `FacetConfig.effectiveWorkspaceList` — the SECTION-INACTIVE edges
/// complementing `EffectiveWorkspaceListNamingTests` (section-active naming). The
/// section model engages ONLY when a desktop carries ≥1 section
/// (`isSectionModelActive`); an entry with an empty array must DEGRADE to the
/// default unnamed slots. That is the load-bearing "entry present, model still
/// off" branch.
/// (The retired section-lens edge — lens-only sections degrading — is gone: every
/// `[[desktop.N.section]]` is now a workspace cell, t-ec9s.)
/// Pure; CI-only (CLT can't run `swift test`).
struct EffectiveWorkspaceListSectionEdgeTests {

    // MARK: - sections present, but no workspace cell → legacy default

    @Test func emptySectionArrayDegradesToDefault() {
        var c = FacetConfig()
        c.macDesktopSectionConfigs = [1: []]
        let list = c.effectiveWorkspaceList(forMacDesktopOrdinal: 1)
        #expect(list.count == FacetConfig.defaultWorkspaceCount)
        #expect(list.allSatisfy { $0.config.name.isEmpty })
    }

    // MARK: - nil ordinal never activates the section model

    @Test func nilOrdinalIgnoresSectionsAndUsesDefault() {
        var c = FacetConfig()
        c.macDesktopSectionConfigs = [1: [DesktopSection()]]
        // The section model is a per-ordinal opt-in; an unresolvable ordinal
        // falls back to default slots.
        let list = c.effectiveWorkspaceList(forMacDesktopOrdinal: nil)
        #expect(list.count == FacetConfig.defaultWorkspaceCount)
        #expect(list.allSatisfy { $0.config.name.isEmpty })
    }
}
