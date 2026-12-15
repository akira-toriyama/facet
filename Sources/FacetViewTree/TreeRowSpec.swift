import FacetCore

/// A pure, Sendable render spec for one tree row (badges resolved to NSImage
/// only at the SwiftUI seam — see `TreeListItem`). `buildTreeRows` is the
/// single builder for both render modes.
public struct TreeRowSpec: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case header(sectionType: ProjectedSectionType, subtitle: String?)
        case window(pid: Int)
    }
    public let id: TreeItemID
    public let kind: Kind
    public let primary: String
    public let secondary: String?
    public let badges: [TreeBadge]
    /// Header: this is the ACTIVE workspace — renders accent + semibold
    /// (sill `ListItem.isEmphasized`). The weight is the colour-independent
    /// sign; the title carries no glyph for it (t-67hz ③).
    public var emphasized: Bool = false
    /// Window: hidden (Cmd+H / minimized) — renders faded while keeping
    /// click / hover / selection / drag alive (sill `ListItem.isDimmed`; the
    /// old tree drew the same state at 0.45 ink).
    public var dimmed: Bool = false
}

/// A pure badge spec — the SwiftUI seam maps `kind` to a Phosphor slug + role.
public struct TreeBadge: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case master, float, sticky, hidden, mark, scratchpad, tag, overflow
    }
    public let kind: Kind
    public let text: String
    public init(_ kind: Kind, _ text: String = "") { self.kind = kind; self.text = text }
}

/// The AX-resolved title for a window: the backend's own title wins, and the
/// AX map fills in for the ones it left blank (Chrome / VS Code / Electron and
/// any window whose title lands late).
func resolvedTitle(_ w: Window, _ titles: [WindowID: String]) -> String {
    w.title.isEmpty ? (titles[w.id] ?? "") : w.title
}

/// The fuzzy filter, kept pure (app name + title only — WS/section names are
/// NOT searched). Empty query matches everything.
/// Internal (not private): `TreeViewModel.focusedRowID` walks the same
/// filter + group numbering to scope the focus fill — one predicate, no drift.
/// `titles` is the same AX fallback map the rows render, so a window is
/// findable by the title the user can actually SEE.
func matches(_ query: String, _ w: Window,
             _ titles: [WindowID: String] = [:]) -> Bool {
    query.isEmpty || fuzzyMatch(query, w.appName + " " + resolvedTitle(w, titles))
}

/// Max tag chips shown before collapsing the remainder into a `+N` badge.
private let tagVisibleCap = 3

/// Status badges first (fixed order), then up to `tagVisibleCap` tag chips, then
/// a `+N` overflow badge when tags exceed the cap.
///
/// Badges carry their WORD (t-fp94: the glyph-only sweep dropped the labels,
/// and four near-identical pictograms had to be memorized): `master` / `float`
/// / `sticky` / `hidden`, and the scratchpad shelf spells `scratchpad:NAME` in
/// full so it can't be mistaken for a mark. The old ladder's exclusivity
/// holds: `float` is implied — and therefore suppressed — by master, sticky
/// and scratchpad (sticky ⇒ floating; a settled scratchpad window is
/// force-floating; a master window is never labelled float).
private func windowBadges(_ w: Window) -> [TreeBadge] {
    var out: [TreeBadge] = []
    if w.isMaster { out.append(TreeBadge(.master, "master")) }
    if w.isFloating, !w.isMaster, !w.isSticky, w.scratchpad == nil {
        out.append(TreeBadge(.float, "float"))
    }
    if w.isSticky { out.append(TreeBadge(.sticky, "sticky")) }
    if !w.isOnscreen { out.append(TreeBadge(.hidden, "hidden")) }
    if let m = w.mark { out.append(TreeBadge(.mark, m)) }
    if let s = w.scratchpad { out.append(TreeBadge(.scratchpad, "scratchpad:\(s)")) }
    let shown = w.tags.prefix(tagVisibleCap)
    out.append(contentsOf: shown.map { TreeBadge(.tag, $0) })
    if w.tags.count > tagVisibleCap {
        out.append(TreeBadge(.overflow, "+\(w.tags.count - tagVisibleCap)"))
    }
    return out
}

