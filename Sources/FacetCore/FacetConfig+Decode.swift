// `config.toml` into a `FacetConfig`.
//
// sill's `ConfigFile` reads, parses, checks and decodes the file by `configSpec`,
// and FacetConfig+Rows.swift finishes each row on its own. What is left for this
// file takes more than one table: the `[alias]` a `match` refers to, two spellings
// of one mac desktop, a label used twice.
//
// The places in the messages (`rule[1]`, `desktop.01.section[0]`) are sill's
// notation, because sill's reports are printed among them. They count what the FILE
// holds, never what survived: a report that names the wrong block is worse than none.

import ConfigSchema
import Foundation
import Toml

extension FacetConfig {
    // MARK: - What takes more than one table

    /// Drop every alias that does not fully resolve: an undefined reference or a
    /// reference cycle. An alias built on a dropped one goes too, so the table
    /// that is left resolves completely, which every consumer leans on.
    mutating func resolveAliases() -> [ConfigDiagnostic] {
        var diags: [ConfigDiagnostic] = []
        // Verdicts are taken against the table as the pass began, so both members
        // of a cycle report the CYCLE (not "undefined" because the sibling
        // happened to drop first); a later pass then catches the cascade.
        while true {
            let table = filterAliasConfigs
            for name in table.keys.sorted() {
                let problem: String
                switch classifyMatchPredicate(table[name] ?? "", aliases: table) {
                case .aliasCycle(let chains):
                    problem = "filter alias cycle: " + chains.joined(separator: "; ")
                case .undefinedAlias(let names):
                    problem = "undefined filter alias " + Self.references(names)
                case .ok, .unknownField, .malformed:
                    continue
                }
                diags.append(.init(.error, "alias.\(name): \(problem) "
                    + "— dropping it"))
                filterAliasConfigs[name] = nil
            }
            if filterAliasConfigs.count == table.count { return diags }
        }
    }

    /// The adopt-rules whose `match` resolves. An unknown alias DROPS the rule: it
    /// could only ever adopt nothing. A `match` that does not PARSE is reported
    /// and kept: the consumer compiles it loud + non-fatal at eval time.
    mutating func resolveRules(_ staged: [StagedRule]) -> [ConfigDiagnostic] {
        var diags: [ConfigDiagnostic] = []
        for entry in staged {
            let match = entry.rule.match
            diags += entry.rejectedTags.map {
                ConfigDiagnostic(.error, "\(entry.place): \(RuleRow.refusal(ofTag: $0))")
            }
            if let problem = unresolvedAlias(in: match) {
                diags.append(.init(.error, "\(entry.place).match "
                    + "\"\(match)\": \(problem) — dropping the rule"))
                continue
            }
            diags += Self.matchDiagnostics(for: match, at: "\(entry.place).match",
                                           aliases: filterAliasConfigs)
            rules.append(entry.rule)
        }
        return diags
    }

