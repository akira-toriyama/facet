// The tag editor's state machine — what `TagEditPanel` shows and what each
// gesture does, as one value type with no AppKit, no window and no callbacks.
//
// The panel (SwiftUI on sill parts) is a thin skin over this: it renders
// `rows` / `selection` / `hint` / `fieldText`, feeds every gesture in, and
// performs the returned `TagEditEffect` (call the Controller, rewrite the
// field, open the Rename / Delete menu). So every behaviour the AppKit panel
// had is pinned here by `TagEditStateTests`, not by a click.
//
// Two modes (see `TagEditPanel`): WINDOW — the per-window checklist with a
// "+ Create" row; MANAGE — the tag vocabulary, where a row opens Rename /
// Delete and Rename turns the field into an inline editor.

import Foundation
import FacetCore

/// One row of the tag list.
public enum TagEditRow: Equatable, Sendable {
    case tag(name: String, checked: Bool)
    case create(name: String)

    /// The list id — a tag row by its name, the create row by a key no tag can
    /// take (`TagName.normalized` never yields a leading space).
    public var id: String {
        switch self {
        case let .tag(name, _): return name
        case let .create(name): return " create:" + name
        }
    }
}

/// What the panel must do after a gesture. The state has already changed;
/// the effect is the part that leaves it (the backend, the field, a menu).
public enum TagEditEffect: Equatable, Sendable {
    case none
    /// WINDOW: tag `name` on (`true`) or off the window.
    case toggle(name: String, on: Bool)
    /// WINDOW: a new tag, checked on the window. The field is now empty.
    case create(name: String)
    /// MANAGE: open the Rename / Delete menu on `name`.
    case openMenu(name: String)
    /// MANAGE: rename `old` to `new` everywhere. The field is now empty.
    case rename(old: String, new: String)
    /// MANAGE: remove `name` from every window.
    case delete(name: String)
    /// Close the panel (Esc outside a rename).
    case close
}

public struct TagEditState: Equatable, Sendable {
    public enum Mode: Equatable, Sendable { case window, manage }

    /// At most this many rows show before the list scrolls.
    public static let maxVisibleRows = 10

    public let mode: Mode
    /// The tags in use (plus the config vocabulary), in display order.
    public private(set) var allTags: [String]
    /// WINDOW: the tags the window carries. Empty in MANAGE.
    public private(set) var checked: Set<String>
    /// What the field holds: the filter, or the new name during a rename.
    public private(set) var fieldText = ""
    /// The filter the rows were built from. Frozen while a rename is up (the
    /// field holds a name then, not a filter).
    public private(set) var filter = ""
    /// The highlighted row (keyboard and pointer share it).
    public private(set) var selection = 0
    /// MANAGE: the tag being renamed (its old name), nil outside a rename.
    public private(set) var renaming: String?
    /// A short rename verdict ("invalid", "already exists"), cleared by typing.
    public private(set) var hint: String?

    public init(mode: Mode, allTags: [String], checked: Set<String> = []) {
        self.mode = mode
        self.allTags = allTags
        self.checked = mode == .window ? checked : []
    }

    // MARK: - Derived

    /// WINDOW only: a non-empty filter that names a new tag offers "+ Create".
    public var allowsCreate: Bool { mode == .window }

    /// The rows for the current filter: matching tags (case-insensitive
    /// substring of the trimmed filter) and, in WINDOW mode, a Create row when
    /// the filter normalises to a tag not in use.
    public var rows: [TagEditRow] {
        let trimmed = filter.trimmingCharacters(in: .whitespaces)
        let visible = trimmed.isEmpty
            ? allTags
            : allTags.filter { $0.localizedCaseInsensitiveContains(trimmed) }
        var rows: [TagEditRow] = visible.map { .tag(name: $0, checked: checked.contains($0)) }
        if allowsCreate, !trimmed.isEmpty, let norm = TagName.normalized(filter),
           !allTags.contains(norm) {
            rows.append(.create(name: norm))
        }
        return rows
    }

    /// How many row slots the list shows. Keyed on `allTags`, not the filtered
    /// rows, so typing a filter leaves the panel's height steady while a create
    /// or a delete resizes it. WINDOW reserves one slot for the Create row.
    public var visibleRowCount: Int {
        min(max(allTags.count, 1) + (allowsCreate ? 1 : 0), Self.maxVisibleRows)
    }

