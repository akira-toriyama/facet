// FacetConfig+Spec — the ONE declaration of facet's `config.toml`. sill's
// `ConfigSchema` decodes the file into `FacetConfig` by it, reports what is wrong
// with the file, and emits the JSON Schema that taplo uses in the editor (`facet
// config --emit-schema`), so a key cannot be in one of the three and missing from
// another. `ConfigSchemaDriftTests` holds the committed `config.schema.json` to it.
//
// The rules of every key are sill's (its `FieldBuilders.swift`): a number out of
// range stops at the nearest bound, a value the key cannot hold keeps the default,
// and each such correction is one report of `ConfigFile.load`. So a range, and the
// names a key takes, are written here and nowhere else.
//
// The names come from where they live: sill's `canonical*Names` (theme / effect /
// pet), facet's own enums, and `LayoutRegistry`. The defaults come from
// `FacetConfig()`.
//
// A row or a named table that lacks a required key or breaks one of its
// table's `rules` is dropped by the decode without a word, because
// `validate` reports it. `finish` (FacetConfig+Rows.swift) sees only what is left.

import ConfigSchema
import Palette

private let defaults = FacetConfig()

// Per-view theme keys (`[tree]/[grid]/[rail].theme`) accept any catalog
// theme OR `""` (= inherit `[theme].name`). Including `""` in the enum
// keeps taplo from flagging the common inherit sentinel.
private let perViewThemeDomain = canonicalThemeNames + [""]

