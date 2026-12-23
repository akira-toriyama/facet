// `[desktop.N]` — the typed mac-desktop table (board abolition, t-0sbm). Each
// mac desktop is EITHER a `workspace` desktop (its `[[desktop.N.section]]`
// sections tile as usual, shown in tree/grid/rail) OR an `isolate` desktop (a single
// ALWAYS-ON `match` + `layout`, tree-only: the matched windows tile, the rest
// anchor-park). One ordinal = one desktop = one `type`. This replaces the
// browser-tab `[[desktop.N.tab]]` board grouping (which grouped BOTH kinds inside
// one desktop and was retired as one concept too many).
//
// `[desktop.N]` is a SINGLE table (not a `[[…]]` array — one ordinal is one
// desktop), decoded through `DesktopRow` (FacetConfig+Rows.swift) into
// `FacetConfig.macDesktopMetaConfigs` and read via `desktopType` /
// `desktopIsolate` (the isolate desktop's runtime is `applyIsolatePark` +
// `FilterProjection.projectIsolateDesktop`).

import Foundation

/// One `[desktop.N]` typed-desktop table. `match` / `layout` / `showNonMatching`
/// are meaningful only on an `isolate` desktop (a `workspace` desktop keeps its layout
/// on its `[[desktop.N.section]]` rows).
public struct DesktopMeta: Sendable, Equatable {
    /// The desktop kind — `workspace` or `isolate`.
    public let type: DesktopType
    /// Display name for this mac desktop (`""` when unset).
    public let label: String
    /// isolate desktop only — the `facet filter` WHERE-clause selecting the tiled set.
    /// `""` for a workspace desktop.
    public let match: String
    /// isolate desktop only — layout-engine name for the matched windows (`nil` = default).
    public let layout: String?
    /// isolate desktop only — also surface the non-matching windows as a 2nd tree
    /// section (the HOLDING section — anchor-parked, but still IN their
    /// workspaces; it is not the retired lost-and-found receptacle). Default
    /// `false` → tree shows only the matched section.
    public let showNonMatching: Bool

    public init(type: DesktopType, label: String = "", match: String = "",
                layout: String? = nil, showNonMatching: Bool = false) {
        self.type = type
        self.label = label
        self.match = match
        self.layout = layout
        self.showNonMatching = showNonMatching
    }
}
