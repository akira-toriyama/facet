import FacetCore
import Foundation
import Testing
@testable import FacetApp

/// The tag editor's Rename and Delete on a name that only `[tags] defined` holds: no
/// window carries it, so the backend has nothing to change. The editor itself stays
/// closed: it would show on the screen of whoever runs the tests.
@MainActor @Suite struct TagVocabularyTests {

    /// Kept for the same reason as in `SectionRenameTargetTests`.
    private static var controllers: [Controller] = []

    private let file = FileManager.default.temporaryDirectory
        .appendingPathComponent("facet-tags-\(UUID().uuidString).toml")

    private func save(_ toml: String) throws { try Data(toml.utf8).write(to: file) }

    private func makeController(_ toml: String) throws -> Controller {
        try save(toml)
        let controller = Controller(backend: IdleBackend(),
                                    config: FacetConfig.load(path: file.path),
                                    configPath: file.path, statusPath: "/dev/null")
        Self.controllers.append(controller)
        return controller
    }

    /// `knownTagNames()` is what the editor lists each time it opens.
    @Test func aReopenedEditorListsTheResult() throws {
        defer { try? FileManager.default.removeItem(at: file) }
        let c = try makeController(#"tags.defined = ["web", "code", "chat"]"#)
        #expect(c.knownTagNames() == ["chat", "code", "web"])
        c.renameTag("web", to: "www")
        #expect(c.knownTagNames() == ["chat", "code", "www"])
        c.deleteTag("chat")
        #expect(c.knownTagNames() == ["code", "www"])
        #expect(c.gatherOverrides().tagVocabulary == ["www", "code"], "config's order")
    }

    /// A tag that only windows carry is not in the vocabulary, so there is nothing to override.
    @Test func aTagOutsideTheVocabularyLeavesItAlone() throws {
        defer { try? FileManager.default.removeItem(at: file) }
        let c = try makeController(#"tags.defined = ["web"]"#)
        c.renameTag("mail", to: "post")
        c.deleteTag("mail")
        #expect(c.definedTagsOverride == nil)
    }

    /// An unrelated save keeps the edit; a hand edit of `defined` wins over it. Otherwise
    /// the next export would write the old edit back over the user's file.
    @Test func aHandEditOfTheListWins() throws {
        defer { try? FileManager.default.removeItem(at: file) }
        let c = try makeController(#"tags.defined = ["web", "code"]"#)
        c.deleteTag("web")
        try save("grid.thumbnail-refresh-seconds = 0\n" + #"tags.defined = ["web", "code"]"#)
        c.reloadConfig()
        #expect(c.knownTagNames() == ["code"])
        try save(#"tags.defined = ["web", "code", "chat"]"#)
        c.reloadConfig()
        #expect(c.knownTagNames() == ["chat", "code", "web"])
    }
}
