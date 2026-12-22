// `facet config` — one-shots on ~/.config/facet/config.toml. They read the
// file themselves, so they need no server.

import CLIKit
import ConfigSchema
import FacetCore
import Foundation

extension FacetApp {

    /// `facet config --emit-schema` — the JSON Schema, generated from the same
    /// `configSpec` that decodes the file, so the two can't drift. Printed
    /// without a trailing newline: the committed copy is regenerated with
    /// `facet config --emit-schema > config.schema.json`.
    static func emitSchema(_: CLIKit.Invocation) -> CLIKit.Outcome {
        CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok, stdout: FacetConfig.jsonSchema)
    }

    /// `facet config --validate` — STRUCTURAL validation of config.toml
    /// against the same `configSpec` that drives decode + `--emit-schema`
    /// (sill 1.29.0 `Spec.validate` bridge, t-0029): the strict counterpart
    /// to the lenient `load()`, which clamps out-of-range values and drops
    /// typo'd keys. Surfaces the type / enum / range / unknown-key mismatches
    /// the loader silently accepts.
    ///
    /// TWO channels are checked, and BOTH gate the exit code (t-r5yz):
    ///   • STRUCTURAL — the sill schema: unknown key, bad enum, out of range.
    ///   • SEMANTIC — `cfg.diagnostics`: did facet actually KEEP what you wrote?
    ///     A `[desktop.N] type = "isolate"` with no `match` is schema-perfect and
    ///     yet thrown away whole. `--validate` used to print "config valid" +
    ///     exit 0 over exactly that, with the reason buried in /tmp/facet.log —
    ///     the silent fallback CLAUDE.md forbids, in the one tool whose entire
    ///     job is answering "what will facet do with this file?".
    ///
    /// Exit 1 if config.toml isn't readable / parseable TOML at all, if it
    /// violates the schema, or if facet discarded a block; 0 if valid —
    /// warnings (clamps, ignored strays) print but never fail the check, because
    /// "a typo can never break the layout" is the daemon's contract and this tool
    /// reports it rather than second-guessing it.
    ///
    /// The load is HOISTED above the schema report: a schema error used to
    /// short-circuit before the config was ever built, so one unknown key hid
    /// every semantic drop in the file. You now get the whole picture in one run.
    static func validateConfig(_: CLIKit.Invocation) -> CLIKit.Outcome {
        validateConfig(path: FacetConfig.defaultPath)
    }

    static func validateConfig(path: String) -> CLIKit.Outcome {
        // Distinguish a MISSING file (→ all defaults, which IS valid) from one
        // that exists but is UNREADABLE (bad perms / non-UTF-8 / I/O error).
        // The lenient `load()` collapses both to defaults, but for a pre-flight
        // check that's a trap: an unreadable file must not masquerade as a
        // clean empty config. So read it here — a real read failure fails the
        // check (we can't validate what we can't read), not a false "valid".
        let source: String
        if FileManager.default.fileExists(atPath: path) {
            do {
                source = try String(contentsOfFile: path, encoding: .utf8)
            } catch {
                return .fail(1, "facet: config.toml: unreadable — \(error)")
            }
        } else {
            source = ""   // no config file = every default = valid
        }

        let errors: [ValidationError]
        do {
            errors = try FacetConfig.validate(source)
        } catch {
            return .fail(1, "facet: config.toml: not parseable — \(error)")
        }

        // Build from the SAME source we just validated (no second disk read / no
        // TOCTOU). `load` is lenient by design — it clamps, drops, and records
        // WHY in `diagnostics`; this is the one caller that turns those reasons
        // into an exit code.
        let cfg = FacetConfig.load(source: source, path: path)

        var report: [String] = []
        func emit(_ line: String) { report.append("facet: \(line)") }
        // `message` already carries the located one-liner (e.g.
        // "grid.bogus-key: unknown key 'bogus-key'") — print it verbatim.
        for e in errors { emit("error: \(e.message)") }
        for d in cfg.diagnostics { emit("\(d.severity.rawValue): \(d.message)") }
        // The bespoke clamp / did-you-mean / geometry-partial hints the schema
        // can't express. Warnings, always — they never fail the check.
        for w in cfg.unknownValueWarnings() { emit("warning: \(w)") }

        let code = configValidateExitCode(schemaErrorCount: errors.count,
                                          diagnostics: cfg.diagnostics)
        guard code == 0 else {
            let e = errors.count + cfg.diagnostics.errorCount
            let w = cfg.diagnostics.warningCount + cfg.unknownValueWarnings().count
            emit("\(e) error(s), \(w) warning(s) — see above")
            return .fail(code, report.joined(separator: "\n"))
        }

        // Counts read through the `effective*` accessors (CLAUDE.md: never the
        // raw Optional fields).
        let desktops = Set(cfg.effectiveMacDesktopSectionConfigs.keys)
            .union(cfg.macDesktopMetaConfigs.keys).count
        emit("config valid — theme=\(cfg.effectiveTheme), "
            + "layout=\(cfg.effectiveDefaultLayout), "
            + "\(cfg.exclusionRules?.count ?? 0) exclude, "
            + "\(cfg.rules?.count ?? 0) rule, "
            + "\(desktops) configured desktop(s)")
        return CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok,
                              stderr: report.joined(separator: "\n") + "\n")
    }
}
