// User-facing config (`~/.config/facet/config.toml`). The app READS only, never
// writes, so the file (or its absence) is the single source of truth. The repo ships
// ``config.toml`` at its root with defaults + comments; the README instructs users to
// ``curl`` it into `~/.config/facet/`.
//
// ONE carve-out (t-hdxb): with ``[config] auto-promote = true`` + ``[config]
// export-path`` set, `bootstrapWithAutoPromote` may, at STARTUP ONLY, overwrite
// config.toml with a strictly newer snapshot (the sole sanctioned write). `load`
// itself stays read-only; the snapshot writer is the pure `ConfigSnapshot`. See
// CLAUDE.md `### 設定`.
//
// A property holds what facet runs on. Its initial value is the default, and
// `configSpec` clamps or ignores what the file says before it gets here, so a typo
// cannot break the UI. An Optional is a key whose absence means something of its own.
// An `effective*` accessor exists only where facet needs another form of the value
// than the file has; read that one where there is one.

import CoreGraphics
import Foundation

/// Runtime descriptor for one facet workspace: a display `name` plus an
/// optional `layout` seed for `facet workspace --layout`. A
/// `[[desktop.N.section]]` spatial cell is named by its
/// optional `label` (§A); an empty label leaves `name == ""` (unnamed —
/// displayed by its 1-based index, §B). `name` is also owned at runtime by
/// `facet workspace --rename`. `layout` comes from the section's `layout`
/// (or the global `[layout] default`).
public struct WorkspaceConfig: Sendable, Equatable {
    public let name: String
    public let layout: String?
    public init(name: String, layout: String? = nil) {
        self.name = name
        self.layout = layout
    }
}

public struct FacetConfig: Sendable {
    // [theme] — the app-default palette. `theme` keys also live in the
    // surface-owning blocks ([tree]/[grid]/[rail], `""` = inherit this
    // one) per the family rule "theme lives with the painted surface".
    /// `random` is a valid name; `paletteFor` picks a concrete theme for it.
    public var theme = "terminal"
    /// Theme color-cycle period (`[theme].color-cycle-ms`). Set, the
    /// animatable themes (rainbow / chomp) rotate their accents over this
    /// period; unset, they are static. Independent of the border cycle. Read
    /// the period through `effectiveThemeCycleSeconds`.
    public var themeColorCycleMs: Int?

    /// Everything the user should be told about the file: what sill's `ConfigFile`
    /// reported, then what only facet can judge. Recorded here, never acted on: the
    /// daemon LOGS every severity and boots regardless; only `config --validate`
    /// turns an `.error` into exit 1. See `ConfigDiagnostic`.
    public internal(set) var diagnostics: [ConfigDiagnostic] = []
    /// Does the config TEXT declare mac-desktop blocks — even ones that failed
    /// to decode? Read by `isMacDesktopManaged`, which must answer "is this user
    /// opt-in?" from the DECLARATION, not from the survivors: a config whose
    /// desktop blocks all got dropped otherwise looked identical to a config
    /// with no desktop blocks at all, and facet would flip from opt-in to
    /// managing EVERY mac desktop (t-r5yz).
    public internal(set) var declaresDesktopBlocks: Bool = false
    /// Why nothing here comes from the file: it exists, but is unreadable or not
    /// TOML. A reload keeps the config in force instead (`Controller.reloadConfig`).
    public internal(set) var refusal: String?
    public var isRejected: Bool { refusal != nil }
    /// Rules and desktops between the decode and the checks that need more than
    /// one table. Empty once `load` returns.
    var staged = StagedConfig()

    // [grid]
    public var gridCols = 4
    public var gridLabelPosition = "up"     // "up" | "down"
    /// Seconds between background thumbnail captures; 0 is off. Read through
    /// `effectiveThumbnailRefreshInterval`.
    public var thumbnailRefreshSeconds = 4
    /// Per-view theme override; `""` inherits `theme`. Read through
    /// `effectiveGridTheme`.
    public var gridTheme = ""

