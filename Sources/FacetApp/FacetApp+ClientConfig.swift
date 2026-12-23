// `facet config` — one-shots on ~/.config/facet/config.toml. They read the
// file themselves, so they need no server.

import CLIKit
import FacetCore
import Foundation

extension FacetApp {

    /// `facet config --emit-schema` — the JSON Schema, generated from the same
    /// `configSpec` that decodes the file, so the two can't drift. Printed
    /// without a trailing newline: the committed copy is regenerated with
    /// `facet config --emit-schema > config.schema.json`.
    static func emitSchema(_: CLIKit.Invocation) -> CLIKit.Outcome {
        CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok, stdout: FacetConfig.configSpec.jsonSchema())
    }

    /// `facet config --validate` — what facet will do with config.toml, from the same
    /// load the server runs on: every line of `FacetConfig.diagnostics`.
    ///
    /// Exit 1 when facet does not run on what the file says: it is unreadable or not
    /// TOML, or one of the reports is an error. Exit 0 otherwise. A missing file is
    /// valid (every default), and so is one with only warnings.
    static func validateConfig(_: CLIKit.Invocation) -> CLIKit.Outcome {
        validateConfig(path: FacetConfig.defaultPath)
    }

    static func validateConfig(path: String) -> CLIKit.Outcome {
        let cfg = FacetConfig.load(path: path)
        var report = cfg.diagnostics.map { "facet: \($0.severity.rawValue): \($0.message)" }
        guard !cfg.diagnostics.hasErrors else {
            let errors = cfg.diagnostics.count { $0.severity == .error }
            report.append("facet: \(errors) error(s), \(cfg.diagnostics.count - errors) "
                + "warning(s) — see above")
            return .fail(1, report.joined(separator: "\n"))
        }
        let desktops = Set(cfg.macDesktopSectionConfigs.keys)
            .union(cfg.macDesktopMetaConfigs.keys).count
        report.append("facet: config valid — theme=\(cfg.theme), "
            + "layout=\(cfg.defaultLayout), "
            + "\(cfg.exclusionRules.count) exclude, "
            + "\(cfg.rules.count) rule, "
            + "\(desktops) configured desktop(s)")
        return CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok,
                              stderr: report.joined(separator: "\n") + "\n")
    }
}
