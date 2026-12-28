import Testing
@testable import FacetCore

/// The `last error` line of `facet query --status`, through the loads and the
/// commands that write it.
struct LastErrorTests {
    private let good = FacetConfig.load(source: "[grid]\ncols = 6\n")
    private let refused = FacetConfig.load(source: "[theme]\nname = \"terminal\n")

    /// t-f3x9: the line said `(none)`, and only the log had the reason.
    @Test func aRefusedConfigAtLaunchIsTheLastError() throws {
        var last = LastError()
        last.configLoaded(refused, over: nil)
        let text = try #require(last.text)
        // The reason `config --validate` gives, word for word.
        #expect(text.hasPrefix(try #require(refused.refusal)))
        #expect(text.contains("config.toml:2"))
        #expect(text.contains("facet manages no mac desktop until the file is fixed"))
        #expect(text.contains("`facet config --validate`"))
    }

    @Test func aRefusedReloadSaysThatTheConfigInForceStays() throws {
        var last = LastError()
        last.configLoaded(good, over: nil)
        #expect(last.text == nil)
        last.configLoaded(refused, over: good)
        #expect(try #require(last.text).contains("facet keeps the config it had"))
    }

    /// Saved again and still broken: there is no config to keep.
    @Test func aSecondRefusalAfterARefusedLaunchKeepsNothing() throws {
        var last = LastError()
        last.configLoaded(refused, over: nil)
        last.configLoaded(refused, over: refused)
        #expect(try #require(last.text).contains("facet manages no mac desktop"))
    }

    @Test func aRepairedConfigClearsTheReason() {
        var last = LastError()
        last.configLoaded(refused, over: nil)
        last.configLoaded(good, over: refused)
        #expect(last.text == nil)
    }

    /// A command that fails because facet manages nothing must not take away the
    /// reason, and the repair must not take away the command's error.
    @Test func anEventNeitherHidesTheReasonNorGoesWithIt() throws {
        var last = LastError()
        last.configLoaded(refused, over: nil)
        last.record("section --focus 9: out of range", at: "ts")
        let text = try #require(last.text)
        #expect(text.hasPrefix(try #require(refused.refusal)))
        #expect(text.hasSuffix("\n  section --focus 9: out of range at ts"))
        last.configLoaded(good, over: refused)
        #expect(last.text == "section --focus 9: out of range at ts")
    }

    @Test func theNewestEventReplacesTheOneBefore() {
        var last = LastError()
        last.record("first", at: "t1")
        last.record("second", at: "t2")
        #expect(last.text == "second at t2")
        #expect(last.isEvent("second"))
        #expect(!last.isEvent("first"))
    }
}
