import Testing
@testable import FacetView

/// t-2d89: the section editor's behaviour (§E rename, t-0020 match
/// validation, t-kywh alias picker), pinned on its pure state machine. The
/// alias toggle / check SEMANTICS themselves are FacetCore's
/// (`matchTogglingAlias` / `matchCheckedAliases`, `FilterAliasTests`); these
/// pin what the editor does with them.
struct SectionEditStateTests {

    /// The Controller's classifier, reduced: `~~` is a syntax error (the
    /// parser refuses it too), a `bogus` field matches nothing, anything else
    /// is fine.
    private static func validate(_ text: String) -> SectionEditValidation {
        if text.contains("~~") { return .error("syntax") }
        if text.contains("bogus=") { return .warn("unknown field: bogus — matches nothing") }
        return .ok
    }

    private func rename(_ text: String = "2 (code)") -> SectionEditState {
        SectionEditState(header: "2 (code)", initialText: text)
    }

    private func match(_ text: String, aliases: [String] = ["dev", "web"],
                       config: String = "") -> SectionEditState {
        SectionEditState(header: "1 (focus)", initialText: text,
                         validate: Self.validate, aliases: aliases, configMatch: config)
    }

    // MARK: rename

    @Test func renameCommitsWhateverIsTyped() {
        var s = rename()
        #expect(!s.validates && !s.showsAliasList && s.visibleAliasRows == 0)
        s.setFieldText("")
        #expect(s.returnKey() == .commit(""))    // empty = revert, the Controller's call
    }

    @Test func escapeDismisses() {
        #expect(rename().escape() == .close)
    }

    @Test func renameLeavesArrowsToTheField() {
        var s = rename()
        let moved = s.move(1)
        #expect(!moved)
    }

    // MARK: validation

    @Test func errorAndWarningBothBlockCommit() {
        var s = match("@dev")
        s.setFieldText("tag~~x")
        #expect(s.returnKey() == .none)
        #expect(s.message == .error("syntax"))
        s.setFieldText("bogus=x")
        #expect(s.message == .ok)                // typing clears the stale message
        #expect(s.returnKey() == .none)
        #expect(s.message == .warn("unknown field: bogus — matches nothing"))
    }

    @Test func validTextCommits() {
        var s = match("@dev")
        s.setFieldText("app=Safari")
        #expect(s.returnKey() == .commit("app=Safari"))
    }

    @Test func validationWithoutAliasesHasNoChecklist() {
        let s = match("@dev", aliases: [])
        #expect(s.validates && !s.showsAliasList)
    }

    // MARK: alias picker

    @Test func checklistMirrorsTheText() {
        var s = match("@dev")
        #expect(s.isChecked("dev") && !s.isChecked("web"))
        s.setFieldText("@dev or @WEB")
        #expect(s.isChecked("web"))
        s.setFieldText("tag~~x")
        #expect(!s.aliasListEnabled)
    }

    @Test func returnOnAnUnchangedFieldTogglesTheHighlightedAlias() {
        var s = match("@dev")
        let moved = s.move(1)
        #expect(moved)
        #expect(s.returnKey() == .apply("@dev or @web"))
        #expect(s.fieldText == "@dev or @web")
        #expect(s.lastApplied == "@dev or @web")
        #expect(s.isChecked("web"))
    }

    @Test func returnOnAChangedFieldCommits() {
        var s = match("@dev")
        s.setFieldText("@web")
        #expect(s.returnKey() == .commit("@web"))
    }

    @Test func clickTogglesLive() {
        var s = match("@dev or @web")
        #expect(s.click(0) == .apply("@web"))
        #expect(s.aliasSelection == 0)
    }

    @Test func uncheckingTheLastAliasRevertsToTheConfigMatch() {
        var s = match("@dev", config: "app=Mail")
        #expect(s.click(0) == .apply(""))
        #expect(s.fieldText == "app=Mail")
        #expect(s.lastApplied == "app=Mail")
        #expect(s.message == .warn("reverted to the config match"))
    }

    @Test func uncheckingTheLastAliasWithNoConfigMatchLeavesItEmpty() {
        var s = match("@dev")
        #expect(s.click(0) == .apply(""))
        #expect(s.fieldText == "" && s.message == .ok)
    }

    @Test func aToggleOverAnInvalidRemainderShowsTheVerdictAndAppliesNothing() {
        var s = match("bogus=x or @dev")
        #expect(s.click(1) == .none)             // would apply "bogus=x or @dev or @web"
        #expect(s.fieldText == "bogus=x or @dev or @web")
        #expect(s.message == .warn("unknown field: bogus — matches nothing"))
        #expect(s.lastApplied == "bogus=x or @dev")
    }

    @Test func aDimmedChecklistIgnoresClicksAndReturnCommits() {
        var s = match("@dev")
        s.setFieldText("tag~~x")
        #expect(s.click(0) == .none)
        #expect(s.returnKey() == .none)          // committed → blocked by the error
        #expect(s.message == .error("syntax"))
    }

    @Test func moveAndHoverStayOnTheList() {
        var s = match("@dev")
        #expect(s.move(-1) && s.aliasSelection == 0)
        #expect(s.move(5) && s.aliasSelection == 1)
        s.hover(0)
        #expect(s.aliasSelection == 0)
        s.hover(7)
        #expect(s.aliasSelection == 0)
    }

    @Test func visibleAliasRowsCap() {
        let many = (0..<20).map { "a\($0)" }
        #expect(match("", aliases: many).visibleAliasRows == SectionEditState.maxVisibleAliasRows)
        #expect(match("", aliases: ["one"]).visibleAliasRows == 1)
    }
}
