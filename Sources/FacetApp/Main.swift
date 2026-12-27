// facet entry point. Any argument is a command: `CLIKit.dispatch` resolves it
// against `FacetApp.grammar` and `CLIKit.finish` exits with its outcome — the
// CLI's one exit site. No argument is the server: claim the link, load the
// config, build the native adapter + Controller, and boot in agent-only mode
// (no panel until a command asks for one).
//
// `@main enum FacetApp` (NOT top-level code in main.swift) so a test can
// `@testable import FacetApp` without the import spawning a panel. **Don't
// reintroduce main.swift.**
//
// The command line lives beside this file: FacetApp+Grammar.swift (the
// table), +ClientCommands (what is posted to the server), +ClientQuery,
// +ClientConfig, +Rescue. `daemon --resign` is in Control.swift.

import AppKit
import CLIKit
import DaemonKit
import FileWatch
import FacetCore
import FacetAccessibility
import FacetAdapterNative
import FacetView
import FacetViewTree
import FacetViewGrid
import FacetViewRail

@main
enum FacetApp {

    @MainActor
    static func main() {
        let argv = Array(CommandLine.arguments.dropFirst())
        if let outcome = CLIKit.dispatch(argv, grammar) { CLIKit.finish(outcome) }
        runServer()
    }

    // MARK: - Server

    @MainActor
    private static func runServer() {
        // First, before anything a second server would fight over (the config
        // write-back, the AX observers, the parked windows): the claim is
        // refused while another server runs.
        do {
            try link.claim(trace: { log.line("daemon-link: \($0)") })
        } catch {
            log.line("facet: \(error)")
            FileHandle.standardError.write(Data("facet: \(error)\n".utf8))
            exit(1)
        }

        // Refresh the taplo schema sidecar next to the user config so
        // editor completion/validation just works (idempotent; writes
        // only on change, and the watcher tracks config.toml not this
        // sibling, so no reload churn). Best-effort — never blocks start.
        let configFile = FacetConfig.file()
        do {
            try configFile.installSchema()
        } catch {
            log.line("config: cannot write \(configFile.schemaPath): \(error.localizedDescription)")
        }

        // Hot reload, armed BEFORE the first load: the watcher's baseline is
        // the file as it is now, so a save landing between the two is a
        // reload instead of being lost. Its events are delivered on the main
        // queue, which nothing services before `app.run()`, so `controller`
        // is set by the time one arrives. An auto-promote below is such a
        // save too; it costs one reload of the config just loaded.
        var controller: Controller?
        let configWatcher = FileWatcher(
            path: FacetConfig.defaultPath,
            trace: { log.line("config-watch: \($0)") },
            onChange: { controller?.reloadConfig() })
        configWatcher.start()

        // Auto-promote (t-hdxb): if the user opted in and a newer snapshot
        // exists, it overwrites config.toml here (the one sanctioned write)
        // before we read. Otherwise identical to `load()`. Startup-only —
        // reload / watcher / --validate never promote.
        let cfg = FacetConfig.bootstrapWithAutoPromote()
        // Fail Fast (Rule of Repair): refuse to start on an incoherent
        // config with a loud `exit 2` (usage error) rather than silently
        // running a degraded default. No fatal checks remain today, but
        // the seam is kept so a future check lands without re-wiring the
        // entry point.
        let configErrors = cfg.fatalConfigErrors()
        if !configErrors.isEmpty {
            for e in configErrors {
                FileHandle.standardError.write(Data("facet: \(e)\n".utf8))
            }
            exit(2)
        }
        // config.toml is the single source of truth for theme. Runtime
        // `daemon --theme` overrides it for the session only (no UserDefaults
        // persist); to make a theme stick, edit config.toml. PR-B: the
        // theme is resolved PER SURFACE into the Controller's palette
        // boxes (`[tree]/[grid]/[rail].theme`), not the legacy module-level
        // `pal`, so there is no global seed here anymore.

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        installMainMenu()
        AX.ensureTrusted()

        // Single backend since Phase ε (v2.0.0). `WindowBackend`
        // remains as a unit-test stub seam (BackendTests), but
        // ships with one implementation.
        let backend: any WindowBackend = NativeAdapter(config: cfg)
        let server = Controller(backend: backend, config: cfg)
        controller = server
        server.start()

        // Graceful-quit window rescue (mechanism ①): the delegate's
        // `applicationShouldTerminate` restores parked windows before the
        // app exits. `NSApplication.delegate` is unowned, so retain the
        // delegate for the process lifetime — this `let` lives until
        // `app.run()` returns (i.e. until quit). See FacetAppDelegate.
        let appDelegate = FacetAppDelegate()
        appDelegate.controller = server
        app.delegate = appDelegate

        // facet always boots in agent-only mode: no panel, no overlay,
        // running and waiting for a `facet view --open NAME` (or a
        // chord summon) to bring something on screen. There is no
        // auto-open-at-launch config — a panel only ever appears via an
        // explicit summon, which always enters keyboard nav, so "the tree
        // is showing but the keyboard is dead" is now unrepresentable.
        // (The old `default-view` key opened a panel at launch but could
        // only do so PASSIVELY — facet must not steal focus the instant
        // it starts — which made it keyboard-dead; removing it dissolves
        // that whole class of bug. See memory config-default-behavior.)
        server.setHidden(true)

        // Releasing a FileWatcher stops it, and nothing else holds this one.
        withExtendedLifetime(configWatcher) { app.run() }
    }

    /// Install a minimal main menu (App + Edit) at startup.
    ///
    /// facet runs `.accessory` (LSUIElement), so with no main menu the
    /// standard editing key equivalents (⌘A/C/V/X/Z, ⇧⌘Z) are never
    /// dispatched to a text field's field editor — that's why the tree
    /// `s` search box couldn't select-all / copy / paste / undo. The
    /// Edit menu's items target the first responder (action sent to
    /// `nil`), so when the field editor is focused they drive its
    /// `selectAll:`/`copy:`/`paste:`/`cut:`/`undo:`/`redo:`. The menu
    /// bar is hidden in `.accessory`; it only appears (and these key
    /// equivalents fire) once the tree enters keyboard nav (`.regular` +
    /// activate, Controller.enterActive) — which is exactly when the
    /// search box is usable, so the shortcuts work where they're needed.
    @MainActor
    private static func installMainMenu() {
        let mainMenu = NSMenu()

        // App menu (the bold first slot) — conventional + carries ⌘Q.
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "Quit facet",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")

        // Edit menu — the reason this whole menu exists (see above).
        // These are the standard first-responder editing actions;
        // targeting nil routes them through the responder chain to
        // whatever field editor is focused. `undo:`/`redo:` aren't
        // declared @objc on any nameable class, so they stay string
        // selectors (the field editor handles them via its undo manager).
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        editMenu.addItem(withTitle: "Undo",
                         action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo",
                                    action: Selector(("redo:")),
                                    keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut",
                         action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy",
                         action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste",
                         action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All",
                         action: #selector(NSText.selectAll(_:)),
                         keyEquivalent: "a")

        NSApp.mainMenu = mainMenu
    }
}
