// The rows and named tables of `config.toml`, between `configSpec` and what
// `FacetConfig` stores.
//
// A `…Row` holds the keys of one table as written; `finish` turns it into
// facet's type or refuses it, and says why. It sees one table and nothing else.
// What needs another table (the `[alias]` a `match` names, a second spelling of
// the same mac desktop, a label used twice) waits in `StagedConfig` for
// `FacetConfig.load`.
//
// A refused table is reported as an error and a kept one as a warning, so a
// table that stays but has an ERROR to report carries it along instead
// (`StagedRule.rejectedTags`).

import ConfigSchema
import Foundation

struct StagedConfig: Sendable {
    var rules: [StagedRule] = []
    /// Keyed by the name in the header: `1`, `01`.
    var desktops: [String: StagedDesktop] = [:]
}

struct StagedRule: Sendable {
    let rule: Rule
    /// Where the rule is in the file, as sill's own reports write it.
    let place: String
    let rejectedTags: [String]
}

struct StagedDesktop: Sendable {
    /// nil when the desktop has section rows only.
    let meta: DesktopMeta?
    let sections: [StagedSection]
}

struct StagedSection: Sendable {
    let section: DesktopSection
    /// The position among all the rows under this header, dropped ones included.
    let rawOrdinal: Int
}

// MARK: - [[exclude]]

struct ExcludeRow {
    var app, title, role, subrole: String?
    var maxWidth, maxHeight: Double?
    var action = ExclusionAction.float

    var rule: ExclusionRule {
        ExclusionRule(app: app, title: title, role: role, subrole: subrole,
                      maxWidth: maxWidth, maxHeight: maxHeight, action: action)
    }
}

// MARK: - [[rule]]

struct RuleRow {
    var match = ""

    func finish(_ entry: inout ConfigSchema.Entry) -> StagedRule? {
        guard !match.trimmingCharacters(in: .whitespaces).isEmpty else {
            entry.report("blank `match` — a rule with nothing to match on adopts "
                + "nothing; dropping it")
            return nil
        }
        var rejectedTags: [String] = []
        let apply = ApplyOp.list(from: entry.value, rejectingTags: &rejectedTags)
        guard !apply.isEmpty else {
            for tag in rejectedTags { entry.report(Self.refusal(ofTag: tag)) }
            entry.report("(match \"\(match)\") sets nothing: every value after "
                + "`match` is empty or was refused; dropping it")
            return nil
        }
        return StagedRule(rule: Rule(match: match, apply: apply),
                          place: "rule\(entry.name)", rejectedTags: rejectedTags)
    }

    static func refusal(ofTag tag: String) -> String {
        "\"\(tag)\" is not a valid tag name (no leading `_`, no `:` / `=` / `,`, "
            + "no internal spaces) — dropping that tag"
    }
}

// MARK: - [desktop.N] and [[desktop.N.section]]

struct SectionRow {
    var label, layout: String?

    /// `unassigned` is a RETIRED KEY, and its VALUE decides what happens (t-6rbc).
    /// The rule: the same config text must still yield the same workspaces.
    ///
    /// - `unassigned = true` marked the lost-and-found receptacle, which never
    ///   seeded a workspace. Keeping the row would silently turn it into one and
    ///   change the user's layout, so the row is dropped.
    /// - Any other value was never a receptacle: the row already was an ordinary
    ///   workspace cell. Dropping it would delete a workspace the user has, so it
    ///   stays, with a warning.
    func finish(_ entry: inout ConfigSchema.Entry) -> StagedSection? {
        guard case .index(let position)? = entry.path.last else { return nil }
        if let unassigned = entry["unassigned"] {
            guard unassigned.asBool != true else {
                entry.report("`unassigned = true` was retired (t-6rbc) — no window "
                    + "can ever reach the lost-and-found receptacle, so it could "
                    + "only ever be an empty section. DELETE this section block; "
                    + "keeping the key would turn this row into a workspace cell "
                    + "and change your layout")
                return nil
            }
            entry.report("`unassigned` was retired (t-6rbc) and is IGNORED here — but it "
                + "was never a receptacle unless it was `true`, so this row stays "
                + "the workspace cell it already is. Just delete the key")
        }
        return StagedSection(
            section: DesktopSection(label: label ?? "", layout: layout.nonEmpty),
            rawOrdinal: position)
    }
}

struct DesktopRow {
    var type: DesktopType?
    var label, match, layout: String?
    var showNonMatching: Bool?
    var sections: [StagedSection] = []

    /// `match` / `layout` / `show-non-matching` belong to an isolate desktop, which
    /// cannot do without `match`. On a workspace desktop they are ignored, out loud.
    /// Without a usable `type` only section rows get here: the table's rules see to
    /// that.
    func finish(_ entry: inout ConfigSchema.Entry) -> (String, StagedDesktop)? {
        guard Int(entry.name) != nil else {
            entry.report("no mac desktop has a number this large; dropping it")
            return nil
        }
        var meta: DesktopMeta?
        switch type {
        case .isolate:
            guard let match = match.nonEmpty else {
                entry.report("isolate desktop needs a non-empty `match`; dropping it")
                return nil
            }
            meta = DesktopMeta(type: .isolate, label: label ?? "", match: match,
                               layout: layout.nonEmpty,
                               showNonMatching: showNonMatching ?? false)
        case .workspace:
            if match.nonEmpty != nil {
                entry.report("`match` is isolate-only (did you mean "
                    + "`type = \"isolate\"`?) — ignoring it")
            }
            if layout.nonEmpty != nil {
                entry.report("workspace desktop's `layout` belongs on its "
                    + "sections — ignoring it")
            }
            if showNonMatching != nil {
                entry.report("`show-non-matching` is isolate-only — ignoring it")
            }
            meta = DesktopMeta(type: .workspace, label: label ?? "")
        case nil:
            break
        }
        return (entry.name, StagedDesktop(meta: meta, sections: sections))
    }
}

private extension String? {
    var nonEmpty: String? { flatMap { $0.isEmpty ? nil : $0 } }
}

// MARK: - [alias]

/// One `NAME = 'expression'`. Whether the aliases it refers to exist is
/// `FacetConfig.resolveAliases`' question.
func finishAlias(
    _ expression: String, _ entry: inout ConfigSchema.Entry
) -> (String, String)? {
    guard !expression.trimmingCharacters(in: .whitespaces).isEmpty else {
        entry.report("empty expression — an empty filter matches EVERYTHING, so a "
            + "stray `@\(entry.name)` would silently select every window; dropping it")
        return nil
    }
    switch classifyMatchPredicate(expression, aliases: [:]) {
    case .malformed(let error):
        entry.report("the expression does not parse — dropping it\n"
            + error.indentedCaret(in: expression))
        return nil
    case .unknownField(let fields):
        entry.report("\"\(expression)\": unknown field\(fields.count == 1 ? "" : "s") "
            + fields.joined(separator: ", ")
            + " — the alias is valid but matches nothing")
    case .ok, .undefinedAlias, .aliasCycle:
        break
    }
    return (entry.name, expression)
}

extension FacetFilter.ParseError {
    /// Both lines of the caret, indented alike, or the `^` lands a column short.
    func indentedCaret(in expression: String) -> String {
        caret(in: expression)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { "  " + $0 }.joined(separator: "\n")
    }
}
