// The section editor's state machine — the §E header "Rename" and the
// isolate desktop's "Edit match" (`SectionRenamePanel`), as one value type
// with no AppKit, no window and no callbacks of its own.
//
// The panel (SwiftUI on sill parts) renders `fieldText` / `message` / the
// alias checklist, feeds every gesture in, and performs the returned
// `SectionEditEffect`. Every behaviour of the AppKit panel is pinned here by
// `SectionEditStateTests`.

import Foundation
import FacetCore

/// t-0020 (Option B): the verdict on the edited text. Both non-`.ok` cases
/// BLOCK a commit (the panel stays open), differing only in tint:
///   • `.ok` — commit (an empty predicate is `.ok` → the revert gesture).
///   • `.warn(msg)` — a SOFT mistake: valid syntax that matches nothing (an
///     unknown field, an undefined alias). Shown in `tertiary`.
///   • `.error(msg)` — a hard SYNTAX error. Shown in `error` (red).
/// The rename panel passes no validator, so it always commits. The Controller
/// builds this from `classifyMatchPredicate` (runtime `--match` is strict — a
/// typo is a loud reject; config stays soft / degrade-don't-crash).
public enum SectionEditValidation: Equatable, Sendable {
    case ok
    case warn(String)
    case error(String)
}

/// What the panel must do after a gesture.
public enum SectionEditEffect: Equatable, Sendable {
    case none
    /// Close the panel, then hand `text` to the commit callback (Enter on a
    /// valid edit). Close first: the Controller's close path re-keys the tree
    /// before the commit re-renders it.
    case commit(String)
    /// Hand `text` to the commit callback and STAY open (an alias toggle
    /// applies live — the isolate desktop re-tiles on every toggle).
    case apply(String)
    /// Close without committing (Esc).
    case close
}

public struct SectionEditState {
    /// At most this many alias rows show before the checklist scrolls.
    public static let maxVisibleAliasRows = 8

    /// The §D `index (label)` caption the header shows.
    public let header: String
    /// The `[alias]` names offered as checkboxes (match edit only; sorted by
    /// the caller). Empty for the rename panel.
    public let aliases: [String]
    /// The config `match` this desktop falls back to when the override is
    /// cleared (empty for the rename panel) — the checklist's uncheck-all floor.
    public let configMatch: String
    /// nil (the rename panel) commits unconditionally.
    private let validate: ((String) -> SectionEditValidation)?

    /// The field's text.
    public private(set) var fieldText: String
    /// The text last applied through the commit callback (seeded with the
    /// prefill — the already-effective match). Return is dual-role: a field
    /// that differs from it commits the typed text; an unchanged one toggles
    /// the highlighted alias.
    public private(set) var lastApplied: String
    /// The message row: a blocking error (red), a soft warning (tertiary), or
    /// nothing (`.ok`).
    public private(set) var message: SectionEditValidation = .ok
    /// The highlighted alias row (keyboard and pointer share it).
    public private(set) var aliasSelection = 0

    public init(header: String, initialText: String,
                validate: ((String) -> SectionEditValidation)? = nil,
                aliases: [String] = [], configMatch: String = "") {
        self.header = header
        self.fieldText = initialText
        self.lastApplied = initialText
        self.validate = validate
        self.aliases = aliases
        self.configMatch = configMatch
    }

    // MARK: - Derived

    /// The panel validates its text (the match edit) and so reserves a message row.
    public var validates: Bool { validate != nil }

    /// The alias checklist shows: a match edit with at least one `[alias]`.
    public var showsAliasList: Bool { validates && !aliases.isEmpty }

    /// How many alias row slots the checklist shows (0 without a checklist).
    public var visibleAliasRows: Int {
        showsAliasList ? min(max(aliases.count, 1), Self.maxVisibleAliasRows) : 0
    }

    /// The aliases (lowercased) the field's text checks — each top-level OR
    /// term that is a bare `@name`. nil = the text does not parse.
    public var checkedAliases: Set<String>? { matchCheckedAliases(fieldText) }

    /// The checklist takes picks only while the text parses; otherwise it dims
    /// and the message row explains.
    public var aliasListEnabled: Bool { checkedAliases != nil }

    /// `name` is checked in the checklist.
    public func isChecked(_ name: String) -> Bool {
        checkedAliases?.contains(name.lowercased()) ?? false
    }

    // MARK: - Gestures

    /// The user edited the field: the checklist follows the text, and a stale
    /// message from the last rejected commit clears.
    public mutating func setFieldText(_ text: String) {
        fieldText = text
        message = .ok
    }

    /// Return: commit a changed field, or toggle the highlighted alias when the
    /// field still holds what was last applied.
    public mutating func returnKey() -> SectionEditEffect {
        if showsAliasList, aliasListEnabled, fieldText == lastApplied {
            return toggleAlias(aliasSelection)
        }
        return commit()
    }

    /// Esc: dismiss. Alias toggles already applied; there is nothing to revert.
    public func escape() -> SectionEditEffect { .close }

    /// ↓ / ↑ (and Ctrl-N / Ctrl-P) over the checklist. Returns false when
    /// there is no checklist, so the key stays with the field.
    public mutating func move(_ delta: Int) -> Bool {
        guard showsAliasList else { return false }
        aliasSelection = min(max(aliasSelection + delta, 0), aliases.count - 1)
        return true
    }

    /// The pointer entered alias row `index`.
    public mutating func hover(_ index: Int) {
        guard aliases.indices.contains(index) else { return }
        aliasSelection = index
    }

    /// A click on alias row `index`. A dimmed checklist (unparseable text)
    /// ignores it.
    public mutating func click(_ index: Int) -> SectionEditEffect {
        guard aliasListEnabled else { return .none }
        return toggleAlias(index)
    }

    // MARK: - Internals

    /// Validate, then commit and close. A warning or an error keeps the panel
    /// open with the message shown.
    private mutating func commit() -> SectionEditEffect {
        if let validate {
            let verdict = validate(fieldText)
            guard verdict == .ok else { message = verdict; return .none }
        }
        return .commit(fieldText)
    }

    /// Toggle alias `index` as a top-level OR term of the field's text (other
    /// terms survive) and apply the result live. Unparseable text refuses.
    private mutating func toggleAlias(_ index: Int) -> SectionEditEffect {
        guard showsAliasList, aliases.indices.contains(index) else { return .none }
        aliasSelection = index
        guard let toggled = matchTogglingAlias(fieldText, name: aliases[index]) else {
            message = .error("fix the predicate first — it does not parse")
            return .none
        }
        fieldText = toggled
        return applyLive(toggled)
    }

    /// The commit route WITHOUT closing. Applying `""` (uncheck-all) drops the
    /// override, so the config match takes over: the field and the checks
    /// re-sync to it, and the message says so — the checklist never shows
    /// "nothing selected" while the config match keeps tiling.
    private mutating func applyLive(_ text: String) -> SectionEditEffect {
        if let validate {
            let verdict = validate(text)
            guard verdict == .ok else { message = verdict; return .none }
        }
        lastApplied = text
        if text.isEmpty, !configMatch.isEmpty {
            fieldText = configMatch
            lastApplied = configMatch
            message = .warn("reverted to the config match")
        } else {
            message = .ok
        }
        return .apply(text)
    }
}
