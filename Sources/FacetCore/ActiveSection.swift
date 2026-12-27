/// The active-section concept: the active workspace (the always-present
/// spatial slot). A workspace is the only thing that is ever "active" — the
/// enum stays a single-case value so the `activateSection` throughline keeps one
/// vocabulary.
/// See docs/glossary.md `### active section`.
public enum ActiveSection: Equatable, Sendable {
    /// The active workspace, by **1-based** index — matches
    /// `WorkspaceCatalog.activeIndex` and the user-facing `facet workspace
    /// --focus N` ordinal. The adapter converts to `switchWorkspace`'s
    /// 0-based convention at the seam; the `[Workspace]` snapshot's
    /// `index` is also 0-based, so a `+1` is needed when deriving from it.
    case workspace(Int)
}
