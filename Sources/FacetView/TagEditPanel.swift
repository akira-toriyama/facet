// Tag-edit panel — per-window checklist (R10) + tag-manage mode (`t`, R11/C1).
//
// Two modes share this one UI:
//
//   • WINDOW mode (`show`, R10) — the per-window checklist opened from the
//     ops-menu "Tag" item. Header = the window's app icon + name / title; rows
//     are checkboxes (checked = this window carries the tag); a "+ Create" row
//     auto-vivifies + checks a new tag. Toggling calls `onToggle(name, wantOn)`.
//
//   • MANAGE mode (`showManage`, the `t` key, R11/C1) — tag-VOCABULARY editing
//     not tied to a window. Header = "Tags"; rows are tag names (no checkbox);
//     Return / click / right-click on a row → a themed `PopupMenu` [Rename,
//     Delete]. Rename turns the filter field into an inline editor; Delete is
//     immediate (no confirm). NO "+ Create": under the free-form `Set<String>`
//     model a tag exists only while a window carries it, so creating a tag is
//     the WINDOW mode's job (tagging a window) — an orphan vocabulary entry
//     would just vanish on the next reconcile.
//
// Built from sill parts (t-2d89): the window is a `makeWindowShell` panel
// (`EditPopover`), the content SwiftUI — `ThemedTextFieldView` (the IME edit
// core, driven through its `ThemedTextFieldHandle` when the panel rewrites the
// field) over a `ThemedListView`. What every gesture does lives in the pure
// `TagEditState`; this file renders it and carries out its effects.
//
// The panel takes key + IME, so the Controller flips the app to a regular,
// active app around show() / close() (the activation-policy dance the tree
// panel already uses for keyboard nav). `onClose` fires exactly once on any
// close path so the Controller can undo it.

import AppKit
import Observation
import SwiftUI
import FacetCore
import ThemeKit
import ThemeKitUI

@MainActor
public final class TagEditPanel {
    public static let shared = TagEditPanel()

    private var popover: EditPopover?
    private var model: TagEditModel?
    /// The text the field is known to hold — what the user typed last, or what
    /// the panel last wrote. A gesture that changes `state.fieldText` rewrites
    /// the field only when the two differ.
    private var shownText = ""

    private var onToggle: ((String, Bool) -> Void)?
    private var onCreate: ((String) -> Void)?
    private var onRename: ((String, String) -> Void)?
    private var onDelete: ((String) -> Void)?
    private var onCloseCB: (() -> Void)?

    public var isOpen: Bool { popover != nil }

    private init() {}

    /// WINDOW mode (R10): the per-window checklist anchored at `screenPt`.
    /// `allTags` is the union of tags currently in use; `checkedTags` is the
    /// target window's own tags.
    public func show(at screenPt: NSPoint,
                     appName: String,
                     title: String,
                     pid: Int,
                     allTags: [String],
                     checkedTags: Set<String>,
                     palette: ResolvedPalette,
                     onToggle: @escaping (String, Bool) -> Void,
                     onCreate: @escaping (String) -> Void,
                     onClose: @escaping () -> Void) {
        close()
        self.onToggle = onToggle
        self.onCreate = onCreate
        self.onCloseCB = onClose
        let icon = pid == 0 ? nil : AppIcons.icon(forPID: pid)
        present(TagEditModel(
            state: TagEditState(mode: .window, allTags: allTags, checked: checkedTags),
            palette: palette, appName: appName, title: title, icon: icon), at: screenPt)
    }

    /// MANAGE mode (`t`, R11/C1): tag-vocabulary editing, no window target.
    /// Rows are the tags currently in use; Return / click / right-click a row →
    /// [Rename, Delete]. No "+ Create".
    public func showManage(at screenPt: NSPoint,
                           allTags: [String],
                           palette: ResolvedPalette,
                           onRename: @escaping (String, String) -> Void,
                           onDelete: @escaping (String) -> Void,
                           onClose: @escaping () -> Void) {
        close()
        self.onRename = onRename
        self.onDelete = onDelete
        self.onCloseCB = onClose
        present(TagEditModel(
            state: TagEditState(mode: .manage, allTags: allTags),
            palette: palette, appName: "", title: "", icon: nil), at: screenPt)
    }

