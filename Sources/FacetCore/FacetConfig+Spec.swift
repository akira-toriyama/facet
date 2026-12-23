// FacetConfig+Spec — the ONE declarative description of facet's
// `config.toml` surface. sill's `ConfigSchema.Spec` turns it into ALL THREE:
//
//   • the decode (`FacetConfig.load` → `configSpec.decode`)
//   • the JSON Schema (`facet config --emit-schema`) taplo uses for editor
//     completion + validation
//   • runtime validation (`facet config --validate` → `configSpec.validate`)
//
// so a key can never be in the parser but missing from the schema (or
// vice-versa).
//
// Enum DOMAINS come from the single sources of truth: sill's
// `canonical*Names` (theme / effect / pet) and facet's own enums
// (`RailEdge`, `RaiseOnOpen`). Numeric `min`/`max` mirror the clamps in
// the `effective*` accessors (advisory in the editor; the app still
// clamps at runtime so a typo can't break the layout).
//
// A row or a named table that lacks a required key or breaks one of its
// table's `rules` is dropped by the decode without a word, because
// `validate` reports it. `finish` (FacetConfig+Rows.swift) sees only what is left.

import CoreGraphics
import ConfigSchema
import Foundation
import Palette
import Toml

// Per-view theme keys (`[tree]/[grid]/[rail].theme`) accept any catalog
// theme OR `""` (= inherit `[theme].name`). Including `""` in the enum
// keeps taplo from flagging the common inherit sentinel.
private let perViewThemeDomain = canonicalThemeNames + [""]

// One `[[desktop.N.section]]` row: a workspace SPATIAL cell. A stray `type` /
// `match` / `apply` (the retired section-lens, t-ec9s) is an unknown key.
// `unassigned` (t-6rbc) is too, and `SectionRow.finish` says what becomes of the
// row.
private var sectionTable: ConfigSchema.Table<SectionRow> {
    .init(
        doc: "One workspace spatial cell.",
        fields: [
            .string("label", \.label, doc: "Display name; unset shows the section's 1-based index."),
            .string("layout", \.layout, doc: "Layout-engine name for this workspace cell."),
        ])
}

// What `[desktop.N]` and its `[[desktop.N.section]]` rows build together
// (t-0sbm). `type` is not simply `required()`: section rows alone are a valid
// workspace desktop. So each key of the table needs `type`, and a desktop with
// neither is an error. A bare `[desktop.N]` header beside section rows is the
// same data as the rows alone, so only `load` can report that one.
private var desktopTable: ConfigSchema.Table<DesktopRow> {
    let settings: [ConfigSchema.Field<DesktopRow>] = [
        .string("label", \.label, doc: "Display name for this mac desktop."),
        .string("match", \.match, doc: "isolate desktop only — a facet-filter WHERE-clause selecting the tiled windows. Everything it does not select is anchor-parked off-screen."),
        .string("layout", \.layout, doc: "isolate desktop only — layout-engine name for the matched windows."),
        .bool("show-non-matching", \.showNonMatching, doc: "isolate desktop only — also show the parked non-matching windows as a second tree section (the `holding` section). They are parked either way; this only decides whether the tree lists them."),
    ]
    return ConfigSchema.Table(
        doc: "One mac desktop (N = Mission Control ordinal): its `type`/`label`, plus its display sections.",
        rules: [.anyOfRequired(["type", "section"])]
            + settings.map { .dependency(key: $0.key, needs: "type") },
        fields: [
            .enumeration("type", \.type, doc: "REQUIRED on a `[desktop.N]` table. workspace = spatial sections you file windows into (tree/grid/rail); isolate = membership comes from `match`: facet tiles the matched windows with `layout` and ANCHOR-PARKS the rest, for as long as you are on that desktop (tree only)."),
        ] + settings + [
            .rejected("tab", "boards were retired (t-0sbm) and this block is IGNORED. "
                + "Type the desktop with [desktop.N], or give it [[desktop.N.section]] rows"),
        ],
        sections: [
            .rows("section", \.sections, seed: SectionRow(), row: sectionTable) { row, entry in
                row.finish(&entry)
            },
        ])
}

public extension FacetConfig {