    /// The quiet line an empty list shows instead of a blank box.
    public var emptyText: String { mode == .manage ? "No tags" : "Type to create a tag" }

    public var placeholder: String { allowsCreate ? "Filter or create…" : "Filter…" }

    /// The selected row's list id, nil when the list is empty.
    public var selectedRowID: String? {
        let r = rows
        return r.indices.contains(selection) ? r[selection].id : nil
    }

    // MARK: - Gestures

    /// The user edited the field.
    public mutating func setFieldText(_ text: String) {
        fieldText = text
        hint = nil
        guard renaming == nil else { return }
        filter = text
        clampSelection()
    }

    /// ↓ / ↑ (and Ctrl-N / Ctrl-P): move the highlight, stopping at the ends.
    public mutating func move(_ delta: Int) {
        let n = rows.count
        guard n > 0 else { return }
        selection = min(max(selection + delta, 0), n - 1)
    }

    /// The pointer entered row `index`: hover and keyboard share the highlight.
    public mutating func hover(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        selection = index
    }

    /// Return outside a rename: act on the highlighted row.
    public mutating func activateSelected() -> TagEditEffect { activate(selection) }

    /// A click on (or Return over) row `index`. WINDOW: toggle the tag, or
    /// create and check a new one. MANAGE: open the Rename / Delete menu.
    public mutating func activate(_ index: Int) -> TagEditEffect {
        let r = rows
        guard renaming == nil, r.indices.contains(index) else { return .none }
        selection = index
        switch r[index] {
        case let .tag(name, _):
            if mode == .manage { return .openMenu(name: name) }
            let on = !checked.contains(name)
            if on { checked.insert(name) } else { checked.remove(name) }
            return .toggle(name: name, on: on)
        case let .create(name):
            checked.insert(name)
            if !allTags.contains(name) { allTags.append(name) }
            fieldText = ""
            filter = ""
            selection = max(rows.count - 1, 0)     // reveal the new tag (appended last)
            return .create(name: name)
        }
    }

    /// Esc: leave a rename, or close the panel.
    public mutating func escape() -> TagEditEffect {
        if renaming != nil { finishRename(); return .none }
        return .close
    }

    /// Return: commit a rename, or act on the highlighted row.
    public mutating func returnKey() -> TagEditEffect {
        if renaming != nil { return commitRename() }
        return activateSelected()
    }

    /// MANAGE: a right-click on a tag row opens its menu (the row becomes the
    /// highlight, as the AppKit panel did). Not a tag row, or WINDOW mode:
    /// nothing.
    public mutating func secondaryClick(rowID: String) -> TagEditEffect {
        guard mode == .manage, renaming == nil,
              let i = rows.firstIndex(where: { $0.id == rowID }),
              case let .tag(name, _) = rows[i] else { return .none }
        selection = i
        return .openMenu(name: name)
    }

    /// MANAGE: the menu's Rename. The field becomes the editor, holding the old
    /// name (the panel selects it all so typing replaces it).
    public mutating func beginRename(_ old: String) {
        guard mode == .manage, allTags.contains(old) else { return }
        renaming = old
        hint = nil
        fieldText = old
    }

    /// MANAGE: commit the rename typed in the field. An invalid name or one
    /// already in use keeps the editor open with a hint; the old name again
    /// just leaves the rename.
    public mutating func commitRename() -> TagEditEffect {
        guard let old = renaming else { return .none }
        guard let new = TagName.normalized(fieldText) else { hint = "invalid"; return .none }
        if new == old { finishRename(); return .none }
        if allTags.contains(new) { hint = "already exists"; return .none }
        if let i = allTags.firstIndex(of: old) { allTags[i] = new }
        finishRename()
        return .rename(old: old, new: new)
    }

    /// MANAGE: the menu's Delete. Immediate, no confirmation — the pick is the
    /// deliberate act.
    public mutating func delete(_ name: String) -> TagEditEffect {
        guard mode == .manage, allTags.contains(name) else { return .none }
        allTags.removeAll { $0 == name }
        clampSelection()
        return .delete(name: name)
    }

    // MARK: - Internals

    private mutating func finishRename() {
        renaming = nil
        hint = nil
        fieldText = ""
        filter = ""
        clampSelection()
    }

    private mutating func clampSelection() {
        let n = rows.count
        selection = n == 0 ? 0 : min(max(selection, 0), n - 1)
    }
}
