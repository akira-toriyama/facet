// The verbs that drive the running server: check what each value means,
// build the command's wire string, post it over `link`. CLIKit has already
// settled the shape (one verb, known flags, the right number of values)
// before any of this runs.

import CLIKit
import FacetCore
import Foundation
import Palette

/// A value the grammar accepts and facet refuses: a typo'd name, a zero
/// index. Exit 2, like every other usage error.
struct ValueError: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

extension FacetApp {

    /// The handler of every verb that posts to the server. The value is
    /// judged before the server is looked for: a typo is the caller's to fix
    /// whether or not one runs.
    @MainActor
    static func post(_ inv: CLIKit.Invocation) -> CLIKit.Outcome {
        do {
            return link.send(try controlCommand(for: inv))
        } catch {
            // A filter caret spans lines, and must stay the end of its own.
            let gap = error.message.contains("\n") ? "\n" : ". "
            return .fail(CLIKit.ExitCode.usage,
                         "facet: \(error.message)\(gap)See `facet \(inv.domain) --help`.")
        }
    }

    /// The wire string of a posted verb. FROZEN: `Controller.installCLIControl`
    /// routes on these, and a new CLI must drive an old server and back.
    static func controlCommand(for inv: CLIKit.Invocation) throws(ValueError) -> String {
        let flag = "\(inv.domain) \(inv.verb)"
        let values = inv.values(inv.verb)
        // The grammar's arity guarantees the values each case reads.
        switch (inv.domain, inv.verb) {
        case ("view", "--open"):
            return try viewCommand(inv)
        case ("view", "--hide"):
            return "hide:" + (try canonicalName(values[0], canonicalViews, "view", flag))
        case ("view", "--toggle"):
            return "toggle:" + (try canonicalName(values[0], canonicalViews, "view", flag))

        case ("workspace", "--focus"):
            return "workspace:" + (try workspaceTarget(values[0], flag))
        case ("workspace", "--layout"):
            return "set-layout:"
                + (try canonicalName(values[0], canonicalLayoutModes, "layout", flag))
        case ("workspace", "--retile"):
            return "retile"
        case ("workspace", "--balance"):
            return "workspace-balance"
        case ("workspace", "--rotate"):
            return "workspace-rotate:"
                + (try canonicalName(values[0], ["90", "180", "270"], "angle", flag))
        case ("workspace", "--mirror"):
            return "workspace-mirror:"
                + (try canonicalName(values[0], ["horizontal", "vertical"], "axis", flag))
        case ("workspace", "--add"):
            return "workspace-add"
        case ("workspace", "--remove"):
            // The wire spells `current` as an empty target.
            if values[0].lowercased() == "current" { return "workspace-remove:" }
            guard let n = Int(values[0]), n > 0 else {
                throw ValueError("\(flag) needs `current` or a workspace index (1-based), "
                    + "got '\(values[0])'")
            }
            return "workspace-remove:\(n)"
        case ("workspace", "--rename"):
            return "workspace-rename:" + (try name(values[0], "workspace name", flag))
        case ("workspace", "--move"):
            return "workspace-move:\(try index(values[0], flag))"

        case ("section", "--focus"):
            // A number is always an index; a section labelled "2" is reached
            // by its position (like a workspace's name).
            if let n = Int(values[0]), n > 0 { return "section-focus:index:\(n)" }
            guard !values[0].isEmpty else {
                throw ValueError("\(flag) needs an index or a label, got ''")
            }
            return "section-focus:label:" + (try sectionLabel(values[0], flag))
        case ("section", "--rename"):
            return encodeSectionRename(index: try index(values[0], flag),
                                       label: try sectionLabel(values[1], flag))
        case ("section", "--match"):
            return encodeSectionMatch(index: try index(values[0], flag),
                                      predicate: try matchPredicate(values[1], flag))

        case ("window", "--move-to"):
            return (inv.has("--follow") ? "window-move-follow:" : "window-move:")
                + "\(try index(values[0], flag))"
        case ("window", "--mark"), ("window", "--focus-mark"), ("window", "--unmark"):
            return "window-\(inv.verb.dropFirst(2)):" + (try name(values[0], "mark name", flag))
        case ("window", "--tag"), ("window", "--untag"), ("window", "--toggle-tag"):
            return "window-\(inv.verb.dropFirst(2)):" + (try tagName(values[0], flag))
        case ("window", "--retag"):
            return "window-retag:" + (try tagName(values[0], flag))
                + ":" + (try tagName(values[1], flag))
        case ("window", "--toggle-float"), ("window", "--toggle-sticky"),
             ("window", "--toggle-orientation"),
             ("window", "--grow-master"), ("window", "--shrink-master"),
             ("window", "--inc-master"), ("window", "--dec-master"):
            return "window-\(inv.verb.dropFirst(2))"
        case ("window", "--focus"):
            return "window-focus-dir:"
                + (try canonicalName(values[0], canonicalDirections, "direction", flag))
        case ("window", "--move"):
            return "window-move-dir:"
                + (try canonicalName(values[0], canonicalDirections, "direction", flag))
        case ("window", "--cycle-stack"):
            return "window-cycle-stack:"
                + (try canonicalName(values[0], ["next", "prev"], "direction", flag))

        case ("scratchpad", "--stash"), ("scratchpad", "--toggle"), ("scratchpad", "--release"):
            return "scratchpad-\(inv.verb.dropFirst(2)):"
                + (try name(values[0], "scratchpad name", flag))

        case ("daemon", "--theme"):
            return "theme:" + (try themeName(values[0], flag))
        case ("daemon", "--reload"):
            return "reload"
        case ("daemon", "--quit"):
            return "quit"

        default:
            preconditionFailure("facet: `\(flag)` posts nothing to the server")
        }
    }