    /// The single declarative spec. Drives `load`,
    /// `config --emit-schema`, and `config --validate`. Sections mirror the
    /// `[blocks]` in `config.toml`.
    /// Computed (not a stored `let`) so it needn't be `Sendable` — the
    /// `apply` closures capture keypaths; rebuilding ~80 small fields on
    /// the rare config (re)load is free.
    static var configSpec: ConfigSchema.Spec<FacetConfig> {
        ConfigSchema.Spec<FacetConfig>(
        title: "facet config.toml",
        sections: [
            .init("theme", doc: "App-default palette.", fields: [
                .str("name", \.theme, enum: canonicalThemeNames, default: "terminal",
                     doc: "Theme name (sill catalog); `random` picks one per launch."),
                .int("color-cycle-ms", \.themeColorCycleMs, min: 1000, max: 120000,
                     doc: "Accent-rotation period for animated themes (ms). Unset = static."),
            ]),

            .init("window", fields: [
                .str("raise-on-open", \.raiseOnOpen,
                     enum: RaiseOnOpen.allCases.map(\.rawValue),
                     enumDocs: [  // index-aligned to RaiseOnOpen.allCases (raise/activate/off)
                        "Lift the float to the front of its own app, without stealing focus (default).",
                        "Bring the owning app frontmost on every fresh float (steals focus each time).",
                        "Do nothing — leave the float where the app placed it.",
                     ],
                     default: "raise",
                     doc: "How a freshly-opened floating window is surfaced."),
            ]),

            .init("grid", fields: [
                .int("cols", \.gridCols, min: 1, max: 12, default: 4),
                .str("label-position", \.gridLabelPosition, enum: ["up", "down"],
                     default: "up"),
                .int("thumbnail-refresh-seconds", \.thumbnailRefreshSeconds,
                     min: 0, max: 60, default: 4,
                     doc: "Background thumbnail capture interval; 0 disables."),
                .str("theme", \.gridTheme, enum: perViewThemeDomain, default: "",
                     doc: "Per-view theme; `\"\"` inherits `[theme].name`."),
            ]),

            .init("rail", fields: [
                .str("edge", \.railEdge, enum: RailEdge.allCases.map(\.rawValue),
                     enumDocs: [  // index-aligned to RailEdge.allCases (top/bottom/left/right)
                        "Dock the rail against the top edge (horizontal strip).",
                        "Dock against the bottom edge (horizontal strip; default).",
                        "Dock against the left edge (vertical strip).",
                        "Dock against the right edge (vertical strip).",
                     ],
                     default: "bottom", doc: "Screen edge the rail docks against."),
                .int("cells", \.railCells, min: 1, max: 20, default: 7,
                     doc: "Max strip cells shown at once."),
                .int("strip", \.railStrip, min: 8, max: 50, default: 30,
                     doc: "Strip band size, % of the short screen edge."),
                .str("theme", \.railTheme, enum: perViewThemeDomain, default: "",
                     doc: "Per-view theme; `\"\"` inherits `[theme].name`."),
            ]),

            .init("tree", fields: [
                .str("preview-mode", \.treePreviewMode, enum: ["popover", "mirror"],
                     enumDocs: [
                        "Show the preview next to the source row (default).",
                        "Show the preview at the window's own on-screen frame.",
                     ],
                     default: "popover", doc: "How the hover preview is sized/placed."),
                .str("theme", \.treeTheme, enum: perViewThemeDomain, default: "",
                     doc: "Per-view theme; `\"\"` inherits `[theme].name`."),
                .int("pos-x", \.treePosX, doc: "Panel seed X (top-left origin, px). All four needed."),
                .int("pos-y", \.treePosY, doc: "Panel seed Y (top-left origin, px)."),
                .int("width", \.treeWidth, doc: "Panel seed width (px)."),
                .int("height", \.treeHeight, doc: "Panel seed height (px)."),
                .strArray("line-pets", \.treeLinePets, item: canonicalLinePetNames,
                          doc: "Arcade pets walking the panel border; `[]` = off."),
                .dbl("pet-scale", \.treePetScale, min: 0.1, default: 0.9,
                     doc: "Pet size multiplier."),
                .dbl("pet-lap-seconds", \.treePetLapSeconds, min: 0.5, default: 8,
                     doc: "Seconds for a pet to circle a row once."),
            ]),

            .init("layout", fields: [
                // No enum: registered layout-engine names are dynamic, so a
                // strict enum would false-flag a valid engine.
                .str("default", \.defaultLayout, default: "float",
                     doc: "Startup layout: float | bsp | stack | a registered engine."),
                .cgInt("inner-gap", \.innerGap, min: 0, max: 1000, default: 0,
                       doc: "Gap between adjacent tiled windows (px)."),
                .cgInt("outer-gap", \.outerGap, min: 0, max: 1000, default: 0,
                       doc: "Inset from screen edges (px); per-edge keys override."),
                .cgInt("outer-gap-top", \.outerGapTop, min: 0, max: 1000),
                .cgInt("outer-gap-bottom", \.outerGapBottom, min: 0, max: 1000),
                .cgInt("outer-gap-left", \.outerGapLeft, min: 0, max: 1000),
                .cgInt("outer-gap-right", \.outerGapRight, min: 0, max: 1000),
                .bool("smart-gaps", \.smartGaps, default: false,
                      doc: "Drop the outer gap for a lone tiled window."),
            ]),

            .init("animation", fields: [
                .bool("enabled", \.animationsEnabled, default: false,
                      doc: "Animate window-geometry transitions (opt-in)."),
                .int("duration-ms", \.animationDurationMs, min: 80, max: 800,
                     doc: "Slide duration (ms). Unset = per-curve default."),
                .str("curve", \.animationCurve,
                     enum: ["cubic", "spring", "silky", "snappy", "random"],
                     default: "cubic", doc: "Easing curve."),
                .bool("event-driven", \.animationEventDriven, default: true,
                      doc: "Also animate window open/close reflow."),
            ]),

            .init("border", doc: "Tree-panel border effect.", fields: [
                .str("effect", \.borderEffect, enum: canonicalEffectNames, default: "off"),
                .bool("glow", \.borderGlow, default: true, doc: "Neon bloom under the stroke."),
                .cgDbl("width", \.borderWidth, min: 0.5, max: 30, default: 1.5),
                .int("color-cycle-ms", \.borderColorCycleMs, min: 1000, max: 120000,
                     doc: "Border animation period (ms)."),
                .cgDbl("min-width", \.borderMinWidth, min: 0.5, max: 30,
                     doc: "Width-breathing floor (set with max-width)."),
                .cgDbl("max-width", \.borderMaxWidth, min: 0.5, max: 30,
                     doc: "Width-breathing ceil."),
            ]),

            .init("config", doc: "Config auto-persistence (session edits → "
                + "config.toml, no UI). See CLAUDE.md `### 設定`.",
                  fields: [
                .str("export-path", \.exportPath,
                     doc: "Auto-export snapshot target. Set = ON: every session "
                        + "edit (rename / isolate match / layout / tag vocab) writes "
                        + "the full effective config here, surgically — config.toml "
                        + "is left untouched. MUST be a different file from "
                        + "config.toml. `~` and config-dir-relative paths resolve."),
                .bool("auto-promote", \.autoPromote, default: false,
                      doc: "Promote a NEWER snapshot onto config.toml at startup "
                         + "(overwrite + load) — the one sanctioned write to your "
                         + "config file. A hand-edit between sessions still wins "
                         + "(mtime guard). Off by default."),
            ]),

            .init("tags", doc: "Tag vocabulary (names only — colors are runtime).",
                  fields: [
                .strArray("defined", \.definedTags,
                          doc: "Tag names offered in the tag editor before any "
                             + "window uses them (`[]` = none). Grown by "
                             + "auto-export as you create tags."),
            ]),

            .map("alias", \.filterAliasConfigs, keyPattern: filterAliasNamePattern,
                  doc: "Filter aliases: NAME = 'facet filter expression' "
                     + "(e.g. web = 'app~=Chrome or app~=Safari'). Reference "
                     + "as `@NAME` anywhere a filter appears — [desktop.N] "
                     + "match, [[rule]] match, `facet section --match`, "
                     + "`facet query --filter`. Names are kebab-case "
                     + "([a-z][a-z0-9-]*); references are case-insensitive; "
                     + "aliases may reference other aliases (cycles are "
                     + "rejected loudly). An isolate desktop whose match is a "
                     + "single alias reference and whose label is omitted "
                     + "takes the alias name as its display name.",
                  entry: .string("<name>", \.self), finish: finishAlias),

            .rows("exclude", \.exclusionRules, seed: ExcludeRow(),
                  doc: "Windows matching a rule are floated/ignored, not tiled.",
                  row: .init(
                    // Without one of these a rule matches nothing.
                    rules: [.anyOfRequired(["app", "title", "role", "subrole",
                                            "max-width", "max-height"])],
                    fields: [
                        .string("app", \.app, doc: "App-name regex (substring unless anchored)."),
                        .string("title", \.title, doc: "Title regex."),
                        .string("role", \.role, doc: "AX role (exact)."),
                        .string("subrole", \.subrole, doc: "AX subrole (exact)."),
                        .int("max-width", \.maxWidth),
                        .int("max-height", \.maxHeight),
                        .enumeration("action", \.action,
                                     enumDocs: [  // index-aligned to ExclusionAction.allCases (float/ignore/manage)
                                        "Float it: still tracked + shown in the tree, just not tiled (default).",
                                        "Drop it entirely: never enters a workspace, never shown.",
                                        "Force-tile it even though the allowlist would otherwise float/ignore it.",
                                     ],
                                     default: .float),
                    ])) { row, _ in row.rule },

            .rows("rule", \.staged.rules, seed: RuleRow(),
                  doc: "Adopt-rules (#282 Phase 3): a NEW window matching "
                     + "`match` (a facet filter WHERE-clause) gets these facets "
                     + "set on creation — the declarative successor to the "
                     + "retired `[[assign]]`. The keys after `match` are the "
                     + "section `apply` vocabulary, flat here.",
                  row: .init(
                    rules: [.anyOfRequired(["workspace", "tags", "floating",
                                            "sticky", "master"])],
                    fields: [
                        .string("match", \.match, default: "",
                                doc: "facet filter WHERE-clause selecting the windows "
                                   + "to adopt (e.g. `app=Safari and not floating`).")
                            .required(),
                        // `ApplyOp.list` reads the rest off the row.
                        .schemaOnly("workspace",
                                    doc: "Move a matched window to this named workspace."),
                        .schemaOnly("tags", .stringArray(item: nil),
                                    doc: "Tags to add to a matched window."),
                        .schemaOnly("floating", .scalar(.boolean),
                                    doc: "Force a matched window floating (or tiled = false)."),
                        .schemaOnly("sticky", .scalar(.boolean),
                                    doc: "Pin a matched window across mac-desktop / workspace switches."),
                        .schemaOnly("master", .scalar(.boolean),
                                    doc: "Make a matched window the layout master."),
                    ])) { row, entry in row.finish(&entry) },

            // Stored under the name as written: `[desktop.1]` and `[desktop.01]` are
            // one mac desktop, and `resolveDesktops` merges them. The pattern
            // accepts `1` / `01` / `10` and refuses `0` / `foo`.
            .tables("desktop", \.staged.desktops, seed: DesktopRow(),
                  keyPattern: "^0*[1-9][0-9]*$",
                  doc: "`[desktop.N]` configures one mac desktop (N = Mission "
                     + "Control ordinal) — a SINGLE TYPED table: `type` "
                     + "(workspace / isolate) is REQUIRED on it, and a table "
                     + "without one is dropped. A desktop with only "
                     + "`[[desktop.N.section]]` rows needs no table: it is a "
                     + "workspace desktop. A `workspace` "
                     + "desktop carries ordered `[[desktop.N.section]]` rows; "
                     + "array order = tree display order. Each row is a "
                     + "workspace SPATIAL cell `{ label, layout }` — an optional "
                     + "`label` names it, else it shows its 1-based index; "
                     + "membership changes via DnD / `facet window --move-to N` "
                     + "(sections have NO `type` / `match` / `apply` — a stray "
                     + "one fails --validate). EVERY row is a workspace cell — "
                     + "the `unassigned = true` lost-and-found MARKER was retired "
                     + "(t-6rbc: nothing could put a window in it, so it could "
                     + "only ever be an empty section). An `isolate` desktop writes "
                     + "`match` (REQUIRED — a facet-filter WHERE-clause) plus "
                     + "`layout` / `show-non-matching` / `label` directly on the "
                     + "`[desktop.N]` table and declares NO sections: while that "
                     + "mac desktop is active facet ALWAYS tiles the matched "
                     + "windows with `layout` and anchor-parks the rest. An isolate "
                     + "desktop is TREE-ONLY (`view --open grid` / `view --open rail` "
                     + "loud-reject there). Any `[desktop.N]` or "
                     + "`[[desktop.N.section]]` block makes facet opt-in — it "
                     + "then manages ONLY the configured mac desktops.",
                  table: desktopTable) { row, entry in row.finish(&entry) },
        ]
        )
    }

