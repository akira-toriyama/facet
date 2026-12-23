// `facet query` — read-only state. The server writes two files on every
// reconcile (`/tmp/facet-status.json`, `/tmp/facet-query.json`); the client
// reads them, once it knows a server runs: the files outlive the server and
// would describe a dead one.

import CLIKit
import FacetCore
import Foundation

extension FacetApp {

    @MainActor
    static func query(_ inv: CLIKit.Invocation) -> CLIKit.Outcome {
        if let refused = link.requireRunning() { return refused }
        return queryOutcome(verb: inv.verb, filter: inv.value("--filter"))
    }

    /// The query itself, on the files at `statusPath` and `windowsPath`:
    ///   0 — printed
    ///   3 — no file yet (the server has not finished its first reconcile)
    ///   4 — the file does not decode (a server bug)
    static func queryOutcome(verb: String, filter: String? = nil,
                             statusPath: String = StatusSnapshot.defaultPath,
                             windowsPath: String = WindowQuery.defaultPath,
                             configPath: String = FacetConfig.defaultPath) -> CLIKit.Outcome {
        do {
            switch verb {
            case "--status": return .ok(try StatusSnapshot.read(from: statusPath).render())
            case "--tags":
                return .ok(try json(TagQueryEntry.inUse(in: WindowQuery.read(from: windowsPath))))
            case "--windows": 
                return try windowsOutcome(path: windowsPath, filter: filter, configPath: configPath)
            default: preconditionFailure("facet: `query \(verb)` reads nothing")
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .fail(CLIKit.ExitCode.daemonNotRunning,
                         "facet: the server has not written \(error.filePath ?? "its data") yet "
                            + "— try again in a moment")
        } catch {
            return .fail(4, "facet: query data malformed — \(error)\n"
                + "       restart the server (`facet daemon --quit`, then start it again)")
        }
    }

    /// Without `filter`, the file's bytes verbatim after a validating decode
    /// (#223). With it, the matching entries in the same shape, so `jq` sees
    /// no difference.
    ///
    /// A bad filter VALUE warns and exits 0 instead of being a usage error
    /// (#284): a malformed one shows every window, and one that names an
    /// unknown field or alias matches nothing by it.
    private static func windowsOutcome(
        path: String, filter: String?, configPath: String
    ) throws -> CLIKit.Outcome {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let entries = try JSONDecoder().decode([WindowQueryEntry].self, from: data)
        guard let filter else { return .ok(String(decoding: data, as: UTF8.self)) }

        // `[alias]` is read here, by the client: there is no round trip to ask
        // the server, so a query right after a config edit can be ahead of it.
        let config = FacetConfig.load(path: configPath)
        let result = QueryFilter.apply(filter, to: entries, aliases: config.filterAliasConfigs)
        var warnings: [String] = []
        if let caret = result.parseErrorCaret {
            warnings.append("malformed filter, showing every window\n\(caret)")
        }
        if !result.unknownFields.isEmpty {
            warnings.append("unknown field(s) \(result.unknownFields.joined(separator: ", ")) "
                + "match nothing. Known fields: "
                + FacetFilter.knownFields.sorted().joined(separator: ", "))
        }
        if !result.undefinedAliases.isEmpty {
            let names = result.undefinedAliases.map { "@\($0)" }.joined(separator: ", ")
            warnings.append(config.refusal.map { "cannot look up \(names), so they match nothing — \($0)" }
                ?? "undefined alias(es) \(names) match nothing. Define them under [alias] in config.toml")
        }
        if !result.aliasCycles.isEmpty {
            warnings.append("alias cycle \(result.aliasCycles.joined(separator: "; ")): "
                + "the cyclic reference matches nothing")
        }
        var outcome = CLIKit.Outcome.ok(try json(result.entries))
        outcome.stderr = warnings.map { "facet: query --filter: \($0)\n" }.joined()
        return outcome
    }

    /// Pretty-printed with sorted keys, like the server's files.
    private static func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