    /// Close on any path. Idempotent; fires `onClose` exactly once so the
    /// Controller can revert the activation policy on EVERY close path.
    public func close() {
        popover?.close()
        popover = nil
        model = nil
        shownText = ""
        onToggle = nil; onCreate = nil; onRename = nil; onDelete = nil
        let cb = onCloseCB
        onCloseCB = nil
        cb?()
    }

    // MARK: - Presenting

    private func present(_ model: TagEditModel, at anchor: NSPoint) {
        self.model = model
        shownText = model.state.fieldText
        let view = TagEditView(model: model, actions: TagEditActions(
            typed: { [weak self] in self?.typed($0) },
            returnKey: { [weak self] in self?.apply("return") { $0.returnKey() } },
            escape: { [weak self] in self?.apply("escape") { $0.escape() } },
            move: { [weak self] d in self?.move(d) ?? false },
            hover: { [weak self] in self?.model?.state.hover($0) },
            click: { [weak self] i in self?.click(i) },
            secondaryClick: { [weak self] id in self?.apply("secondary click") { $0.secondaryClick(rowID: id) } },
            height: { [weak self] in self?.popover?.contentHeightChanged($0) }))
        let pop = EditPopover(
            content: view, anchor: anchor,
            // A [Rename, Delete] menu is up: its own monitors own the click.
            outsideClickCloses: { !PopupMenu.shared.isOpen },
            onOutsideClick: { TagEditPanel.shared.close() })
        popover = pop
        pop.show()
        let focused = model.field.focus()
        log.debug("tagEdit open (field focused: \(focused))")
    }

    // MARK: - Gestures

    private func typed(_ text: String) {
        shownText = text
        model?.state.setFieldText(text)
    }

    /// ↑↓ / Ctrl-N/P. During a rename they belong to the field.
    private func move(_ delta: Int) -> Bool {
        guard let model, model.state.renaming == nil else { return false }
        model.state.move(delta)
        return true
    }

    /// A click on a row. While the IME holds marked text the conversion owns
    /// the input — the click does nothing rather than act on a half-typed
    /// filter. The field keeps focus either way.
    private func click(_ index: Int) {
        guard let model, !model.field.isComposing else { return }
        apply("click") { $0.activate(index) }
        model.field.focus()
    }

    /// Run a gesture on the state, then carry out its effect. `name` is only
    /// for the FACET_DEBUG trace.
    private func apply(_ name: String, _ gesture: (inout TagEditState) -> TagEditEffect) {
        guard let model else { return }
        let typed = model.state.fieldText
        let effect = gesture(&model.state)
        log.debug("tagEdit \(name) on \"\(typed)\" → \(effect)"
                  + (model.state.renaming.map { " (renaming \($0))" } ?? ""))
        syncField()
        switch effect {
        case .none: break
        case let .toggle(name, on): onToggle?(name, on)
        case let .create(name): onCreate?(name)
        case let .openMenu(name): openMenu(for: name)
        case let .rename(old, new): onRename?(old, new)
        case let .delete(name): onDelete?(name)
        case .close: close()
        }
    }

    /// Write the state's field text into the field when a gesture changed it
    /// (create clears the filter; a rename fills and clears the editor).
    private func syncField() {
        guard let model, model.state.fieldText != shownText else { return }
        if model.field.setText(model.state.fieldText, notifying: false) {
            shownText = model.state.fieldText
        }
    }

    // MARK: - Manage: context menu / rename

    /// Open the themed [Rename, Delete] menu for `name`, anchored at its row.
    /// While it is up, its monitors own keys and clicks (the outside-click
    /// guard above, and the menu swallowing every key).
    private func openMenu(for name: String) {
        guard let model, let popover else { return }
        let row = model.rowRects[name] ?? .zero
        let anchor = popover.screenPoint(fromContent: CGPoint(
            x: model.listFrame.minX + row.minX + 24,
            y: model.listFrame.minY + row.minY))
        let p = model.palette
        PopupMenu.shared.show(at: anchor,
                              header: "#\(name)",
                              items: ["Rename", "Delete"],
                              checkedIndex: nil,
                              palette: p,
                              rowTints: [p.secondary, p.secondary],
                              headerTint: p.secondary) { [weak self] idx in
            guard let self else { return }
            if idx == 0 { self.beginRename(name) } else { self.apply("menu delete") { $0.delete(name) } }
        }
    }