    // MARK: - view --open

    static let canonicalViews = ["tree", "grid", "rail"]
    static let canonicalEdges = ["top", "bottom", "left", "right"]

    /// The one view each modifier of `view --open` means something to. On
    /// another view it would do nothing, so it is refused.
    private static let modifierView = [
        ("--edge", "rail"), ("--loading", "tree"),
        ("--pos-x", "tree"), ("--pos-y", "tree"), ("--width", "tree"), ("--height", "tree"),
    ]

    /// `view:NAME[+loading:MS][+geom:X,Y,W,H][+edge:E]`
    private static func viewCommand(_ inv: CLIKit.Invocation) throws(ValueError) -> String {
        let view = try canonicalName(inv.value("--open") ?? "", canonicalViews, "view", "view --open")
        for (modifier, owner) in modifierView where inv.has(modifier) && owner != view {
            throw ValueError("\(modifier) has no effect on the \(view): "
                + "it goes with `view --open \(owner)`")
        }

        var command = "view:\(view)"
        if let raw = inv.value("--loading") {
            guard let ms = Int(raw), ms >= 0 else {
                throw ValueError("--loading needs milliseconds, 0 or more (0 = off), got '\(raw)'")
            }
            command += "+loading:\(ms)"
        }

        // Each value is judged before the set: a typo'd one is the clearer error.
        var numbers: [String: Int] = [:]
        for (modifier, positive) in [("--pos-x", false), ("--pos-y", false),
                                     ("--width", true), ("--height", true)] {
            guard let raw = inv.value(modifier) else { continue }
            numbers[modifier] = try integer(raw, modifier, positive: positive)
        }
        switch validateGeom(posX: numbers["--pos-x"], posY: numbers["--pos-y"],
                            width: numbers["--width"], height: numbers["--height"]) {
        case .none:
            break
        case .complete(let x, let y, let w, let h):
            command += "+geom:\(x),\(y),\(w),\(h)"
        case .partial(let count):
            throw ValueError("--pos-x, --pos-y, --width and --height go together, "
                + "got \(count) of the 4")
        }

        if let raw = inv.value("--edge") {
            command += "+edge:" + (try canonicalName(raw, canonicalEdges, "edge", "--edge"))
        }
        return command
    }

    // MARK: - What a value means

    static let canonicalLayoutModes = LayoutRegistry.allModeNames
    static let canonicalDirections = ["up", "down", "left", "right"]

    /// `raw` as one of `allowed`, ignoring case and surrounding spaces.
    private static func canonicalName(_ raw: String, _ allowed: [String], _ kind: String,
                                      _ flag: String) throws(ValueError) -> String {
        guard case .success(let name) = canonicalize(raw, allowed: allowed) else {
            throw ValueError("\(flag): unknown \(kind) '\(raw)', expected "
                + allowed.joined(separator: ", "))
        }
        return name
    }