/// "workspace · 1 (Web)", "matched · 1 (Web)", "holding · 2": the section's
/// KIND, then its §D caption (`sectionDisplayLabel`), which is the address
/// `facet section --focus N` and the `m`-menu header speak. Every kind carries
/// the index: it keeps two unnamed sections apart, and a holding section's
/// label is always empty, so without it the header read a cut-off
/// "holding · " (t-67hz ③). The ACTIVE workspace is the row's emphasis
/// (`TreeRowSpec.emphasized` → sill `ListItem.isEmphasized`: accent ink, one
/// weight up), not a glyph in the title, which sill names as the workaround
/// it replaces (the glyph is the first thing a tail truncation drops).
private func headerPrimary(_ s: ProjectedSection, displayIndex: Int) -> String {
    let kind: String
    switch s.sectionType {
    case .workspace: kind = "workspace"
    case .matched:   kind = "matched"
    case .holding:   kind = "holding"
    }
    return "\(kind) · \(sectionDisplayLabel(index: displayIndex + 1, label: s.label))"
}

/// Flatten `[ProjectedSection]` → ordered `[TreeRowSpec]`. `group` names the
/// row's section, which is how a click resolves back to the section it acted
/// on. A section whose windows all fail the filter is dropped whole (its
/// header does not render); an empty query keeps every section (even one with
/// no windows).
///
/// ⚠️ `group` counts EMITTED sections, so under a non-empty query it is NOT an
/// index into the caller's `sections` — resolve it against
/// `TreeViewModel.renderedSections` (the emitted list), NEVER against an
/// unfiltered `lastSections` (S2: that one-off renamed — and persisted — the
/// wrong workspace). The row menus resolve the emitted ordinal to the
/// section's stable id first and hand the editors (`beginSectionRename` /
/// `beginSectionMatchEdit`) the resolved section, never an ordinal.
///
/// `layoutMode` supplies the layout-engine abbrev shown as a header subtitle,
/// and is consulted for `.workspace` sections only (an isolate desktop's
/// matched / holding headers have no layout, so their subtitle stays `nil` even
/// if the closure returns a value). The default keeps every existing 2-arg call
/// site subtitle-free.
public func buildTreeRows(
    sections: [ProjectedSection], query: String,
    titles: [WindowID: String] = [:],
    layoutMode: (ProjectedSection) -> String? = { _ in nil },
    isActive: (ProjectedSection) -> Bool = { _ in false }
) -> [TreeRowSpec] {
    var rows: [TreeRowSpec] = []
    var group = 0
    for (originalIndex, s) in sections.enumerated() {
        let wins = s.windows.filter { matches(query, $0, titles) }
        if !query.isEmpty && wins.isEmpty { continue }   // zero-match drop
        let subtitle = s.sectionType == .workspace ? layoutMode(s) : nil
        rows.append(TreeRowSpec(
            id: .header(s.id),
            kind: .header(sectionType: s.sectionType, subtitle: subtitle),
            // The CAPTION keeps the ORIGINAL position — the address
            // `--focus index:N` speaks, invariant across a search filter
            // (the old tree's documented contract). `group` stays the
            // EMITTED ordinal (see the ⚠ note above): rows route against
            // `renderedSections`, captions speak the unfiltered order.
            primary: headerPrimary(s, displayIndex: originalIndex),
            secondary: nil, badges: [],
            // Accent + semibold on the ACTIVE workspace header — the old
            // header's accent-bold text, now sill's `isEmphasized`.
            emphasized: isActive(s)))
        for w in wins {
            rows.append(TreeRowSpec(
                id: .window(group: group, w.id),
                kind: .window(pid: w.pid),
                primary: w.appName,
                secondary: resolvedTitle(w, titles).isEmpty
                    ? nil : resolvedTitle(w, titles),
                badges: windowBadges(w),
                // Hidden (Cmd+H / minimized) rows read faded — the old
                // tree's 0.45-ink dim, now sill's standing `isDimmed` veil.
                dimmed: !w.isOnscreen))
        }
        group += 1
    }
    return rows
}
