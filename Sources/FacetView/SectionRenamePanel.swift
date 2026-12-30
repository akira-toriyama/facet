// Section editor — the inline editor behind a section header's menu: §E
// `Section ▸ Rename` (a workspace header, or an isolate desktop's matched
// header) and t-0020 `Section ▸ Edit match` (an isolate desktop's `match`).
//
// One field, pre-filled and all selected so typing replaces it. The match edit
// adds two things:
//   • validation (t-0020, Option B) — a message row under the field: a syntax
//     error (red) or a predicate that matches nothing (tertiary) blocks Enter
//     and keeps the editor open, so a typo never closes it or clobbers the
//     working match;
//   • the filter-alias picker (t-kywh) — every `[alias]` as a checkbox row.
//     Checked = the alias is a top-level OR term of the field's text. A toggle
//     rewrites the text and applies it LIVE (the isolate desktop re-tiles while
//     the editor stays up); Enter on an unchanged field toggles the highlighted
//     row, on a changed one commits the typed text; Esc just dismisses.
//
// Built from sill parts (t-2d89): the window is a `makeWindowShell` panel
// (`EditPopover`), the content SwiftUI — `ThemedTextFieldView` (the IME edit
// core, driven through its `ThemedTextFieldHandle` when a toggle rewrites the
// text) over a `ThemedListView`. What every gesture does lives in the pure
// `SectionEditState`; this file renders it and carries out its effects.
//
// The panel takes key + IME, so the Controller flips the app to a regular,
// active app around show() / close(); `onClose` fires exactly once on any
// close path.

import AppKit
import Observation
import SwiftUI
import FacetCore
import ThemeKit
import ThemeKitUI

@MainActor
public final class SectionRenamePanel {
    public static let shared = SectionRenamePanel()

    private var popover: EditPopover?
    private var model: SectionEditModel?
    /// The text the field is known to hold (see `TagEditPanel.shownText`).
    private var shownText = ""

    private var onCommitCB: ((String) -> Void)?
    private var onCloseCB: ((_ leavingFacet: Bool) -> Void)?

    public var isOpen: Bool { popover != nil }

    private init() {}

    /// Present the editor anchored at `screenPt` (its TOP edge). `header` is
    /// the §D `index (label)` caption; `initialText` pre-fills the field and is
    /// selected (so typing replaces it). `onCommit` fires with the field text
    /// on Enter (verbatim — the Controller owns the empty-revert and trim
    /// semantics) and on every live alias toggle; `onClose` fires exactly once
    /// on any close path (so the Controller can revert its activation policy /
    /// re-key the tree).
    ///
    /// `validate` opts the panel into validation (the match edit); nil commits
    /// unconditionally (the rename). `aliases` (sorted by the caller) adds the
    /// alias picker when validating; `configMatch` is what an emptied match
    /// falls back to.
    public func show(at screenPt: NSPoint,
                     header: String,
                     initialText: String,
                     palette: ResolvedPalette,
                     onCommit: @escaping (String) -> Void,
                     onClose: @escaping (_ leavingFacet: Bool) -> Void,
                     validate: ((String) -> SectionEditValidation)? = nil,
                     aliases: [String] = [],
                     configMatch: String = "") {
        close()
        onCommitCB = onCommit
        onCloseCB = onClose
        let model = SectionEditModel(
            state: SectionEditState(header: header, initialText: initialText,
                                    validate: validate, aliases: aliases,
                                    configMatch: configMatch),
            palette: palette)
        self.model = model
        shownText = initialText
        let view = SectionEditView(model: model, actions: SectionEditActions(
            typed: { [weak self] in self?.typed($0) },
            returnKey: { [weak self] in self?.apply("return") { $0.returnKey() } },
            escape: { [weak self] in self?.apply("escape") { $0.escape() } },
            move: { [weak self] d in self?.model?.state.move(d) ?? false },
            hover: { [weak self] in self?.model?.state.hover($0) },
            click: { [weak self] i in self?.click(i) },
            height: { [weak self] in self?.popover?.contentHeightChanged($0) }))
        let pop = EditPopover(content: view, anchor: screenPt,
                              outsideClickCloses: { true },
                              isComposing: { model.field.isComposing },
                              onOutsideClick: { SectionRenamePanel.shared.close(leavingFacet: $0) })
        popover = pop
        pop.show()
        let focused = model.field.focus(selectingAll: true)
        log.debug("sectionEdit open (field focused: \(focused))")
    }

    /// Close on any path. Idempotent; fires `onClose` exactly once so the
    /// Controller can revert the activation policy on EVERY close path.
    /// `leavingFacet`: a click that activates another app closed it.
    public func close(leavingFacet: Bool = false) {
        popover?.close()
        popover = nil
        model = nil
        shownText = ""
        onCommitCB = nil
        let cb = onCloseCB
        onCloseCB = nil
        cb?(leavingFacet)
    }

    // MARK: - Gestures

    private func typed(_ text: String) {
        shownText = text
        model?.state.setFieldText(text)
    }

    /// A click on an alias row. While the IME holds marked text the
    /// conversion owns the input, so the click does nothing. The field keeps
    /// focus either way.
    private func click(_ index: Int) {
        guard let model, !model.field.isComposing else { return }
        apply("click") { $0.click(index) }
        model.field.focus()
    }