    /// Fold the desktops, stored under the name in their header, into one entry
    /// for each ordinal. Two spellings can mean one desktop (`[desktop.1]`,
    /// `[desktop.01]`): their section rows add up and the first typed table wins.
    /// Names are visited sorted, so the outcome does not depend on the hash seed.
    mutating func resolveDesktops(
        _ staged: [String: StagedDesktop]
    ) -> [ConfigDiagnostic] {
        var diags: [ConfigDiagnostic] = []
        var holder: [Int: String] = [:]
        for name in staged.keys.sorted() {
            guard let desktop = staged[name], let ordinal = Int(name) else { continue }
            if let meta = desktop.meta {
                let at = "desktop.\(name).match"
                // The whole desktop goes, before it can claim the ordinal: a
                // broken spelling must not evict a valid one. A `match` that
                // does not PARSE is a dead desktop (below), but an unknown alias
                // must not be one: never-match would anchor-park EVERY window
                // there, while a dropped desktop is left alone.
                if let problem = unresolvedAlias(in: meta.match) {
                    diags.append(.init(.error, "\(at) \"\(meta.match)\": "
                        + "\(problem) — dropping the desktop"))
                    continue
                }
                if let kept = holder[ordinal] {
                    diags.append(.init(.error, "[desktop.\(name)] and "
                        + "[desktop.\(kept)] both name mac desktop \(ordinal) — one "
                        + "desktop is one table, so only [desktop.\(kept)] is kept "
                        + "and [desktop.\(name)] is dropped"))
                } else {
                    holder[ordinal] = name
                    macDesktopMetaConfigs[ordinal] = meta
                    if meta.type == .isolate {
                        diags += Self.matchDiagnostics(for: meta.match, at: at,
                                                       aliases: filterAliasConfigs)
                        diags += Self.isolateWorkspaceFieldDiagnostics(
                            match: meta.match, at: at, aliases: filterAliasConfigs)
                    }
                }
            }
            for row in desktop.sections {
                let earlier = macDesktopSectionOrigins[ordinal] ?? []
                // A label is an addressing handle (`facet section --focus
                // "label"`), so within one desktop it is unique; empty ones may
                // repeat.
                let label = row.section.label
                guard label.isEmpty || !earlier.contains(where: { $0.section.label == label })
                else {
                    diags.append(.init(.error, "desktop.\(name).section"
                        + "[\(row.rawOrdinal)]: duplicate label \"\(label)\" — a label "
                        + "is an addressing handle and must be unique within one mac "
                        + "desktop; keeping the first, dropping this section"))
                    continue
                }
                macDesktopSectionOrigins[ordinal, default: []].append(DesktopSectionOrigin(
                    section: row.section, declOrder: earlier.count,
                    headerName: "desktop.\(name).section", rawOrdinal: row.rawOrdinal))
            }
        }
        macDesktopSectionConfigs = macDesktopSectionOrigins.mapValues { $0.map(\.section) }
        // `desktopType` asks the typed table first, so these rows never render.
        for ordinal in macDesktopSectionConfigs.keys.sorted()
        where macDesktopMetaConfigs[ordinal]?.type == .isolate {
            diags.append(.init(.error, "desktop \(ordinal) is type=isolate but "
                + "also declares [[desktop.\(ordinal).section]] — an isolate desktop "
                + "has no sections; dropping them"))
        }
        return diags
    }

    private func unresolvedAlias(in match: String) -> String? {
        switch classifyMatchPredicate(match, aliases: filterAliasConfigs) {
        case .undefinedAlias(let names):
            return "undefined filter alias " + Self.references(names)
        case .aliasCycle(let chains):
            return "filter alias cycle: " + chains.joined(separator: "; ")
        case .ok, .unknownField, .malformed:
            return nil
        }
    }

    private static func references(_ names: [String]) -> String {
        names.map { "'@\($0)'" }.joined(separator: ", ")
    }

    /// An isolate desktop's `match` that references the `workspace` FIELD (t-j7ps).
    ///
    /// The desktop is FLAT: one workspace, UNNAMED (see `effectiveWorkspaceList`),
    /// which no verb can address. So `workspace` is always `""` there, and a predicate
    /// that touches it selects every window or none, whatever the windows are.
    ///
    /// `.error`, on the same terms as an unparseable match: the block survives, but
    /// the desktop is DEAD. (`[[rule]]` matches run on workspace desktops, where
    /// `workspace` is a real field.)
    static func isolateWorkspaceFieldDiagnostics(match: String, at where_: String,
                                                 aliases: [String: String] = [:])
        -> [ConfigDiagnostic]
    {
        // Resolve alias refs first (t-5312) — an alias can smuggle the
        // `workspace` field in just as well as writing it inline.
        guard case .success(let parsed) = FacetFilter.parse(match),
              case let filter = parsed.resolvingAliases(aliases).filter,
              filter.fieldsReferenced().contains("workspace")
        else { return [] }
        return [.init(.error, "\(where_) \"\(match)\": an isolate desktop is "
            + "FLAT — its single workspace is UNNAMED and cannot be addressed, so "
            + "`workspace` is always empty there and this predicate is a CONSTANT "
            + "(it selects every window or none, whatever your windows are). Match "
            + "on what the windows ARE instead (app / title / tag / floating)")]
    }