    // [rail]
    /// Which edge the rail docks against. A CLI `--edge` overrides it at show time.
    public var railEdge = RailEdge.bottom
    /// Upper bound on how many strip cells the carousel shows at once. The
    /// actual count auto-fits the strip's thumbnail size (a bigger `railStrip`
    /// shows fewer, larger cells), capped here.
    public var railCells = 7
    /// Maximum strip band size, as a percentage of the SHORT screen edge — the
    /// cap on the thumbnail scale; the hero fills the rest. The strip's
    /// thumbnails grow to fill the run up to this cap; a higher value allows
    /// bigger thumbnails (and, for very few workspaces, a taller strip + smaller
    /// hero). Short-edge-based so the split stays balanced in any orientation.
    public var railStrip = 30
    /// Per-view theme override; `""` inherits `theme`. Read through
    /// `effectiveRailTheme`.
    public var railTheme = ""

    // [tree]
    /// How the tree's hover preview is sized and placed.
    /// `"popover"` — a small thumbnail next to the source row, capped and
    /// flipped to stay on screen.
    /// `"mirror"` — full size at the window's *would-be* on-screen frame (where
    /// it lands after switching to its workspace), computed by the adapter's
    /// `wouldBeFrame`, NOT the 1×41 parked sliver.
    public var treePreviewMode = "popover"
    /// Tree-panel geometry seed. TOP-LEFT screen origin (0,0 = top-left, y
    /// down), points — same as the CLI `--pos-x/...`. All four are needed to
    /// take effect; read `effectiveTreeGeometry`.
    public var treePosX: Int?
    public var treePosY: Int?
    public var treeWidth: Int?
    public var treeHeight: Int?
    /// Per-view theme override; `""` inherits `theme`. Read through
    /// `effectiveTreeTheme`.
    public var treeTheme = ""
    /// Arcade "line-pets" that walk the tree panel's outer border, in author
    /// order — a shared sill decoration, also on halo's ring + wand's cards.
    /// Empty is off.
    public var treeLinePets: [String] = []
    /// Pet size multiplier on the baked-in sprite (chomp ø14 / ghost 14×16 pt
    /// at 1.0). 0.9 is a touch under the row height, so the sprite reads
    /// without swamping the text.
    public var treePetScale: CGFloat = 0.9
    /// Seconds for a pet to circle the panel once — a size-independent tempo,
    /// so the orbit feels equally lively at any panel width.
    public var treePetLapSeconds: CGFloat = 8

    // [layout]
    /// Startup layout mode of every workspace: one of
    /// `LayoutRegistry.allModeNames`. Layout mode is otherwise session-only, so
    /// this is the seed each fresh launch (and each per-mac-desktop catalog)
    /// starts from. `float` tiles nothing until asked.
    public var defaultLayout = StatefulMode.float
    /// Gap between adjacent tiled windows, px. `applyInnerGap` applies it to
    /// every layout's frames; the screen-edge side of an outermost window stays
    /// flush (that distance is the outer gap).
    public var innerGap: CGFloat = 0
    /// Outer gap: inset from the screen edges for the whole tiling area, px.
    /// `outerGap` is the all-edges value; the four per-edge ones override it
    /// where set. Read the `effectiveOuterGap*` accessors.
    public var outerGap: CGFloat = 0
    public var outerGapTop: CGFloat?
    public var outerGapBottom: CGFloat?
    public var outerGapLeft: CGFloat?
    public var outerGapRight: CGFloat?
    /// Drop the outer gap when a workspace holds a single tiled window, so a
    /// lone window goes full-bleed.
    public var smartGaps = false

    // [animation]
    /// Window-move animation (Frame E): geometry transitions slide via per-frame
    /// AX writes instead of jumping. Opt-in.
    public var animationsEnabled = false
    /// Slide duration in ms. Unset, each curve uses its own natural default.
    public var animationDurationMs: Int?
    /// Easing curve: cubic / spring / silky / snappy, or `random` for a new pick
    /// per transition. (Off is `animationsEnabled = false`, not a curve.)
    public var animationCurve = "cubic"
    /// Animate event-driven retiles too (window open / close reflow). Off, the
    /// workspace switch and user-triggered retiles stay animated while
    /// background opens / closes snap. Read `effectiveAnimationEventDriven`.
    public var animationEventDriven = true

