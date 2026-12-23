// Backend-neutral value types shared by the tree, grid and rail: the
// projected section unit every view renders, and the grid + rail's
// landing gates (`OverviewPendingDrop` / `OverviewPendingSwap`).
// AppKit-free (CGRect / CGPoint, never NSRect / NSPoint) so they live in
// FacetCore alongside `cycleSlotIndex` (OverviewGeometry).
//
// The landing gates were a near-identical copy on the old AppKit `GridView`
// and `RailView` (P5b dedup); once grid's dead `releaseRect` was dropped the
// two had no real difference left, so both surfaces use one shared pair. The
// cell / drag value types of those AppKit views went with them (#456 / #457
// left them behind; removed with the AppKit tree, t-67th).

import CoreGraphics
import Foundation

/// Which kind of section a PROJECTED / rendered overview unit is (W2.6 /
/// t-wrd2). Deliberately NOT `DesktopType` ({workspace, isolate}), which types a
/// mac DESKTOP: the rendered side has kinds no config key declares as a `type`.
/// Keeping the two enums separate lets the config enum stay pure while the views
/// pattern-match what is actually on screen.
///
/// Each case answers "what IS this section", at one altitude (t-mqqw). The old
/// three read as type / provenance / leftover — `lens ·` was a DESKTOP type
/// leaking down onto a section, and the isolate desktop's holding bucket was
/// minted as `.unassigned`, which was a straight-up lie: those windows ARE
/// assigned to workspaces, they are held back because they failed the `match`.
///
/// There were FOUR. `.unassigned` — the lost-and-found receptacle — went with the
/// orphan concept (t-6rbc): nothing in facet could put a window in it, so it
/// rendered a section that could only ever be empty. It was not a kind of thing
/// facet had; it was a kind of thing facet *pretended* to have.
public enum ProjectedSectionType: Sendable, Equatable {
    /// The spatial substrate — an authored `[[desktop.N.section]]` cell (or, in
    /// the degrade path, a 1:1 mirror of one facet workspace). Membership is
    /// MANUAL: you put windows here. Every window facet manages is in exactly one
    /// of these (`WindowSlot.workspace: Int` — not Optional, t-6rbc).
    case workspace
    /// An isolate desktop's matched section — the windows its `match` selected,
    /// tiled with its `layout`. Membership is DECLARATIVE: the predicate decides,
    /// you never file a window into it. (Was `.lens`.)
    case matched
    /// An isolate desktop's holding section — the windows that did NOT match, so
    /// they are anchor-parked and shown only when `show-non-matching`. NOT
    /// `parked`: `IsolatePark.parkSet` exempts sticky windows from parking while
    /// this bucket (leftover-by-subtraction) still lists them, so a sticky
    /// non-matching window is HELD but not PARKED. facet already called this
    /// "holding" everywhere except the GUI. (Was `.unassigned`.)
    case holding
}

/// One projected section — the pivot's unified overview unit
/// (`FilterProjection`). A `[[desktop.N.section]]` workspace SPATIAL cell,
/// OR — in the degrade path (no sections
/// configured) — a 1:1 mirror of one facet workspace (by-workspace stays a
/// first-class citizen), OR one of the 1–2 sections a ISOLATE DESKTOP synthesizes
/// from its `match` (`projectIsolateDesktop`). The tree consumes this via
/// `TreeViewModel.apply(sections:…)`; the grid + rail render each section as a
/// cell — but only on a workspace desktop, since an isolate desktop is TREE-ONLY
/// (its membership is dynamic, so there is no fixed picture to thumbnail).
///
/// `sourceWorkspaceIndex` is the **0-based wire index** of the workspace
/// this section maps to (so `--focus` / `--move-to` hit the right WS),
/// mirroring `Workspace.index`. It is `nil` for an isolate desktop's synthesized
/// sections, which span the desktop and have no single source WS.
/// `Sendable`: the consumer produces this on the adapter's `cliQueue` and
/// hands it to `main`, so it crosses threads. All fields are already `Sendable` (`Window` is).
public struct ProjectedSection: Sendable {
    /// Stable, unique identity for view signatures / cell tracking.
    /// Degrade / workspace section: `"ws:<index>"`. An isolate desktop's matched
    /// section: `"section:<declOrder>:<label>"` (`declOrder` is always 0 — it
    /// is the desktop's one match); its holding section: `"holding:1"`.
    public let id: String
    public let label: String
    public let windows: [Window]
    public let sourceWorkspaceIndex: Int?
    /// Which section kind produced this section — `.workspace` for the spatial
    /// substrate (the degrade path + the `[[desktop.N.section]]` cells),
    /// `.matched` / `.holding` for the two sections an ISOLATE DESKTOP
    /// synthesizes from its `match`. Defaulted so
    /// the degrade path + existing 4-arg call sites need no edit.
    public let sectionType: ProjectedSectionType