    /// Grammar-check ONE `match` predicate (t-r5yz / D1). Not a drop — the block
    /// survives — and yet it is worse than a drop: the tree paints a caret while
    /// the park side silently falls out of its `case .success` and does nothing,
    /// so an isolate desktop with an unparseable predicate tiles nothing, parks
    /// nothing, and never says why. A DEAD desktop.
    ///
    /// The verdict comes from `classifyMatchPredicate` — the same pure function
    /// the live match editor shows — so `--validate` and the GUI can never
    /// disagree: malformed SYNTAX is hard (`.error`), an unknown FIELD is soft
    /// (`.warning`; the predicate is valid, it simply selects nothing).
    static func matchDiagnostics(for match: String, at where_: String,
                                 aliases: [String: String] = [:])
        -> [ConfigDiagnostic]
    {
        switch classifyMatchPredicate(match, aliases: aliases) {
        case .ok:
            return []
        case .unknownField(let fields):
            return [.init(.warning, "\(where_) \"\(match)\": unknown field"
                + "\(fields.count == 1 ? "" : "s") \(fields.joined(separator: ", "))"
                + " — the predicate is valid but matches nothing")]
        // Normally unreachable from the config decoders — an unresolvable
        // alias DROPS its block before `matchDiagnostics` runs — but the
        // classifier is shared, so name the problem rather than default it.
        case .undefinedAlias(let names):
            return [.init(.error, "\(where_) \"\(match)\": undefined filter "
                + "alias " + references(names))]
        case .aliasCycle(let chains):
            return [.init(.error, "\(where_) \"\(match)\": filter alias "
                + "cycle: " + chains.joined(separator: "; "))]
        case .malformed(let error):
            return [.init(.error, "\(where_): the predicate does not parse, "
                + "so it selects NOTHING (an isolate desktop with an unparseable "
                + "match tiles nothing and parks nothing)\n"
                + error.indentedCaret(in: match))]
        }
    }

    // MARK: - The file

    public static var defaultPath: String {
        let h = ProcessInfo.processInfo.environment["HOME"]
            ?? NSHomeDirectory()
        return "\(h)/.config/facet/config.toml"
    }

    /// The user's config file. `configSpec` checks and decodes it; `load` adds what
    /// only facet can judge.
    public static func file(at path: String = defaultPath) -> ConfigFile<FacetConfig> {
        ConfigFile(path, seed: FacetConfig(), spec: configSpec)
    }

    /// The config at `path`; without a file, the default one. Read-only: the ONE
    /// sanctioned write to config.toml is in `bootstrapWithAutoPromote`.
    public static func load(path: String = defaultPath) -> FacetConfig {
        FacetConfig(file(at: path).load(), isOnDisk: true)
    }

    /// The config in TEXT that is not on disk.
    public static func load(source text: String) -> FacetConfig {
        FacetConfig(file().load(text: text), isOnDisk: false)
    }