// One `[[desktop.N.section]]` row: a workspace SPATIAL cell. A stray `type` /
// `match` / `apply` belongs to `[desktop.N]` or `[[rule]]`, and is an unknown key.
private var sectionTable: ConfigSchema.Table<SectionRow> {
    .init(
        doc: "One workspace spatial cell.",
        fields: [
            .string("label", \.label, doc: "Display name; unset shows the section's 1-based index."),
            .string("layout", \.layout, domain: LayoutRegistry.allModeNames,
                    doc: "Layout-engine name for this workspace cell."),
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
        .string("layout", \.layout, domain: LayoutRegistry.allModeNames,
                doc: "isolate desktop only — layout-engine name for the matched windows."),
        .bool("show-non-matching", \.showNonMatching, doc: "isolate desktop only — also show the parked non-matching windows as a second tree section (the `holding` section). They are parked either way; this only decides whether the tree lists them."),
    ]
    return ConfigSchema.Table(
        doc: "One mac desktop (N = Mission Control ordinal): its `type`/`label`, plus its display sections.",
        rules: [.anyOfRequired(["type", "section"])]
            + settings.map { .dependency(key: $0.key, needs: "type") },
        fields: [
            .enumeration("type", \.type, doc: "REQUIRED on a `[desktop.N]` table. workspace = spatial sections you file windows into (tree/grid/rail); isolate = membership comes from `match`: facet tiles the matched windows with `layout` and ANCHOR-PARKS the rest, for as long as you are on that desktop (tree only)."),
        ] + settings,
        sections: [
            .rows("section", \.sections, seed: SectionRow(), row: sectionTable) { row, entry in
                row.finish(&entry)
            },
        ])
}

public extension FacetConfig {

    /// Sections mirror the `[blocks]` in `config.toml`. Computed, because a `Spec`
    /// holds closures and is not `Sendable`; rebuilding ~80 small fields on the
    /// rare config (re)load is free.
    static var configSpec: ConfigSchema.Spec<FacetConfig> {
        ConfigSchema.Spec<FacetConfig>(
        title: "facet config.toml",
        sections: [
            .init("theme", doc: "App-default palette.", fields: [
                .string("name", \.theme, domain: canonicalThemeNames, default: defaults.theme,
                        doc: "Theme name (sill catalog); `random` picks one per launch.")
                    .hint { themeNameHint($0) },
                .int("color-cycle-ms", \.themeColorCycleMs, min: 1000, max: 120000,
                     doc: "Accent-rotation period for animated themes (ms). Unset = static."),
            ]),

            .init("window", fields: [
                .enumeration("raise-on-open", \.raiseOnOpen,
                             enumDocs: [  // index-aligned to RaiseOnOpen.allCases (raise/activate/off)
                                "Lift the float to the front of its own app, without stealing focus (default).",
                                "Bring the owning app frontmost on every fresh float (steals focus each time).",
                                "Do nothing — leave the float where the app placed it.",
                             ],
                             default: defaults.raiseOnOpen,
                             doc: "How a freshly-opened floating window is surfaced."),
            ]),

            .init("grid", fields: [
                .int("cols", \.gridCols, min: 1, max: 12, default: defaults.gridCols),
                .string("label-position", \.gridLabelPosition, domain: ["up", "down"],
                        default: defaults.gridLabelPosition),
                .int("thumbnail-refresh-seconds", \.thumbnailRefreshSeconds,
                     min: 0, max: 60, default: defaults.thumbnailRefreshSeconds,
                     doc: "Background thumbnail capture interval; 0 disables."),
                perViewTheme(\.gridTheme, default: defaults.gridTheme),
            ]),

            .init("rail", fields: [
                .enumeration("edge", \.railEdge,
                             enumDocs: [  // index-aligned to RailEdge.allCases (top/bottom/left/right)
                                "Dock the rail against the top edge (horizontal strip).",
                                "Dock against the bottom edge (horizontal strip; default).",
                                "Dock against the left edge (vertical strip).",
                                "Dock against the right edge (vertical strip).",
                             ],
                             default: defaults.railEdge, doc: "Screen edge the rail docks against."),
                .int("cells", \.railCells, min: 1, max: 20, default: defaults.railCells,
                     doc: "Max strip cells shown at once."),
                .int("strip", \.railStrip, min: 8, max: 50, default: defaults.railStrip,
                     doc: "Strip band size, % of the short screen edge."),
                perViewTheme(\.railTheme, default: defaults.railTheme),
            ]),

            .init("tree", fields: [
                .string("preview-mode", \.treePreviewMode, domain: ["popover", "mirror"],
                        enumDocs: [
                            "Show the preview next to the source row (default).",
                            "Show the preview at the window's own on-screen frame.",
                        ],
                        default: defaults.treePreviewMode, doc: "How the hover preview is sized/placed."),
                perViewTheme(\.treeTheme, default: defaults.treeTheme),
                .int("pos-x", \.treePosX, doc: "Panel seed X (top-left origin, px). All four needed."),
                .int("pos-y", \.treePosY, doc: "Panel seed Y (top-left origin, px)."),
                .int("width", \.treeWidth, doc: "Panel seed width (px)."),
                .int("height", \.treeHeight, doc: "Panel seed height (px)."),
                .strings("line-pets", \.treeLinePets, domain: canonicalLinePetNames,
                         default: defaults.treeLinePets,
                         doc: "Arcade pets walking the panel border; `[]` = off."),
                .number("pet-scale", \.treePetScale, min: 0.1, default: defaults.treePetScale,
                        doc: "Pet size multiplier."),
                .number("pet-lap-seconds", \.treePetLapSeconds, min: 0.5,
                        default: defaults.treePetLapSeconds,
                        doc: "Seconds for a pet to circle a row once."),
            ]),

            .init("layout", fields: [
                .string("default", \.defaultLayout, domain: LayoutRegistry.allModeNames,
                        default: defaults.defaultLayout,
                        doc: "Startup layout of every workspace."),
                .int("inner-gap", \.innerGap, min: 0, max: 1000, default: Int(defaults.innerGap),
                     doc: "Gap between adjacent tiled windows (px)."),
                .int("outer-gap", \.outerGap, min: 0, max: 1000, default: Int(defaults.outerGap),
                     doc: "Inset from screen edges (px); per-edge keys override."),
                .int("outer-gap-top", \.outerGapTop, min: 0, max: 1000),
                .int("outer-gap-bottom", \.outerGapBottom, min: 0, max: 1000),
                .int("outer-gap-left", \.outerGapLeft, min: 0, max: 1000),
                .int("outer-gap-right", \.outerGapRight, min: 0, max: 1000),
                .bool("smart-gaps", \.smartGaps, default: defaults.smartGaps,
                      doc: "Drop the outer gap for a lone tiled window."),
            ]),

            .init("animation", fields: [
                .bool("enabled", \.animationsEnabled, default: defaults.animationsEnabled,
                      doc: "Animate window-geometry transitions (opt-in)."),
                .int("duration-ms", \.animationDurationMs, min: 80, max: 800,
                     doc: "Slide duration (ms). Unset = per-curve default."),
                .string("curve", \.animationCurve,
                        domain: ["cubic", "spring", "silky", "snappy", "random"],
                        default: defaults.animationCurve, doc: "Easing curve."),
                .bool("event-driven", \.animationEventDriven, default: defaults.animationEventDriven,
                      doc: "Also animate window open/close reflow."),
            ]),

            .init("border", doc: "Tree-panel border effect.", fields: [
                .string("effect", \.borderEffect, domain: canonicalEffectNames,
                        default: defaults.borderEffect),
                .bool("glow", \.borderGlow, default: defaults.borderGlow,
                      doc: "Neon bloom under the stroke."),
                .number("width", \.borderWidth, min: 0.5, max: 30, default: defaults.borderWidth),
                .int("color-cycle-ms", \.borderColorCycleMs, min: 1000, max: 120000,
                     doc: "Border animation period (ms)."),
                .number("min-width", \.borderMinWidth, min: 0.5, max: 30,
                        doc: "Width-breathing floor (set with max-width)."),
                .number("max-width", \.borderMaxWidth, min: 0.5, max: 30,
                        doc: "Width-breathing ceil."),
            ]),

            .init("config", doc: "Config auto-persistence (session edits → "
                + "config.toml, no UI). See CLAUDE.md `### 設定`.",
                  fields: [
                .string("export-path", \.exportPath,
                        doc: "Auto-export snapshot target. Set = ON: every session "
                           + "edit (rename / isolate match / layout / tag vocab) writes "
                           + "the full effective config here, surgically — config.toml "
                           + "is left untouched. MUST be a different file from "
                           + "config.toml. `~` and config-dir-relative paths resolve."),
                .bool("auto-promote", \.autoPromote, default: defaults.autoPromote,
                      doc: "Promote a NEWER snapshot onto config.toml at startup "
                         + "(overwrite + load) — the one sanctioned write to your "
                         + "config file. A hand-edit between sessions still wins "
                         + "(mtime guard). Off by default."),
            ]),

            .init("tags", doc: "Tag vocabulary (names only — colors are runtime).",
                  fields: [
                .strings("defined", \.definedTags, default: defaults.definedTags,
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
                     + "one fails --validate). An `isolate` desktop writes "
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

    /// `[grid]` / `[rail]` / `[tree]` `theme`.
    private static func perViewTheme(
        _ path: WritableKeyPath<FacetConfig, String>, default def: String
    ) -> ConfigSchema.Field<FacetConfig> {
        .string("theme", path, domain: perViewThemeDomain, default: def,
                doc: "Per-view theme; `\"\"` inherits `[theme].name`.")
            .hint { themeNameHint($0) }
    }
}
