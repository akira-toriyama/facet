import CLIKit
import FacetCore
import Foundation
import Testing
@testable import FacetApp

/// The verbs that read a file in the client: `query` on the server's two JSON
/// files, `config --validate` on config.toml.
@Suite struct ClientFileTests {

    private func inTempDir(_ body: (URL) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("facet-client-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(dir)
    }

    // MARK: - query

    @Test(arguments: ["--status", "--tags", "--windows"])
    func aQueryBeforeTheFirstWriteExits3(verb: String) throws {
        try inTempDir { dir in
            let out = FacetApp.queryOutcome(verb: verb, statusPath: dir.path + "/s.json",
                                            windowsPath: dir.path + "/w.json")
            #expect(out.exitCode == 3)
            #expect(out.stderr.contains("has not written"))
        }
    }

    @Test(arguments: ["--status", "--tags", "--windows"])
    func aFileThatDoesNotDecodeExits4(verb: String) throws {
        try inTempDir { dir in
            let file = dir.appendingPathComponent("bad.json")
            try Data("{".utf8).write(to: file)
            let out = FacetApp.queryOutcome(verb: verb, statusPath: file.path, windowsPath: file.path)
            #expect(out.exitCode == 4)
            #expect(out.stdout.isEmpty)
        }
    }

    @Test func windowsPrintsTheFileVerbatim() throws {
        try inTempDir { dir in
            let file = dir.appendingPathComponent("w.json")
            try Data("[ ]".utf8).write(to: file)
            let out = FacetApp.queryOutcome(verb: "--windows", windowsPath: file.path)
            #expect(out == .ok("[ ]"))
        }
    }

    /// The printed shape, read off the file `--windows` prints: a status file
    /// is not needed.
    @Test func tagsPrintsOneObjectPerTagFromTheWindowsFile() throws {
        func window(_ id: Int, _ tags: [String]) -> WindowQueryEntry {
            WindowQueryEntry(
                id: id, pid: 1, app: "x", title: "", bundleId: nil, desktop: 1, frame: nil,
                onscreen: true, focused: false,
                facet: .init(
                    workspace: "", workspaceIndex: 1, tags: tags, floating: false, sticky: false,
                    master: false, parked: false, mark: nil, scratchpad: nil))
        }
        func printed(_ windows: [WindowQueryEntry], in dir: URL) throws -> NSArray? {
            let path = dir.path + "/w.json"
            try WindowQuery.write(windows, to: path)
            let out = FacetApp.queryOutcome(
                verb: "--tags", statusPath: dir.path + "/none.json", windowsPath: path)
            #expect(out.exitCode == 0, "\(out.stderr)")
            return try JSONSerialization.jsonObject(with: Data(out.stdout.utf8)) as? NSArray
        }
        try inTempDir { dir in
            let tagged = try printed([window(1, ["190", "web"]), window(2, ["190"])], in: dir)
            #expect(tagged == [["name": "190", "windows": 2], ["name": "web", "windows": 1]])
            let untagged = try printed([window(1, [])], in: dir)
            #expect(untagged == [])
        }
    }

    /// A bad filter VALUE warns and still prints: not a usage error (#284).
    @Test(arguments: [("app=", "malformed filter"), ("nosuch=1", "unknown field(s) nosuch")])
    func aBadFilterWarnsAndExits0(filter: String, warning: String) throws {
        try inTempDir { dir in
            let file = dir.appendingPathComponent("w.json")
            try Data("[]".utf8).write(to: file)
            let out = FacetApp.queryOutcome(verb: "--windows", filter: filter, windowsPath: file.path)
            #expect(out.exitCode == 0)
            #expect(!out.stdout.isEmpty)
            #expect(out.stderr.hasPrefix("facet: query --filter: \(warning)"), "\(out.stderr)")
        }
    }

    /// While config.toml is broken its aliases are unknown, not missing: the user has
    /// to mend the file, not to define the alias.
    @Test func anAliasOfABrokenConfigIsNotCalledUndefined() throws {
        try inTempDir { dir in
            let windows = dir.appendingPathComponent("w.json")
            try Data("[]".utf8).write(to: windows)
            let config = dir.appendingPathComponent("config.toml")
            func ask() -> (query: String, match: String) {
                var refused = ""
                do {
                    _ = try FacetApp.matchPredicate("@web", "--match", configPath: config.path)
                } catch {
                    refused = error.message
                }
                return (FacetApp.queryOutcome(verb: "--windows", filter: "@web",
                                              windowsPath: windows.path,
                                              configPath: config.path).stderr, refused)
            }
            try Data("[alias]\nweb = 'app=Safari\n".utf8).write(to: config)
            let broken = ask()
            #expect(broken.query.contains("cannot look up @web, so they match nothing — not valid TOML (config.toml:2)"), "\(broken)")
            #expect(broken.match.contains("--match: cannot look up @web — not valid TOML (config.toml:2)"), "\(broken)")
            try Data("[alias]\n".utf8).write(to: config)
            let empty = ask()
            #expect(empty.query.contains("undefined alias(es) @web match nothing"), "\(empty)")
            #expect(empty.match.contains("--match: no such [alias] entry: @web"), "\(empty)")
        }
    }

    // MARK: - config --validate

    /// 0 or 1, never 2: a file that cannot be read or parsed is a failed
    /// check, not a usage error.
    @Test(arguments: [
        ("", 0, "config valid"),
        ("[grid]\nbogus-key = 1\n", 1, "bogus-key"),
        ("[gird]\n", 1, "gird (config.toml:1:1): unknown table 'gird'"),
        ("[tree]\npos-x = 1\n", 0, "warning: tree: `pos-x`"),
        ("[grid\n", 1, "not valid TOML (config.toml:1)"),
        ("[config]\nexport-path = \"config.toml\"\n", 1, "is config.toml itself"),
        ("[desktop.1]\nlabel = \"Web\"\n", 1, "'label' requires 'type'"),
    ] as [(String, Int32, String)])
    func validateExits0Or1(source: String, code: Int32, says: String) throws {
        try inTempDir { dir in
            let file = dir.appendingPathComponent("config.toml")
            try Data(source.utf8).write(to: file)
            let out = FacetApp.validateConfig(path: file.path)
            #expect(out.exitCode == code)
            #expect(out.stderr.contains(says), "\(out.stderr)")
        }
    }

    @Test func validateCannotReadExits1AndAMissingFileIsValid() throws {
        try inTempDir { dir in
            let notUTF8 = dir.appendingPathComponent("latin1.toml")
            try Data([0xff, 0xfe, 0x00, 0xd8]).write(to: notUTF8)
            #expect(FacetApp.validateConfig(path: notUTF8.path).exitCode == 1)
            #expect(FacetApp.validateConfig(path: dir.path + "/none.toml").exitCode == 0)
        }
    }
}