    /// - Parameter isOnDisk: whether `loaded.path` is where the text came from. One
    ///   report compares it with what the file says (`exportPathDiagnostic`).
    init(_ loaded: ConfigLoad<FacetConfig>, isOnDisk: Bool) {
        guard let root = loaded.root else {
            // FAIL CLOSED (t-r5yz / (c)): the user HAS configured facet, so a bare
            // default here would say "nobody ever configured me" and seize EVERY
            // mac desktop.
            self.init()
            let reason = loaded.messages.joined(separator: "\n")
            refusal = reason
            declaresDesktopBlocks = true
            diagnostics = [.init(.error, reason + "\n  A running facet keeps the config it "
                + "has; one that starts with this file manages NO mac desktop until the "
                + "file is fixed")]
            return
        }
        self = root
        staged = StagedConfig()
        let name = (loaded.path as NSString).lastPathComponent
        diagnostics = loaded.errors.map {
            .init($0.rule == .noted ? .warning : .error, $0.message(in: name))
        }
        diagnostics += Self.bareDesktopHeaderDiagnostics(loaded.tree)
        // `[alias]` FIRST (t-5312): the rules and the desktops resolve their
        // `match` against it.
        diagnostics += resolveAliases()
        diagnostics += resolveRules(root.staged.rules)
        diagnostics += resolveDesktops(root.staged.desktops)
        // OPT-IN SURVIVES ITS OWN BLOCKS. Whether facet is opt-in is declared by the
        // TEXT ("I wrote desktop blocks"), not by the survivors: judged by those, a
        // config whose desktop blocks ALL got dropped reads as "no desktop config at
        // all", and facet would adopt, park and tile mac desktops the user never
        // handed it. A lone `[desktop]` header names no desktop, so it asks for none.
        if let desktops = loaded.tree.tree["desktop"] {
            declaresDesktopBlocks = desktops.asTable?.isEmpty != true
        }
        if declaresDesktopBlocks && macDesktopSectionConfigs.isEmpty
            && macDesktopMetaConfigs.isEmpty
        {
            diagnostics.append(.init(.error, "this config declares mac-desktop "
                + "blocks but NONE of them decoded — facet is opt-in, so it will "
                + "manage NO mac desktop until at least one [desktop.N] / "
                + "[[desktop.N.section]] block is valid (see the errors above)"))
        }
        if isOnDisk, let d = exportPathDiagnostic(configPath: loaded.path) {
            diagnostics.append(d)
        }
        if let d = treeGeometryDiagnostic { diagnostics.append(d) }
    }

