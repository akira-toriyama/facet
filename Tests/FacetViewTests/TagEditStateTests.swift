import Testing
@testable import FacetView

/// t-2d89: the tag editor's behaviour, pinned on its pure state machine. Every
/// case here is a gesture the AppKit `TagEditPanel` handled before the move to
/// sill's SwiftUI parts; the panel now only renders this state and carries out
/// the returned effect.
struct TagEditStateTests {

    private func window(_ tags: [String] = ["dev", "web", "Mail"],
                        checked: Set<String> = ["web"]) -> TagEditState {
        TagEditState(mode: .window, allTags: tags, checked: checked)
    }

    private func manage(_ tags: [String] = ["dev", "web", "mail"]) -> TagEditState {
        TagEditState(mode: .manage, allTags: tags)
    }

    // MARK: rows

    @Test func windowRowsCarryChecks() {
        #expect(window().rows == [.tag(name: "dev", checked: false),
                                  .tag(name: "web", checked: true),
                                  .tag(name: "Mail", checked: false)])
    }

    @Test func manageIgnoresChecks() {
        let s = TagEditState(mode: .manage, allTags: ["dev"], checked: ["dev"])
        #expect(s.rows == [.tag(name: "dev", checked: false)])
    }

    @Test func filterIsTrimmedCaseInsensitiveSubstring() {
        var s = window()
        s.setFieldText("  MA ")
        #expect(s.rows.first == .tag(name: "Mail", checked: false))
    }

    @Test func createRowOffersANewNormalisedTag() {
        var s = window()
        s.setFieldText("ops")
        #expect(s.rows == [.create(name: "ops")])
        s.setFieldText("de")
        #expect(s.rows == [.tag(name: "dev", checked: false), .create(name: "de")])
    }

    @Test func noCreateRowForATagInUseOrAnInvalidName() {
        var s = window()
        s.setFieldText("dev")
        #expect(s.rows == [.tag(name: "dev", checked: false)])
        s.setFieldText("   ")
        #expect(!s.rows.contains { if case .create = $0 { return true } else { return false } })
    }

    @Test func manageNeverOffersCreate() {
        var s = manage()
        s.setFieldText("ops")
        #expect(s.rows.isEmpty)
        #expect(s.emptyText == "No tags")
        #expect(s.placeholder == "Filter…")
    }

    @Test func windowTexts() {
        let s = window([])
        #expect(s.emptyText == "Type to create a tag")
        #expect(s.placeholder == "Filter or create…")
    }

    // MARK: height

    @Test func visibleRowsKeyOnTheVocabularyNotTheFilter() {
        var s = window()
        #expect(s.visibleRowCount == 4)          // 3 tags + the create slot
        s.setFieldText("dev")
        #expect(s.visibleRowCount == 4)          // filtering keeps the height
        #expect(window([]).visibleRowCount == 2) // at least one row + create
        #expect(manage([]).visibleRowCount == 1)
    }

    @Test func visibleRowsCap() {
        let many = (0..<30).map { "t\($0)" }
        #expect(window(many).visibleRowCount == TagEditState.maxVisibleRows)
        #expect(manage(many).visibleRowCount == TagEditState.maxVisibleRows)
    }

    // MARK: selection

    @Test func moveStopsAtTheEnds() {
        var s = window()
        s.move(-1)
        #expect(s.selection == 0)
        s.move(5)
        #expect(s.selection == 2)
        #expect(s.selectedRowID == "Mail")
    }

    @Test func hoverMovesTheHighlight() {
        var s = window()
        s.hover(1)
        #expect(s.selectedRowID == "web")
        s.hover(9)                               // off the list: ignored
        #expect(s.selection == 1)
    }

    @Test func filteringClampsTheSelection() {
        var s = window()
        s.move(2)
        s.setFieldText("dev")
        #expect(s.selection == 0)
        s.setFieldText("zzzz")                   // create row only
        #expect(s.selection == 0)
    }

    // MARK: window mode

    @Test func activateTogglesTheTag() {
        var s = window()
        #expect(s.activate(0) == .toggle(name: "dev", on: true))
        #expect(s.checked.contains("dev"))
        #expect(s.activate(1) == .toggle(name: "web", on: false))
        #expect(!s.checked.contains("web"))
        #expect(s.selection == 1)
    }

    @Test func returnActivatesTheHighlightedRow() {
        var s = window()
        s.move(2)
        #expect(s.returnKey() == .toggle(name: "Mail", on: true))
    }

    @Test func createChecksAppendsClearsAndRevealsTheNewTag() {
        var s = window()
        s.setFieldText("Ops")
        #expect(s.activate(0) == .create(name: "Ops"))
        #expect(s.allTags == ["dev", "web", "Mail", "Ops"])
        #expect(s.checked.contains("Ops"))
        #expect(s.fieldText == "" && s.filter == "")
        #expect(s.selectedRowID == "Ops")        // the last row
        #expect(s.visibleRowCount == 5)          // the panel grows by a row
    }

    @Test func escapeCloses() {
        var s = window()
        #expect(s.escape() == .close)
    }

    @Test func windowModeHasNoMenu() {
        var s = window()
        #expect(s.secondaryClick(rowID: "dev") == .none)
    }

    // MARK: manage mode

    @Test func activateOpensTheMenu() {
        var s = manage()
        #expect(s.activate(1) == .openMenu(name: "web"))
        #expect(s.returnKey() == .openMenu(name: "web"))
    }

    @Test func secondaryClickOpensTheMenuOnThatRow() {
        var s = manage()
        #expect(s.secondaryClick(rowID: "mail") == .openMenu(name: "mail"))
        #expect(s.selection == 2)
        #expect(s.secondaryClick(rowID: "nope") == .none)
    }

    @Test func deleteIsImmediate() {
        var s = manage()
        s.move(2)
        #expect(s.delete("mail") == .delete(name: "mail"))
        #expect(s.allTags == ["dev", "web"])
        #expect(s.selection == 1)                // clamped
    }

    @Test func renameFillsTheFieldAndFreezesTheRows() {
        var s = manage()
        s.setFieldText("e")
        let before = s.rows
        s.beginRename("dev")
        #expect(s.renaming == "dev")
        #expect(s.fieldText == "dev")
        s.setFieldText("devops")
        #expect(s.rows == before)                // the field is a name now, not a filter
    }

    @Test func renameCommits() {
        var s = manage()
        s.beginRename("dev")
        s.setFieldText("Build")
        #expect(s.returnKey() == .rename(old: "dev", new: "Build"))
        #expect(s.allTags == ["Build", "web", "mail"])
        #expect(s.renaming == nil && s.fieldText == "" && s.hint == nil)
    }

    @Test func renameRejectsInvalidAndTakenNames() {
        var s = manage()
        s.beginRename("dev")
        s.setFieldText("   ")
        #expect(s.commitRename() == .none)
        #expect(s.hint == "invalid")
        s.setFieldText("web")
        #expect(s.hint == nil)                   // typing clears the hint
        #expect(s.commitRename() == .none)
        #expect(s.hint == "already exists")
        #expect(s.renaming == "dev")             // still editing
    }

    @Test func renameToTheSameNameJustLeaves() {
        var s = manage()
        s.beginRename("dev")
        #expect(s.commitRename() == .none)
        #expect(s.renaming == nil)
        #expect(s.allTags == ["dev", "web", "mail"])
    }

    @Test func escapeLeavesARenameBeforeClosing() {
        var s = manage()
        s.beginRename("dev")
        #expect(s.escape() == .none)
        #expect(s.renaming == nil && s.fieldText == "")
        #expect(s.escape() == .close)
    }

    @Test func noRowActionsDuringARename() {
        var s = manage()
        s.beginRename("dev")
        #expect(s.activate(0) == .none)
        #expect(s.secondaryClick(rowID: "web") == .none)
    }

    @Test func createRowIDCannotCollideWithATag() {
        #expect(TagEditRow.create(name: "dev").id != TagEditRow.tag(name: "dev", checked: false).id)
    }
}