    // [border]
    /// Tree-panel border effect, one of sill's `canonicalEffectNames`.
    public var borderEffect = "off"
    /// Neon glow (bloom) on the border effect.
    public var borderGlow = true
    /// Border line width, px.
    public var borderWidth: CGFloat = 1.5
    /// Period of the continuous border animation (lower = faster): the hue
    /// rotation AND the width breathing. Setting it also makes a non-rainbow
    /// effect cycle its colors. Read `effectiveBorderCycleSeconds`.
    public var borderColorCycleMs: Int?
    /// Width breathing: when BOTH are set (max > min), the border width
    /// oscillates min↔max over the cycle (any effect). Unset → the fixed
    /// `borderWidth`.
    public var borderMinWidth: CGFloat?
    public var borderMaxWidth: CGFloat?

    // [config] — config auto-persistence (t-hdxb). Setting `export-path`
    // turns auto-export ON: every session edit (workspace / section rename,
    // isolate match, layout, tag vocabulary) writes the full effective config
    // to that file — surgically, leaving config.toml untouched. `auto-promote`
    // promotes a NEWER snapshot onto config.toml at the next startup — the ONE
    // sanctioned write to the user's config file.
    /// The auto-export snapshot target (MUST be a different file from
    /// config.toml). Read `effectiveExportPath`, then `resolvePath` to
    /// absolutise it against the config directory.
    public var exportPath: String?
    /// Promote a newer snapshot onto config.toml at startup. Opt-in.
    public var autoPromote = false

    // [tags]
    /// The tag vocabulary (names only, no colors) offered in the tag editor
    /// before any live window carries a name. Grown by auto-export as tags are
    /// created. Read `effectiveDefinedTags`.
    public var definedTags: [String] = []

    /// Per-mac-desktop `[[desktop.N.section]]` definitions (the section model).
    /// Outer key is the mac desktop ordinal (Mission Control order,
    /// 1-based); value is that desktop's sections in config-declaration (=
    /// tree display) order. Empty when none configured.
    /// Consumed in production: `FilterProjection` (the single display path for
    /// tree/grid/rail) and `effectiveWorkspaceList` (workspace count + layout).
    /// Shipped #296–#301.
    public var macDesktopSectionConfigs: [Int: [DesktopSection]] = [:]

    /// The same sections with the place each has in the file, for the snapshot
    /// writer. Filled by `load`.
    public internal(set) var macDesktopSectionOrigins: [Int: [DesktopSectionOrigin]] = [:]

    /// Per-mac-desktop `[desktop.N]` typed-table definitions (board abolition,
    /// t-0sbm). Outer key is the mac desktop ordinal (1-based); value is that
    /// desktop's single `DesktopMeta` (`type` + `label`, plus isolate-only `match` /
    /// `layout` / `show-non-matching`). Read through `desktopType` /
    /// `desktopIsolate`. This is the successor to the retired `[[desktop.N.tab]]`
    /// boards — a mac desktop is typed directly rather than grouped.
    public var macDesktopMetaConfigs: [Int: DesktopMeta] = [:]

    /// `[alias]` filter aliases (t-5312) — lowercase kebab name → verbatim
    /// `facet filter` expression, referenced as `@name` anywhere a filter
    /// appears. `load` already dropped invalid
    /// names / empty / unparseable / unresolvable entries LOUD, so every
    /// entry here fully resolves.
    public var filterAliasConfigs: [String: String] = [:]

    /// `[[exclude]]` rules — windows matching one are floated or
    /// ignored instead of tiled (unnamed popups, auxiliary panels).
    /// Read through `effectiveExclusionRules`.
    public var exclusionRules: [ExclusionRule] = []

    /// `[[rule]]` adopt-rules (#282/#286 Phase 3) — a new window matching a
    /// rule's `match` gets the rule's facets set on adoption (the declarative
    /// successor to `[[assign]]`, #191). Global (not per-mac-desktop).
    public var rules: [Rule] = []

    /// `[window] raise-on-open` — how a freshly-opened floating window
    /// (sheet / dialog / palette / `[[exclude]]` `action="float"`) is
    /// surfaced on first sight.
    public var raiseOnOpen = RaiseOnOpen.raise

    public init() {}

    // MARK: - Effective accessors