    /// Startup config load WITH auto-promote (t-hdxb). Behaves exactly like
    /// `load(path:)`, EXCEPT: when the user opted into `[config] auto-promote`
    /// AND a newer `[config] export-path` snapshot exists, that snapshot is
    /// PROMOTED — it overwrites config.toml (the one sanctioned write to the
    /// user's config file, carved out of the "never writes" rule) and is then
    /// loaded. Guards:
    ///   • **Staleness**: the snapshot only wins when its mtime is STRICTLY
    ///     newer than config.toml, so a hand-edit between sessions always
    ///     wins. After promotion config.toml is newer, so the same snapshot
    ///     never promotes twice (no sentinel needed).
    ///   • **Self-write**: a snapshot path equal to config.toml is refused
    ///     (that would be an in-place write loop, forbidden by design).
    ///   • **Fail-soft**: any read/write I/O error falls back to the
    ///     un-promoted config; an unreadable snapshot mtime is fail-CLOSED
    ///     (no promotion).
    /// Promotion happens ONLY here (startup) — never in `reloadConfig`, the
    /// config watcher, or `config --validate/--emit-schema`, which is why this
    /// is a separate entry point from `load`.
    public static func bootstrapWithAutoPromote(path: String = defaultPath)
        -> FacetConfig
    {
        let fresh = load(path: path)           // read #1 — learns the [config] keys
        guard fresh.autoPromote,
              let rawExport = fresh.effectiveExportPath else { return fresh }
        let baseDir = (path as NSString).deletingLastPathComponent
        let snapshotPath = resolvePath(rawExport, relativeTo: baseDir)
        guard !isSameFile(snapshotPath, path) else {
            log.line("config: [config] export-path must differ from config.toml "
                + "— auto-promote skipped")
            return fresh
        }
        let fm = FileManager.default
        guard fm.fileExists(atPath: snapshotPath) else { return fresh }
        // Follow a symlinked config.toml (dotfiles managers — stow / chezmoi /
        // yadm — symlink `~/.config/*` into a repo) to the REAL target, for BOTH
        // the mtime gate and the write. `attributesOfItem` does NOT dereference,
        // so the gate would otherwise read the LINK's own mtime (its creation
        // time) instead of the repo file the user actually hand-edits, and the
        // atomic write (temp-file + rename(2)) would REPLACE the symlink with a
        // plain file and orphan the repo target. Resolving fixes both.
        let isLink = ((try? fm.attributesOfItem(atPath: path)[.type])
            as? FileAttributeType) == .typeSymbolicLink
        let realConfigPath = isLink ? (path as NSString).resolvingSymlinksInPath : path
        // mtime gate — snapshot must be strictly newer. Unreadable snapshot
        // mtime is fail-CLOSED (don't promote); a missing config mtime counts
        // as ancient so a present snapshot wins.
        guard let snapMTime = fileModificationDate(snapshotPath) else { return fresh }
        let configMTime = fileModificationDate(realConfigPath) ?? .distantPast
        guard snapMTime > configMTime else { return fresh }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: snapshotPath))
        else { return fresh }                  // fail-soft on unreadable snapshot
        // facet uses nothing from a file that is not TOML, so promoting one would
        // trade a working config for none.
        guard let text = String(data: data, encoding: .utf8),
              !load(source: text).isRejected
        else {
            log.line("config: \(snapshotPath) is not parseable as TOML — auto-promote skipped")
            return fresh
        }
        do {
            try data.write(to: URL(fileURLWithPath: realConfigPath), options: .atomic)
        } catch {
            log.line("config: auto-promote could not write \(realConfigPath): \(error)")
            return fresh                       // fail-soft on unwritable config
        }
        log.debug("config: auto-promoted \(snapshotPath) → \(realConfigPath)")
        return load(path: path)                // read #2 — the promoted config (via the link)
    }

    /// Modification date of a file, or nil if unavailable (missing / unreadable
    /// attributes). Used by the auto-promote mtime gate.
    private static func fileModificationDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate])
            as? Date
    }

    /// `[config] export-path` naming config.toml itself. The two writers refuse
    /// that target (`bootstrapWithAutoPromote`, `Controller.exportConfigSnapshot`),
    /// so the whole `[config]` feature is off; an `.error`, because the user wrote
    /// a setting and facet does nothing with it. Same resolution and same
    /// comparison as those guards, so the report and the refusal can't disagree.
    private func exportPathDiagnostic(configPath: String) -> ConfigDiagnostic? {
        guard let raw = effectiveExportPath else { return nil }
        let baseDir = (configPath as NSString).deletingLastPathComponent
        guard Self.isSameFile(Self.resolvePath(raw, relativeTo: baseDir), configPath)
        else { return nil }
        return .init(.error, "config.export-path: \"\(raw)\" is config.toml itself — "
            + "the snapshot must be a different file, so auto-export and auto-promote "
            + "are disabled")
    }

    /// Some of the four keys of the tree's frame, but not all. Not a rule of
    /// `configSpec`: a section that breaks a rule loses every key it has, so three of
    /// these keys would cost the theme and the pets as well.
    private var treeGeometryDiagnostic: ConfigDiagnostic? {
        guard effectiveTreeGeometry == nil,
              [treePosX, treePosY, treeWidth, treeHeight].contains(where: { $0 != nil })
        else { return nil }
        return .init(.warning, "tree: `pos-x`, `pos-y`, `width` and `height` work only "
            + "together, with a positive size — ignoring them")
    }

    /// A `[desktop.N]` header with nothing under it, beside `[[desktop.N.section]]`
    /// rows. The tree is the same as for the rows alone, so `configSpec` cannot see it.
    private static func bareDesktopHeaderDiagnostics(
        _ file: Toml.SpannedTree
    ) -> [ConfigDiagnostic] {
        file.headerSpans.keys.compactMap { path -> String? in
            guard path.count == 2, path[0] == .key("desktop"), case .key(let name) = path[1],
                  let table = file.tree["desktop"]?.asTable?[name]?.asTable
            else { return nil }
            return Array(table.keys) == ["section"] ? name : nil
        }
        .sorted()
        .map {
            .init(.error, "desktop.\($0): missing `type` (expected workspace / "
                + "isolate) — dropping the [desktop.\($0)] table")
        }
    }
}