    public init(id: String, label: String, windows: [Window],
                sourceWorkspaceIndex: Int?,
                sectionType: ProjectedSectionType = .workspace) {
        self.id = id
        self.label = label
        self.windows = windows
        self.sourceWorkspaceIndex = sourceWorkspaceIndex
        self.sectionType = sectionType
    }
}

extension ProjectedSection: Equatable {
    /// `Window` is not `Equatable`; identity is its `id`, so sections compare
    /// by their scalar fields plus the ordered window-id list (which is the
    /// projection's actual contract — which windows land in which section).
    public static func == (a: ProjectedSection, b: ProjectedSection) -> Bool {
        a.id == b.id && a.label == b.label
            && a.sourceWorkspaceIndex == b.sourceWorkspaceIndex
            && a.sectionType == b.sectionType
            && a.windows.map(\.id) == b.windows.map(\.id)
    }
}

/// Is section `id` of `sections` an isolate desktop's HOLDING section (t-63h2)?
///
/// A holding row lists a window the desktop's `match` REJECTED — anchor-parked
/// at the sliver, listed only under `show-non-matching`. It is DISPLAY-ONLY:
/// click / Enter are inert and the row is never a drag source. Focusing a parked
/// window is an invisible no-op, and a drop can't be made to stick (a `match` is
/// app-shaped in general, so there is no tag to derive from the drop). Hover
/// preview, the row's right-click tag menu — adding the matching tag by hand IS
/// the escape hatch — and `facet section --focus` all still address it.
///
/// Pure so the tree's inert guards can be pinned by a test; the tree reads it
/// through `TreeViewModel.isHoldingRow`, the one inert-row predicate. The
/// predicate once shipped BROKEN (t-mqqw) — it asked for `.unassigned`, which
/// an isolate desktop never projects, so it was constant-false — precisely
/// because it lived as an untestable AppKit view method.
public func isHoldingSection(_ sections: [ProjectedSection], id: String) -> Bool {
    sections.first { $0.id == id }?.sectionType == .holding
}

/// Set on a window-move commit; consumed by the next view-model `apply` pass
/// that can confirm the move landed (the dropped id now lives in
/// `dstWS`). Gates the source thumb's reveal on the backend reflecting
/// the move, so a refresh tick racing the round-trip doesn't briefly show
/// a residual thumb in the source cell (an afterimage).
public struct OverviewPendingDrop {
    public let id: WindowID
    public let dstWS: Int
    public let committedAt: Date

    public init(id: WindowID, dstWS: Int, committedAt: Date) {
        self.id = id
        self.dstWS = dstWS
        self.committedAt = committedAt
    }

    /// True once the backend reflects the move: the dropped `id` now
    /// lives in `dstWS`. Shared by the grid + rail landing gates.
    public func landed(in workspaces: [Workspace]) -> Bool {
        workspaces.contains { ws in
            ws.index == dstWS && ws.windows.contains { $0.id == id }
        }
    }
}

/// Workspace-swap analogue of `OverviewPendingDrop`. Holds the expected
/// post-swap window membership so the view-model `apply` can gate the "clear drag
/// + reveal cells" hand-off on the backend actually reporting both halves
/// of the swap.
public struct OverviewPendingSwap {
    public let srcWS: Int
    public let dstWS: Int
    public let srcIDs: [WindowID]       // started in srcWS → should land in dstWS
    public let dstIDs: [WindowID]       // started in dstWS → should land in srcWS
    public let committedAt: Date

    public init(srcWS: Int, dstWS: Int, srcIDs: [WindowID],
                dstIDs: [WindowID], committedAt: Date) {
        self.srcWS = srcWS
        self.dstWS = dstWS
        self.srcIDs = srcIDs
        self.dstIDs = dstIDs
        self.committedAt = committedAt
    }

    /// True once the backend reports both halves of the swap: every
    /// `srcID` now in `dstWS` and every `dstID` now in `srcWS`. Shared by
    /// the grid + rail landing gates.
    public func landed(in workspaces: [Workspace]) -> Bool {
        guard let s = workspaces.first(where: { $0.index == srcWS }),
              let d = workspaces.first(where: { $0.index == dstWS })
        else { return false }
        let srcNow = Set(s.windows.map(\.id))
        let dstNow = Set(d.windows.map(\.id))
        return srcIDs.allSatisfy(dstNow.contains)
            && dstIDs.allSatisfy(srcNow.contains)
    }
}