    private static func integer(_ raw: String, _ flag: String,
                                positive: Bool) throws(ValueError) -> Int {
        guard case .success(let n) = parseGeomInt(raw, requirePositive: positive) else {
            throw ValueError("\(flag) needs \(positive ? "an integer above 0" : "an integer"), "
                + "got '\(raw)'")
        }
        return n
    }

    /// A 1-based position: a workspace or a section.
    private static func index(_ raw: String, _ flag: String) throws(ValueError) -> Int {
        guard case .success(let n) = parseGeomInt(raw, requirePositive: true) else {
            throw ValueError("\(flag) needs an index (1-based), got '\(raw)'")
        }
        return n
    }

    /// `next` / `prev` / `recent`, an index, or `name:NAME`. A number is
    /// always an index, so a workspace is reached by name only when its name
    /// is not one.
    private static func workspaceTarget(_ raw: String, _ flag: String) throws(ValueError) -> String {
        let word = raw.lowercased()
        if ["next", "prev", "recent"].contains(word) { return word }
        if let n = Int(raw), n > 0 { return String(n) }
        return "name:" + (try name(raw, "workspace name", flag))
    }

    /// The shared name policy (`CLIName`): what survives the wire's
    /// delimiters.
    private static func name(_ raw: String, _ noun: String,
                             _ flag: String) throws(ValueError) -> String {
        guard let name = CLIName.sanitized(raw) else {
            throw ValueError("\(flag): invalid \(noun) '\(raw)' — it must not be empty, start "
                + "with '-', or contain spaces or any of '=' ',' ':'")
        }
        return name
    }

    /// `CLIName`'s policy plus the tag rules (`TagName`): a leading `#` is
    /// dropped, a leading `_` is reserved.
    private static func tagName(_ raw: String, _ flag: String) throws(ValueError) -> String {
        guard let name = TagName.sanitized(raw) else {
            throw ValueError("\(flag): invalid tag name '\(raw)' — it must not be empty, start "
                + "with '_' (reserved) or '-', or contain spaces or any of '=' ',' ':'")
        }
        return name
    }

    /// A display label, verbatim: spaces and punctuation are fine. '' is the
    /// revert gesture of `--rename`. A leading '-' is a flag that slid into
    /// the value's place.
    private static func sectionLabel(_ raw: String, _ flag: String) throws(ValueError) -> String {
        guard case .success(let label) = validateSectionLabel(raw) else {
            throw ValueError("\(flag): invalid label '\(raw)' — it must not be blank or start with '-'")
        }
        return label
    }

    /// A `facet filter` predicate, verbatim; '' is the revert gesture. Judged
    /// here so a typo fails at the prompt, by the same `classifyMatchPredicate`
    /// the server and the GUI editor use. The client reads `[alias]` from the
    /// config file itself, so it can disagree with the server for the moment
    /// between an edit and its reload; the server's verdict is the one that
    /// counts.
    static func matchPredicate(
        _ raw: String, _ flag: String, configPath: String = FacetConfig.defaultPath
    ) throws(ValueError) -> String {
        if raw.isEmpty { return raw }
        guard !raw.hasPrefix("-") else {
            throw ValueError("\(flag) needs a `facet filter` predicate, got '\(raw)'")
        }
        let config = FacetConfig.load(path: configPath)
        switch classifyMatchPredicate(raw, aliases: config.filterAliasConfigs) {
        case .ok:
            return raw
        case .unknownField(let fields):
            throw ValueError("\(flag): no such filter field: \(fields.joined(separator: ", "))")
        case .undefinedAlias(let names):
            let wanted = names.map { "@\($0)" }.joined(separator: ", ")
            throw ValueError("\(flag): " + (config.refusal.map { "cannot look up \(wanted) — \($0)" }
                ?? "no such [alias] entry: \(wanted)"))
        case .aliasCycle(let chains):
            throw ValueError("\(flag): filter alias cycle: " + chains.joined(separator: "; "))
        case .malformed(let error):
            throw ValueError("\(flag): malformed predicate\n" + error.caret(in: raw))
        }
    }

    private static func themeName(_ raw: String, _ flag: String) throws(ValueError) -> String {
        switch classifyThemeName(raw) {
        case .canonical(let name):
            return name
        case .retired(let tomb):
            throw ValueError("\(flag): '\(tomb.name)' was \(tomb.story)")
        case .unknown(let suggestion):
            throw ValueError("\(flag): unknown theme '\(raw)'"
                + (suggestion.map { " (did you mean '\($0)'?)" } ?? ""))
        }
    }
}