    /// The configured auto-export snapshot target (`[config] export-path`),
    /// trimmed; `nil` (auto-export OFF) when unset or blank. Returned RAW /
    /// unresolved — callers absolutise it against the config file's own
    /// directory via `resolvePath(_:relativeTo:)` (the sidecar convention),
    /// because a `FacetConfig` value doesn't carry its own source path.
    public var effectiveExportPath: String? {
        guard let raw = exportPath?.trimmingCharacters(in: .whitespaces),
              !raw.isEmpty else { return nil }
        return raw
    }

    /// The tag vocabulary (`[tags] defined`): trimmed, blanks dropped,
    /// de-duplicated in author order. Names only (no colors). Offered as
    /// autocomplete in the tag editor even before any window uses them.
    public var effectiveDefinedTags: [String] {
        var seen: Set<String> = []
        return definedTags
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Expand a `~`-prefixed or relative path against `baseDir`, then
    /// CANONICALIZE it (collapse `.` / `..` / redundant `//`). An already-
    /// absolute path (post tilde-expansion) is canonicalized in place. Used to
    /// resolve `[config] export-path` against the config file's directory, the
    /// same sidecar logic as the `config.schema.json` neighbour. Canonicalising
    /// is what lets the self-write guards (`isSameFile`) catch an `export-path`
    /// like `./config.toml` or `../facet/config.toml` that aliases config.toml —
    /// otherwise a raw-string compare would miss it and facet would write the
    /// snapshot onto config.toml at runtime. Symlinks are NOT resolved here (a
    /// user's chosen export-path may legitimately be a link); `isSameFile`
    /// resolves those for the guard comparison only.
    public static func resolvePath(_ raw: String, relativeTo baseDir: String) -> String {
        let expanded = (raw as NSString).expandingTildeInPath
        let joined = expanded.hasPrefix("/")
            ? expanded
            : (baseDir as NSString).appendingPathComponent(expanded)
        return URL(fileURLWithPath: joined).standardizedFileURL.path
    }

    /// True when two paths refer to the SAME file, comparing symlink-resolved,
    /// standardized forms — so `./config.toml`, `../facet/config.toml`, and a
    /// symlink alias all correctly match config.toml. Used by the snapshot
    /// self-write guards: a snapshot (`export-path`) must never target
    /// config.toml (it would trip the FileWatcher → reload loop and breach
    /// the read-only rule).
    public static func isSameFile(_ a: String, _ b: String) -> Bool {
        func canon(_ p: String) -> String {
            URL(fileURLWithPath: p).resolvingSymlinksInPath().standardizedFileURL.path
        }
        return canon(a) == canon(b)
    }

    /// The theme of each surface: its own key, or the app default for `""`.
    public var effectiveTreeTheme: String { treeTheme.isEmpty ? theme : treeTheme }
    public var effectiveGridTheme: String { gridTheme.isEmpty ? theme : gridTheme }
    public var effectiveRailTheme: String { railTheme.isEmpty ? theme : railTheme }

    /// Interval of the background capture of grid thumbnails; `nil` when it is
    /// off (cells show the icon fallback until on-demand captures land).
    public var effectiveThumbnailRefreshInterval: TimeInterval? {
        thumbnailRefreshSeconds == 0 ? nil : TimeInterval(thumbnailRefreshSeconds)
    }

    /// The tree-panel geometry seed as a CGRect (TOP-LEFT origin: x,y
    /// measured from the screen's top-left, points), or nil unless all
    /// four `[tree]` keys are set and width/height are positive. Seeds the
    /// panel each launch + on reload; runtime drags / CLI geom are
    /// session-only. (CGRect is CoreGraphics — fine in the FacetCore layer.)
    public var effectiveTreeGeometry: CGRect? {
        guard let x = treePosX, let y = treePosY,
              let w = treeWidth, w > 0, let h = treeHeight, h > 0
        else { return nil }
        return CGRect(x: CGFloat(x), y: CGFloat(y),
                      width: CGFloat(w), height: CGFloat(h))
    }

    /// Animate event-driven retiles? Never while animation itself is off: the
    /// sub-key can't turn it on.
    public var effectiveAnimationEventDriven: Bool {
        animationsEnabled && animationEventDriven
    }

    /// Per-edge outer gap, px: inset from that screen edge for the whole tiling
    /// area, applied before any layout runs (it shrinks the rect every layout
    /// tiles into). Edges are in screen orientation; the adapter maps them onto
    /// the tiling rect.
    public var effectiveOuterGapTop: CGFloat { outerGapTop ?? outerGap }
    public var effectiveOuterGapBottom: CGFloat { outerGapBottom ?? outerGap }
    public var effectiveOuterGapLeft: CGFloat { outerGapLeft ?? outerGap }
    public var effectiveOuterGapRight: CGFloat { outerGapRight ?? outerGap }

    /// Seconds per border-animation cycle: the hue rotation and the width breath
    /// share it.
    public var effectiveBorderCycleSeconds: CGFloat { Self.cycleSeconds(borderColorCycleMs) }
    /// Seconds per theme color cycle (⑪).
    public var effectiveThemeCycleSeconds: CGFloat { Self.cycleSeconds(themeColorCycleMs) }

    private static func cycleSeconds(_ ms: Int?) -> CGFloat { CGFloat(ms ?? 6000) / 1000 }

    /// Facet workspace count for a mac desktop without a configured section
    /// model. 5 is the memory-confirmed (`facet-workspace-model` N2) "control
    /// above zero, easy to expand" starting point.
    public static let defaultWorkspaceCount = 5

    /// Workspace list for a given mac-desktop ordinal (1-based, Mission
    /// Control order). When the section model is active there (≥1
    /// `[[desktop.N.section]]` spatial cell), the COUNT and
    /// per-workspace layout seed come from those sections (via
    /// `workspaceSubstrateSections`); a section's name is its `label` if set,
    /// else it stays UNNAMED and is shown by its 1-based index (§B — the
    /// `WorkspaceNaming` emoji pool was retired). Else `defaultWorkspaceCount`
    /// unnamed slots with no layout override. `nil` ordinal (SkyLight
    /// unavailable / single-desktop mode) → default slots.
    public func effectiveWorkspaceList(forMacDesktopOrdinal ordinal: Int?)
        -> [(index: Int, config: WorkspaceConfig)]
    {
        // Section model (authoritative when active): the workspace COUNT and
        // per-workspace layout seed come from the `[[desktop.N.section]]`
        // spatial cells. §A: a non-empty `label` names the workspace FROM CONFIG
        // (the old "always auto-named" rule was reversed). §B: an empty label
        // leaves the workspace UNNAMED (`name == ""`) — displayed by its
        // 1-based index, not an emoji. Runtime `facet workspace --rename`
        // still overrides. `isSectionModelActive` guarantees a non-nil ordinal
        // with ≥1 workspace section, so this list is non-empty.
        // An ISOLATE DESKTOP (`[desktop.N] type=isolate`, board abolition t-0sbm) is
        // FLAT — exactly ONE workspace whose layout is the isolate desktop's. This pins the
        // catalog to N=1 so the active-WS park/tile scope (the `workspace ==
        // activeIndex` filter in applyIsolatePark) IS the whole desktop. Seeded
        // from the `[desktop.N]` table, never from sections (an isolate desktop has
        // none). Checked BEFORE the section/default branches.
        //
        // The workspace is UNNAMED, and deliberately so (t-j7ps). It used to take
        // the desktop's `label` — which made `label` two things at once: a display
        // name AND the value of the `workspace` FIELD that a `match` can compare
        // against. So `facet section --rename` (which writes `[desktop.N] label`)
        // could silently break the desktop's own `match`: rename a desktop whose
        // match said `workspace=Web` and, at the NEXT LAUNCH, it selects nothing
        // and anchor-parks every window. Cause and effect sat on opposite sides of
        // a restart.
        //
        // The name was never load-bearing anyway: an isolate desktop's workspace
        // is UNADDRESSABLE — every workspace verb (`--add` / `--remove` / `--move`
        // / `--rename` / `--focus` / `--layout`) is refused by `IsolateDesktopGate`
        // — because N=1 is an internal invariant that pins the park scope, not a
        // thing the user owns. Naming that invisible cell, and letting a predicate
        // depend on the name, was a display label masquerading as a data field.
        // The label is now exactly what it claims to be.
        if let iso = desktopIsolate(ordinal: ordinal) {
            return [(index: 1, config: WorkspaceConfig(name: "", layout: iso.layout))]
        }
        if isSectionModelActive(ordinal: ordinal), let ordinal {
            let wsSections = workspaceSubstrateSections(forOrdinal: ordinal)
            // §B: a non-empty `label` names the workspace; an empty one stays
            // UNNAMED (`name == ""`) and is displayed by its 1-based index
            // (the view composes it via `sectionDisplayLabel`). No emoji
            // auto-name — so unnamed slots can't collide on a fabricated name
            // (`index(ofName:)` nil-guards "" → they're index-addressed only).
            // The A-2 emoji-dodge is gone with the pool that necessitated it.
            return wsSections.enumerated().map { k, s in
                (index: k + 1, config: WorkspaceConfig(name: s.label, layout: s.layout))
            }
        }
        return (1...Self.defaultWorkspaceCount).map {
            ($0, WorkspaceConfig(name: ""))
        }
    }

    /// Whether facet manages the mac desktop at `ordinal`.
    ///
    /// - With **any** `[[desktop.N.section]]` present, facet is opt-in: it
    ///   manages ONLY the mac desktops that have a section block. A mac
    ///   desktop without one is left untouched — no facet workspaces, no
    ///   window parking, and the panel hides there.
    /// - With **none** present (the shipped default), every mac desktop is
    ///   managed with `defaultWorkspaceCount` unnamed slots.
    /// - `nil` ordinal (SkyLight unavailable / single-desktop mode) is
    ///   always managed.
    ///
    /// The gate is the UNION of the `[[desktop.N.section]]` and `[desktop.N]`
    /// ordinal sets (not substrate presence — an isolate desktop-only config is
    /// deliberately MANAGED-but-model-inactive, see `isSectionModelActive`).
    public func isMacDesktopManaged(ordinal: Int?) -> Bool {
        let sections = macDesktopSectionConfigs
        let metas = macDesktopMetaConfigs
        if sections.isEmpty && metas.isEmpty {
            // Nothing decoded. Two very different reasons — tell them apart by
            // the TEXT, not by the survivors (t-r5yz):
            //   • the user wrote no desktop blocks → the shipped default: manage
            //     every mac desktop.
            //   • the user wrote desktop blocks and every one of them was DROPPED
            //     → they ARE opt-in, and facet must not "recover" by seizing
            //     desktops they never configured. Manage nothing; the load path
            //     already emitted an error diagnostic saying so.
            return !declaresDesktopBlocks
        }
        guard let ordinal else { return true }
        return sections[ordinal] != nil || metas[ordinal] != nil
    }

    /// The declared `type` of the mac desktop at `ordinal` (board abolition,
    /// t-0sbm). Resolution order:
    ///   • an explicit `[desktop.N] type = …` table wins;
    ///   • else `.workspace` if the desktop has `[[desktop.N.section]]` blocks
    ///     (back-compat — a flat-sections config with no `[desktop.N]` table
    ///     reads as a workspace desktop);
    ///   • else `nil` (no typed desktop / unconfigured — a bare default
    ///     desktop).
    public func desktopType(ordinal: Int?) -> DesktopType? {
        guard let ordinal else { return nil }
        if let meta = macDesktopMetaConfigs[ordinal] { return meta.type }
        if macDesktopSectionConfigs[ordinal] != nil { return .workspace }
        return nil
    }

    /// The mac-desktop ordinals whose declared `type` DIFFERS between `self`
    /// and `other` (workspace ⇄ lens, or gaining / losing a typed desktop) —
    /// the change a hot-reload can NOT apply, because the per-mac-desktop
    /// WorkspaceCatalog is seeded once and never re-seeded (session-
    /// authoritative, like the "workspace count needs a restart" rule).
    /// `Controller.reloadConfig` uses this to warn LOUD rather than silently
    /// half-apply a type flip (which would strand windows). Sorted for a
    /// deterministic warning order. t-63h2.
    ///
    /// None after a refused file: it is only ever in force from launch (a reload
    /// refuses one), so facet has managed no mac desktop and seeded no catalog,
    /// and the repaired file applies in full.
    public func desktopTypeFlips(against other: FacetConfig) -> [Int] {
        guard !isRejected else { return [] }
        return Set(macDesktopMetaConfigs.keys)
            .union(macDesktopSectionConfigs.keys)
            .union(other.macDesktopMetaConfigs.keys)
            .union(other.macDesktopSectionConfigs.keys)
            .filter { desktopType(ordinal: $0) != other.desktopType(ordinal: $0) }
            .sorted()
    }

    /// The lens definition for a `type = "isolate"` mac desktop at `ordinal`, else
    /// `nil` (not an isolate desktop). The single always-on lens (`match` + `layout`
    /// + `show-non-matching`) that drives the isolate-desktop park + tile.
    public func desktopIsolate(ordinal: Int?) -> DesktopMeta? {
        guard let ordinal, let meta = macDesktopMetaConfigs[ordinal],
              meta.type == .isolate else { return nil }
        return meta
    }

    /// How the mac desktop at `ordinal` composes its tree. **Ask this, not
    /// `isSectionModelActive`**, whenever the question is "does this desktop
    /// render SECTIONS?" — the one-desktop-one-type model has THREE answers and
    /// `isSectionModelActive` can only express one of them, so every caller
    /// that used it had to hand-write `|| isIsolateDesktop` and some forgot.
    ///
    /// Precedence mirrors `effectiveWorkspaceList` exactly (lens → sections →
    /// degrade), so "how it renders" and "how many workspaces it seeds" can
    /// never disagree.
    public func desktopRenderMode(ordinal: Int?) -> DesktopRenderMode {
        if desktopIsolate(ordinal: ordinal) != nil { return .isolate }
        return isSectionModelActive(ordinal: ordinal) ? .sections : .degrade
    }

    /// Whether the **spatial substrate** is config-driven at `ordinal` — i.e. it
    /// has at least one `[[desktop.N.section]]` workspace cell, which since
    /// t-6rbc is every decoded section (see `workspaceSubstrateSections`). Shares
    /// `workspaceSubstrateSections` with `effectiveWorkspaceList`, so "gate
    /// active" and "seed N workspaces" can never disagree (the SSOT).
    ///
    /// ⚠️ This is NOT "does this desktop render sections?" — a **isolate desktop**
    /// renders sections and is `false` here (its 1–2 sections are synthesized
    /// from `match`, so it authors no spatial cells). Reach for
    /// `desktopRenderMode` unless you specifically mean the authored spatial
    /// substrate — i.e. an operation that needs a real workspace cell to land
    /// on, like the tree's section-to-section DnD.
    ///
    /// `nil` ordinal (SkyLight unavailable / single-desktop) is `false`: the
    /// section model is a per-ordinal opt-in, and an unresolvable ordinal
    /// falls back to the default-slot path.
    public func isSectionModelActive(ordinal: Int?) -> Bool {
        guard let ordinal else { return false }
        return !workspaceSubstrateSections(forOrdinal: ordinal).isEmpty
    }

    /// The sections that form the spatial substrate for `ordinal` — the count +
    /// per-workspace layout seed source: every `[[desktop.N.section]]` cell, in
    /// declaration order. The shared SSOT for `isSectionModelActive` (non-empty?)
    /// and `effectiveWorkspaceList` (the actual list).
    private func workspaceSubstrateSections(forOrdinal ordinal: Int) -> [DesktopSection] {
        macDesktopSectionConfigs[ordinal] ?? []
    }

    /// The `[[exclude]]` rules as the set that answers for a window.
    public var effectiveExclusionRules: ExclusionRules {
        ExclusionRules(exclusionRules)
    }

    /// The section list that drives the overview projection for `ordinal` —
    /// the `[[desktop.N.section]]` declarations. `nil` ordinal (SkyLight
    /// unavailable / single-desktop) → empty, like the other reads keyed off
    /// the ordinal. Pure / read-only.
    public func desktopSections(forMacDesktopOrdinal ordinal: Int?)
        -> [DesktopSection]
    {
        guard let ordinal else { return [] }
        return macDesktopSectionConfigs[ordinal] ?? []
    }

    /// Fatal config errors that should refuse startup (Fail Fast /
    /// Rule of Repair — never silently fall back). Empty = OK to start.
    /// The app entry prints these to stderr and `exit 2`.
    ///
    /// No fatal checks remain (the legacy tag-mode startup checks were
    /// removed in EX-4); kept as a stable seam so the entry point's
    /// `exit 2` path survives a future Fail-Fast addition.
    public func fatalConfigErrors() -> [String] {
        []
    }
}