    /// The field becomes the rename editor, holding the old name all selected
    /// so typing replaces it.
    private func beginRename(_ old: String) {
        guard let model else { return }
        model.state.beginRename(old)
        syncField()
        let focused = model.field.focus(selectingAll: true)
        log.debug("tagEdit menu rename → editing \(old) (field focused: \(focused))")
    }
}

// MARK: - Model

/// What the view renders. `state` is the only thing that changes after show.
@Observable
@MainActor
final class TagEditModel {
    var state: TagEditState
    let palette: ResolvedPalette
    let appName: String
    let title: String
    let icon: NSImage?
    let width: CGFloat

    /// The imperative seam into the field (rewrite, select-all, IME state).
    @ObservationIgnored let field = ThemedTextFieldHandle()
    /// Row frames in the list's viewport, and the list's frame in the card —
    /// where a row's menu anchors. Written by the view, never rendered.
    @ObservationIgnored var rowRects: [String: CGRect] = [:]
    @ObservationIgnored var listFrame: CGRect = .zero

    @ObservationIgnored let checkedGlyph = IconResolver.phosphorImage("check-square", pt: 18)
    @ObservationIgnored let uncheckedGlyph = IconResolver.phosphorImage("square", pt: 18)
    @ObservationIgnored let tagGlyph = IconResolver.phosphorImage("tag", pt: 18)
    @ObservationIgnored let createGlyph = IconResolver.phosphorImage("plus", pt: 18)

    init(state: TagEditState, palette: ResolvedPalette,
         appName: String, title: String, icon: NSImage?) {
        self.state = state
        self.palette = palette
        self.appName = appName
        self.title = title
        self.icon = icon
        self.width = Self.width(state: state, appName: appName, title: title,
                                hasIcon: icon != nil, palette: palette)
    }

    /// The list rows for the current state.
    var items: [ListItem<String>] {
        state.rows.map { row in
            switch row {
            case let .tag(name, checked) where state.mode == .window:
                return ListItem(id: row.id, image: checked ? checkedGlyph : uncheckedGlyph,
                                primary: name, tint: checked ? .secondary : .none,
                                axChecked: checked)
            case let .tag(name, _):
                return ListItem(id: row.id, image: tagGlyph, primary: name)
            case let .create(name):
                return ListItem(id: row.id, image: createGlyph,
                                primary: "Create \"#\(name)\"", tint: .secondary)
            }
        }
    }

    /// Fit the header and the longest tag, between 240 and 420.
    static func width(state: TagEditState, appName: String, title: String,
                      hasIcon: Bool, palette: ResolvedPalette) -> CGFloat {
        func w(_ s: String, _ f: NSFont) -> CGFloat {
            (s as NSString).size(withAttributes: [.font: f]).width
        }
        var width: CGFloat
        if state.mode == .manage {
            width = w("Tags", palette.uiFont(13, .bold))
        } else {
            width = max(w(appName, palette.uiFont(13, .semibold)),
                        w(title, palette.uiFont(11, .regular)))
                + (hasIcon ? TagEditView.iconSize + 8 : 0)
        }
        let rowFont = palette.uiFont(13, .regular)
        let rowLead = ListMetrics.forDensity(TagEditView.density).textXOrigin
        for t in state.allTags {
            width = max(width, w(t, rowFont) + rowLead + 12)
        }
        return min(max(width + EditPopoverCard<EmptyView>.padX * 2, 240), 420)
    }
}

// MARK: - View

struct TagEditActions {
    let typed: (String) -> Void
    let returnKey: () -> Void
    let escape: () -> Void
    let move: (Int) -> Bool
    let hover: (Int) -> Void
    let click: (Int) -> Void
    let secondaryClick: (String) -> Void
    let height: (CGFloat) -> Void
}

struct TagEditView: View {
    let model: TagEditModel
    let actions: TagEditActions

    static let iconSize: CGFloat = 28
    static let density: Density = .comfortable

    private var p: ResolvedPalette { model.palette }
    private var rowHeight: CGFloat { ListMetrics.forDensity(Self.density).singleRow }

