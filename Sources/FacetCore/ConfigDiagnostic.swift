// One thing the user should be told about config.toml.
//
// `FacetConfig.diagnostics` holds them all: sill's reports (an unknown key, a value
// that is not used as written, a row that lacks a key) and what only facet can judge
// (a `match` that names an alias that does not exist, two tables for one mac desktop).
//
// SEVERITY IS DATA, not control flow. The decode classifies; each CONSUMER decides
// what to do:
//   • the daemon (`Controller.logConfigDiagnostics`) LOGS every severity and never
//     refuses to start over one.
//   • `facet config --validate` promotes `.error` to **exit 1** — it is the tool
//     whose entire job is answering "what will facet do with this file?".

/// One report about config.toml — see the file header.
public struct ConfigDiagnostic: Sendable, Equatable {
    public enum Severity: String, Sendable, Equatable {
        /// facet does not run on what the user wrote: a block is gone, a value has
        /// its default or its nearest bound, a key means nothing.
        case error
        /// facet took the block, but part of it can have no effect.
        case warning
    }

    public let severity: Severity
    /// For the user, with the place it is about: `grid.cols (config.toml:2:8): must be
    /// ≤ 12 (got 99)`. Printed verbatim.
    public let message: String

    public init(_ severity: Severity, _ message: String) {
        self.severity = severity
        self.message = message
    }
}

public extension Array where Element == ConfigDiagnostic {
    var hasErrors: Bool { contains { $0.severity == .error } }
}