    /// Run a gesture on the state, then carry out its effect. `name` is only
    /// for the FACET_DEBUG trace.
    private func apply(_ name: String, _ gesture: (inout SectionEditState) -> SectionEditEffect) {
        guard let model else { return }
        let typed = model.state.fieldText
        let effect = gesture(&model.state)
        log.debug("sectionEdit \(name) on \"\(typed)\" → \(effect)")
        syncField()
        switch effect {
        case .none:
            break
        case let .commit(text):
            // Close first: its `onClose` re-keys the tree before the commit
            // re-renders it.
            let cb = onCommitCB
            close()
            cb?(text)
        case let .apply(text):
            onCommitCB?(text)
        case .close:
            close()
        }
    }

    /// Write the state's text into the field when a gesture changed it (an
    /// alias toggle rewrites the match; an emptied match shows the config one).
    private func syncField() {
        guard let model, model.state.fieldText != shownText else { return }
        if model.field.setText(model.state.fieldText, notifying: false) {
            shownText = model.state.fieldText
        }
    }
}

// MARK: - Model

@Observable
@MainActor
final class SectionEditModel {
    var state: SectionEditState
    let palette: ResolvedPalette
    let width: CGFloat

    @ObservationIgnored let field = ThemedTextFieldHandle()
    @ObservationIgnored let checkedGlyph = IconResolver.phosphorImage("check-square", pt: 18)
    @ObservationIgnored let uncheckedGlyph = IconResolver.phosphorImage("square", pt: 18)

    init(state: SectionEditState, palette: ResolvedPalette) {
        self.state = state
        self.palette = palette
        self.width = Self.width(header: state.header, text: state.fieldText, palette: palette)
    }

    /// Fit the prefilled text (a match predicate can run long) and the header,
    /// between 280 and 600: a typical rename keeps 280, a long predicate is
    /// readable without scrolling, and the panel never spans the screen.
    static func width(header: String, text: String, palette: ResolvedPalette) -> CGFloat {
        func w(_ s: String, _ f: NSFont) -> CGFloat {
            (s as NSString).size(withAttributes: [.font: f]).width
        }
        let pad = EditPopoverCard<EmptyView>.padX * 2
        // The field's leading glyph and its insets take about 56pt of its box.
        let fit = max(w(text, palette.uiFont(13, .regular)) + pad + 56,
                      w(header, palette.uiFont(13, .bold)) + pad)
        return min(600, max(280, ceil(fit)))
    }

    /// The alias rows: a checkbox and `@name`, dimmed while the text does not
    /// parse (the message row explains).
    var items: [ListItem<String>] {
        let s = state
        let enabled = s.aliasListEnabled
        return s.aliases.map { name in
            let on = s.isChecked(name)
            return ListItem(id: name, image: on ? checkedGlyph : uncheckedGlyph,
                            primary: "@\(name)", tint: on ? .secondary : .none,
                            isDisabled: !enabled, axChecked: on)
        }
    }
}

// MARK: - View

struct SectionEditActions {
    let typed: (String) -> Void
    let returnKey: () -> Void
    let escape: () -> Void
    let move: (Int) -> Bool
    let hover: (Int) -> Void
    let click: (Int) -> Void
    let height: (CGFloat) -> Void
}

struct SectionEditView: View {
    let model: SectionEditModel
    let actions: SectionEditActions

    static let density: Density = .comfortable

    private var p: ResolvedPalette { model.palette }

    var body: some View {
        EditPopoverCard(palette: p, width: model.width, onHeight: actions.height) {
            // The §D `index (label)` caption, `secondary` like the SECTION menu.
            Text(model.state.header)
                .font(p.swiftUIFont(13, .bold))
                .foregroundStyle(Color(nsColor: p.secondary))
                .lineLimit(1).truncationMode(.tail)
                .frame(height: 18)
            field.padding(.top, 8)
            if model.state.showsAliasList {
                ThemedDividerView(palette: p).padding(.vertical, 4)
                aliasList
            }
        }
    }

    private var field: some View {
        let state = model.state
        let text = Binding<String>(get: { model.state.fieldText }, set: { actions.typed($0) })
        // The match edit always reserves the message row (helper "" when there
        // is nothing to say), so a message never moves the checklist.
        var error: String?
        var helper: String?
        switch state.message {
        case .ok: helper = state.validates ? "" : nil
        case let .warn(m): helper = m
        case let .error(m): error = m
        }
        return ThemedTextFieldView(
            palette: p, variant: .outlined,
            text: text,
            leading: "pencil",
            helper: helper,
            error: error,
            onReturn: { actions.returnKey(); return true },
            onEscape: { actions.escape(); return true },
            onMoveUp: { actions.move(-1) },
            onMoveDown: { actions.move(1) })
            .handle(model.field)
    }

    private var aliasList: some View {
        let state = model.state
        let names = state.aliases
        let highlight = Binding<String?>(
            get: {
                let s = model.state
                return s.aliasListEnabled && s.aliases.indices.contains(s.aliasSelection)
                    ? s.aliases[s.aliasSelection] : nil
            },
            set: { id in
                if let id, let i = names.firstIndex(of: id) { actions.hover(i) }
            })
        var style = ThemedListStyle()
        style.density = Self.density
        style.selectionMode = .none
        style.highlightFollowsHover = true
        style.takesKeyboardFocus = false
        style.roundedSelection = true
        style.showsSelectionAccentBar = false
        style.vendsRowAXElements = true
        let rowHeight = ListMetrics.forDensity(Self.density).singleRow
        return ThemedListView<String>(
            items: model.items,
            highlight: highlight,
            style: style,
            palette: p,
            onActivate: { id in if let i = names.firstIndex(of: id) { actions.click(i) } })
            .frame(height: CGFloat(state.visibleAliasRows) * rowHeight)
    }
}