    var body: some View {
        EditPopoverCard(palette: p, width: model.width, onHeight: actions.height) {
            header
            field.padding(.top, 8)
            ThemedDividerView(palette: p).padding(.vertical, 4)
            list
        }
    }

    // MARK: header

    @ViewBuilder private var header: some View {
        if model.state.mode == .manage || model.icon == nil {
            // Compact title — manage "Tags" (secondary, names the vocabulary)
            // or the window's app name when no icon resolved.
            let manage = model.state.mode == .manage
            Text(manage ? "Tags" : model.appName)
                .font(p.swiftUIFont(13, manage ? .bold : .semibold))
                .foregroundStyle(Color(nsColor: manage ? p.secondary : p.foreground))
                .lineLimit(1).truncationMode(.tail)
                .frame(height: 24)
        } else {
            // Mirror the tree window row: app icon + app name / title.
            HStack(spacing: 8) {
                if let icon = model.icon {
                    Image(nsImage: icon).resizable().interpolation(.high)
                        .frame(width: Self.iconSize, height: Self.iconSize)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.appName)
                        .font(p.swiftUIFont(13, .semibold))
                        .foregroundStyle(Color(nsColor: p.foreground))
                    if !model.title.isEmpty {
                        Text(model.title)
                            .font(p.swiftUIFont(11))
                            .foregroundStyle(Color(nsColor: p.muted))
                    }
                }
                .lineLimit(1).truncationMode(.tail)
            }
            .frame(height: 40)
        }
    }

    // MARK: field

    private var field: some View {
        let state = model.state
        let text = Binding<String>(get: { model.state.fieldText }, set: { actions.typed($0) })
        return ThemedTextFieldView(
            palette: p, variant: .outlined,
            placeholder: state.placeholder,
            text: text,
            // `pencil` while the field is the rename editor, else the filter glass.
            leading: state.renaming == nil ? "magnifying-glass" : "pencil",
            error: state.hint,
            onReturn: { actions.returnKey(); return true },
            onEscape: { actions.escape(); return true },
            onMoveUp: { actions.move(-1) },
            onMoveDown: { actions.move(1) })
            .handle(model.field)
    }

    // MARK: list

    @ViewBuilder private var list: some View {
        let state = model.state
        let height = CGFloat(state.visibleRowCount) * rowHeight
        if state.rows.isEmpty {
            // An empty list says why, instead of a blank box.
            Text(state.emptyText)
                .font(p.swiftUIFont(12))
                .foregroundStyle(Color(nsColor: p.muted))
                .padding(.leading, ListMetrics.forDensity(Self.density).leadingInset)
                .padding(.top, 6)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        } else {
            rows
                .frame(height: height)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named(EditPopoverSpace.name))
                } action: { model.listFrame = $0 }
        }
    }

    private var rows: ThemedListView<String> {
        let state = model.state
        let ids = state.rows.map(\.id)
        let highlight = Binding<String?>(
            get: { model.state.selectedRowID },
            set: { id in
                if let id, let i = ids.firstIndex(of: id) { actions.hover(i) }
            })
        var style = ThemedListStyle()
        style.density = Self.density
        style.selectionMode = .none              // rows act; nothing stays selected
        style.highlightFollowsHover = true       // hover and keys share one highlight
        style.takesKeyboardFocus = false         // the field keeps the keys
        style.roundedSelection = true
        style.showsSelectionAccentBar = false
        style.vendsRowAXElements = true
        let view = ThemedListView<String>(
            items: model.items,
            highlight: highlight,
            style: style,
            palette: p,
            onActivate: { id in if let i = ids.firstIndex(of: id) { actions.click(i) } },
            // FACET_DEBUG only: a right-click reports on the row the pointer is
            // over, so the trace shows which row that was when one opens nothing.
            // `t=` is seconds since boot, the clock of the mouse-down's `t=`.
            onHover: { id in
                guard log.debugEnabled else { return }
                log.debug("tagEdit pointer over \(id ?? "no row") at \(NSEvent.mouseLocation) "
                          + "t=\(String(format: "%.3f", ProcessInfo.processInfo.systemUptime))")
            },
            onRowRects: { model.rowRects = $0 })
        // Manage only: right-click a tag row opens its Rename / Delete menu.
        return state.mode == .manage ? view.onSecondaryClick { id, _ in actions.secondaryClick(id) } : view
    }
}