    // MARK: - JSON Schema (taplo) — emitted from the SAME `configSpec`

    /// The `config.toml` JSON Schema (Draft-07). Drives `facet config
    /// --emit-schema` and the sidecar install — generated from the one
    /// `configSpec`, so it can never drift from the decode.
    static var jsonSchema: String { configSpec.jsonSchema() }

    /// Where the schema sidecar lives — next to the user config, so a
    /// `#:schema ./config.schema.json` directive resolves on the user's
    /// machine (taplo reads it relative to the .toml's own directory).
    static var schemaPath: String {
        (defaultPath as NSString).deletingLastPathComponent
            + "/config.schema.json"
    }

    /// Write the schema next to the user config. IDEMPOTENT (writes only
    /// when the content differs) so it never churns the file or trips the
    /// watcher (which watches `config.toml`, not this sibling). Creates
    /// `~/.config/facet/` if absent. Best-effort: a failure is non-fatal
    /// (completion just won't resolve), so the daemon never fails to
    /// start over it. Returns true if it actually wrote.
    @discardableResult
    static func installSchema() -> Bool {
        let path = schemaPath
        let dir = (path as NSString).deletingLastPathComponent
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let want = jsonSchema
        if let current = try? String(contentsOfFile: path, encoding: .utf8),
           current == want {
            return false
        }
        return (try? want.write(toFile: path, atomically: true, encoding: .utf8)) != nil
    }
}

