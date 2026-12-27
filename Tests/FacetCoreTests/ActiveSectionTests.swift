import Testing
@testable import FacetCore

/// Pure tests for the `ActiveSection` concept: a workspace is the only thing ever
/// active — the enum is a single-case value.
struct ActiveSectionTests {
    @Test func workspaceEquality() {
        #expect(ActiveSection.workspace(3) == ActiveSection.workspace(3))
        #expect(ActiveSection.workspace(2) != ActiveSection.workspace(3))
    }
}
