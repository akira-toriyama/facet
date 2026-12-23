import FacetCore

/// Stable identity for one tree row — *logical*, not positional, so a
/// selection, a cursor or a drag survives the reconcile rebuild, also when a
/// section above the row comes or goes (a search filter drops the sections
/// without a match).
///
/// Sections are DISJOINT (t-ec9s: a window lives in exactly one), so a bare
/// `WindowID` would in fact be unique. The section is in the key for what it
/// TELLS you, not to uniquify: it is what the host resolves to route a click —
/// `activateSection` vs `focusFirstWindow`, or inert on an isolate desktop's
/// holding row. So a window that moves to another section gets a new id, and a
/// drag that held the old one ends.
///
/// Never key a row on the section's position: a position names another section
/// as soon as the list changes (t-tsxg, t-65nf, t-dgm2).
public enum TreeItemID: Hashable, Sendable {
    case header(String)                      // ProjectedSection.id
    case window(section: String, WindowID)   // ProjectedSection.id

    /// The `ProjectedSection.id` of the section the row belongs to.
    public var sectionID: String {
        switch self {
        case .header(let sid), .window(let sid, _): return sid
        }
    }
}