// MARK: - Field builders (keypath + Toml accessor → declarative field)
//
// Unlike sill's builders they store the number the file holds, unclamped, and
// show a default for an Optional property: the `effective*` accessors clamp and
// default. The bounds are `Int` where sill's are, or a call without `default:`
// would pick sill's builder.

private extension ConfigSchema.Field where Root == FacetConfig {
    static func str(_ key: String, _ kp: WritableKeyPath<FacetConfig, String?>,
                    enum domain: [String]? = nil, enumDocs: [String?]? = nil,
                    default def: String? = nil, doc: String? = nil) -> Self {
        .init(key: key, kind: .scalar(.string),
              apply: { c, v in write(v.asString, to: kp, of: &c) },
              domain: domain, enumDocs: enumDocs, def: def.map { .string($0) }, doc: doc)
    }
    static func int(_ key: String, _ kp: WritableKeyPath<FacetConfig, Int?>,
                    min lo: Int? = nil, max hi: Int? = nil,
                    default def: Int? = nil, doc: String? = nil) -> Self {
        .init(key: key, kind: .scalar(.integer),
              apply: { c, v in write(v.asInt, to: kp, of: &c) },
              def: def.map { .int($0) }, min: lo.map(Double.init), max: hi.map(Double.init),
              doc: doc)
    }
    static func dbl(_ key: String, _ kp: WritableKeyPath<FacetConfig, Double?>,
                    min lo: Double? = nil, max hi: Double? = nil,
                    default def: Double? = nil, doc: String? = nil) -> Self {
        .init(key: key, kind: .scalar(.number),
              apply: { c, v in write(v.asDouble, to: kp, of: &c) },
              def: def.map { .number($0) }, min: lo, max: hi, doc: doc)
    }
    static func bool(_ key: String, _ kp: WritableKeyPath<FacetConfig, Bool?>,
                     default def: Bool? = nil, doc: String? = nil) -> Self {
        .init(key: key, kind: .scalar(.boolean),
              apply: { c, v in write(v.asBool, to: kp, of: &c) },
              def: def.map { .bool($0) }, doc: doc)
    }
    /// Integer in TOML → `CGFloat` field (the px-gap pattern).
    static func cgInt(_ key: String, _ kp: WritableKeyPath<FacetConfig, CGFloat?>,
                      min lo: Int? = nil, max hi: Int? = nil,
                      default def: Int? = nil, doc: String? = nil) -> Self {
        .init(key: key, kind: .scalar(.integer),
              apply: { c, v in write(v.asInt.map { CGFloat($0) }, to: kp, of: &c) },
              def: def.map { .int($0) }, min: lo.map(Double.init), max: hi.map(Double.init),
              doc: doc)
    }
    /// Number in TOML → `CGFloat` field (`border.width` accepts `2` or `1.5`).
    static func cgDbl(_ key: String, _ kp: WritableKeyPath<FacetConfig, CGFloat?>,
                      min lo: Double? = nil, max hi: Double? = nil,
                      default def: Double? = nil, doc: String? = nil) -> Self {
        .init(key: key, kind: .scalar(.number),
              apply: { c, v in write(v.asDouble.map { CGFloat($0) }, to: kp, of: &c) },
              def: def.map { .number($0) }, min: lo, max: hi, doc: doc)
    }
    static func strArray(_ key: String, _ kp: WritableKeyPath<FacetConfig, [String]?>,
                         item: [String]? = nil, doc: String? = nil) -> Self {
        .init(key: key, kind: .stringArray(item: item),
              apply: { c, v in write(v.asStringArray, to: kp, of: &c) },
              doc: doc)
    }

    private static func write<V>(_ value: V?, to kp: WritableKeyPath<FacetConfig, V?>,
                                 of config: inout FacetConfig) -> Bool {
        guard let value else { return false }
        config[keyPath: kp] = value
        return true
    }
}
