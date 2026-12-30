// Session-only display-order override for the pivot's section list.
//
// The tree / grid / rail all render `[[desktop.N.section]]` in
// config-declaration order (= `FilterProjection` output order). A user can
// drag a section to a new slot to REORDER the display; that reorder is
// SESSION-ONLY (the app never writes config.toml) and DISPLAY-ONLY (no
// window moves, no re-binding of a workspace's contents).
//
// CRITICAL — apply to the PROJECTED RESULT, never the input config array.
// `FilterProjection` emits the live workspaces in THEIR order and reads the
// declared `[DesktopSection]` only for a diagnostic, so permuting the INPUT
// would reorder nothing.
// Permuting the OUTPUT (`[ProjectedSection]` / display `[Workspace]`) leaves
// `ws.index`, `sourceWorkspaceIndex`, names and section ids untouched;
// routing still resolves by `sourceWorkspaceIndex`, so windows stay put.
//
// The override is stored as an ordered list of `WorkspaceID`s per mac desktop
// on the Controller — never persisted. Not of section ids: `ws:<index>` is
// another workspace's once one is removed or moved. `apply` is a TOTAL
// stable-partition: workspaces present in the override come first in override
// order, the rest keep their projection order appended after. So a
// stale/partial override (a workspace added or removed mid-session) can never
// drop, duplicate, or invent a section — it degrades gracefully (newcomers land
// at the tail). An isolate desktop's sections have no workspace, and keep their
// order.

import Foundation

public enum SectionOrder {

    /// Reorder `sections` to honour a session-only `orderedIDs` override.
    /// `nil` / empty override → identity.
    public static func apply(_ orderedIDs: [WorkspaceID]?,
                             to sections: [ProjectedSection]) -> [ProjectedSection] {
        ordered(sections, by: orderedIDs, id: \.sourceWorkspaceID)
    }

    /// The same over `[Workspace]`: the overview's input, and the tree's where
    /// no section model is active.
    public static func applyWorkspaces(_ orderedIDs: [WorkspaceID]?,
                                       to workspaces: [Workspace]) -> [Workspace] {
        ordered(workspaces, by: orderedIDs, id: \.id)
    }

    /// The section id of the workspace at `index`. Matches `FilterProjection`'s
    /// `"ws:<index>"` form.
    public static func sectionID(workspaceIndex index: Int) -> String { "ws:\(index)" }

    /// Compute the new full ordered id-list after moving `id` to insertion
    /// BOUNDARY `boundary`, measured in the CURRENT `currentIDs` coordinate
    /// space: `0` = before the first element, `currentIDs.count` = after the
    /// last, `k` = between elements `k-1` and `k`. Removing the moved element
    /// shifts a boundary that sat after it left by one (handled here so call
    /// sites pass the raw drop-band boundary). `id` absent or boundary out of
    /// range → clamped / identity. Pure; the Controller stores the result as
    /// the mac desktop's new override.
    public static func reorder<ID: Equatable>(_ currentIDs: [ID], move id: ID,
                                              toBoundary boundary: Int) -> [ID] {
        guard let from = currentIDs.firstIndex(of: id) else { return currentIDs }
        var ids = currentIDs
        ids.remove(at: from)
        var insert = boundary
        if from < boundary { insert -= 1 }
        insert = max(0, min(insert, ids.count))
        ids.insert(id, at: insert)
        return ids
    }

    /// Translate an insertion boundary measured against a RENDERED id list
    /// (the tree's search filter drops zero-match sections from it) into the
    /// FULL display list `reorder` mutates. Same coordinate convention as
    /// `reorder` on both sides: `0` = before the first, `count` = after the
    /// last. The rendered END gap lands right AFTER the last rendered id —
    /// not past unrelated hidden trailing ids. A rendered id missing from
    /// `all` (a stale mid-refresh drop) clamps to the end. Identity when
    /// nothing is filtered.
    public static func translateBoundary(_ boundary: Int,
                                         rendered: [String],
                                         all: [String]) -> Int {
        if boundary >= 0, boundary < rendered.count,
           let i = all.firstIndex(of: rendered[boundary]) {
            return i
        }
        if boundary >= rendered.count, let last = rendered.last,
           let i = all.firstIndex(of: last) {
            return i + 1
        }
        return boundary <= 0 ? 0 : all.count
    }

    /// Stable-partition: items whose `id` is in `orderedIDs` come first in
    /// override order; the rest keep their input order, appended after.
    /// Total — output is always a permutation of `items` (never drops /
    /// duplicates / invents). Ids are unique, so the rank sort is
    /// deterministic.
    private static func ordered<T>(_ items: [T], by orderedIDs: [WorkspaceID]?,
                                   id: (T) -> WorkspaceID?) -> [T] {
        guard let orderedIDs, !orderedIDs.isEmpty else { return items }
        var rank: [WorkspaceID: Int] = [:]
        for (i, key) in orderedIDs.enumerated() where rank[key] == nil { rank[key] = i }
        func place(_ item: T) -> Int? { id(item).flatMap { rank[$0] } }
        let known = items.filter { place($0) != nil }
            .sorted { place($0)! < place($1)! }
        let unknown = items.filter { place($0) == nil }
        return known + unknown
    }
}
