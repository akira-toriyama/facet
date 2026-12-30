// swift-tools-version:6.0
//
// facet — Swift workspace + window manager for macOS.
//
// Multi-target layout (see docs/architecture.md):
//
//   FacetCore           pure logic: WS/Window state, focus rules,
//                       layout engines, event types. No AppKit,
//                       no backend. Fully testable.
//
//   FacetAdapterNative  Swift implementation using AX / CGS + the
//                       private `_AXUIElementGetWindow` dlsym.
//                       Sole `WindowBackend` implementation since
//                       Phase ε (v2.0.0) retired the rift adapter.
//
//   FacetAccessibility  AX / CGS helpers (focus, title resolution,
//                       geometry, display change detection).
//                       Originally extracted at M5 to share between
//                       the (then-coexisting) rift and native
//                       adapters; ε kept it as the single home
//                       for AX-touching code outside the adapter
//                       itself.
//
//   FacetView           shared view primitives (theme, palette,
//                       fonts, common key monitor).
//
//   FacetViewTree       sidebar view (translucent tree panel).
//
//   FacetViewGrid       full-screen overview overlay (Mission
//                       Control-style cells with ScreenCaptureKit
//                       thumbnails).
//
//   FacetViewRail       bottom-of-screen workspace rail (compact
//                       Mission-Control-style bar: click a box to
//                       switch, hover for window thumbnails, drag a
//                       window between boxes).
//
//   FacetApp            executable target: @main, the command
//                       line, Controller orchestration.
//
// Tests are split per module under Tests/<Module>Tests. The view
// modules carry their own suites (the SwiftUI view models are where
// the tree/grid/rail logic lives since #448/#456/#457). Of FacetApp
// the suite covers the command line only — its Controller is
// orchestration over surfaces the VM gate exercises instead.

import PackageDescription

let package = Package(
    name: "facet",
    // macOS 26 floor (t-tbar family policy): raised from .v15 the moment
    // facet first bumps its sill pin into the 26-floor line (sill v2.0.0+
    // requires macOS 26 for the #17b/Phase-B SwiftUI migration). Spelled as
    // the STRING "26.0" — the only form both toolchains parse (`.v26` is
    // absent from CLT's PackageDescription 6.1, and tools-version 6.2 would
    // break CLT manifest parsing), so tools-version stays 6.0. Dropping
    // macOS <26 is a deliberate breaking change (t-kz0m).
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "facet", targets: ["FacetApp"]),
        .library(name: "FacetCore", targets: ["FacetCore"]),
    ],
    dependencies: [
        // sill — the shared theming foundation. Pinned to a SemVer
        // tag for release/CI reproducibility; `.upToNextMinor` keeps it on
        // a single minor. sill's macOS-26 floor (t-tbar) is what facet's
        // `.macOS("26.0")` above tracks.
        //
        // BUMPING THIS: facet links THIRTEEN sill products (see the targets
        // below). Every sill major from 4.0.0 on has touched at least one of
        // them, measured by
        // `git diff --name-only <prev> <tag> -- Sources`:
        //   4.0.0  ConfigSchema, Effects
        //   5.0.0  Palette, PaletteKit, ThemeKit, ThemeKitUI
        //   6.0.0  Palette, PaletteKit, Effects, ThemeKitUI
        //   7.0.0  all of the above plus ConfigSchema and GridCore
        //   8.0.0  ThemeKitUI
        //   9.0.0  ThemeKit
        //   10.0.0 CLIKit; it also carries the additive
        //          ThemeKit / ThemeKitUI edit-UI seams the tag and section
        //          editors are built on (sill#245, t-2d89)
        //   10.2.0 (minor) ThemeKitUI `GridCellState.isGhost`, which the
        //          grid's geometry report skips (sill#248, t-67hz ⑤); 10.1.0
        //          added the ThemeKit / ThemeKitUI overlay shell (sill#247)
        //   10.3.0 (minor) DaemonKit (sill#249)
        //   10.4.0 (minor) ThemeKit `WindowShellSpec.resizable` (the tree
        //          panel's shell) and ThemeKitUI `LinePetsView(lapSeconds:)`
        //          (the tree's pets), with Effects `linePetSpeed`
        //          (sill#250, t-yv9m)
        //   11.0.0 Palette, PaletteKit, Effects, Motion, ListCore, ThemeKit,
        //          ThemeKitUI
        //   11.2.0 (minor) ThemeKitUI `ListItem.laidOutHeight` and
        //          `contentHeight(of:collapsed:metrics:)`, which size the tree
        //          panel, and `GridLayout.gap` / `.padding`, which the grid's
        //          fit needs (sill#278, t-886s)
        //   11.2.1 (patch) ThemeKit `ThemedTextField` names a content type,
        //          so macOS 26's one-time-code AutoFill window, which takes
        //          key, stays off facet's fields (sill#282, t-sy7k)
        //   12.0.0 ConfigSchema (rows, named tables and maps decode through
        //          the one `Spec`, sill#265), CLIKit (`needsDaemon`,
        //          sill#266), DaemonKit, Effects, ThemeKitUI
        //   13.0.0 ConfigSchema (`ConfigFile`, which reads, checks and decodes
        //          config.toml in one go, and the rule `refused`, sill#286),
        //          Palette (`themeNameHint`), ThemeKit, ThemeKitUI
        //   13.1.0 (minor) ThemeKitUI: list rows, the overlay shell
        //   13.2.0 (minor) ThemeKitUI: what `ThemedMenu` needed to be facet's
        //          context menu (sill#292, t-5yt5); ConfigSchema: a report says
        //          what is used instead, and names defined twice are reported
        //          (sill#294); Effects
        //   13.3.0 (minor) ThemeKitUI: a `ThemedMenu` opened at a point can stay
        //          while its host window changes size (sill#299, t-xa4y), and a
        //          list takes the sizes, type and inks of its rows; DaemonKit
        //          `DaemonLink.resign`, the whole of `daemon --resign` (sill#305)
        //   13.4.0 (minor) ThemeKitUI `AnimatedBorderView`; the rest is pill and
        //          ink parts that facet does not use
        //   14.0.0 no module but ConfigSchema, whose comments alone changed:
        //          sill requires swift-toml-edit 4.x (below), so config.toml is
        //          read by its new rules (sill#307, t-d4tr)
        //   14.1.0 (minor) nothing facet uses: CLIKit takes a grammar with no
        //          command (sill#313), and a particle burst stops drawing when it
        //          is over (sill#308)
        //   14.1.1 (patch) ThemeKitUI: a list reports a right-click on macOS 27
        //          also while typing has hidden the cursor and its rows get no
        //          hover, which the tag editor's menu needs (sill#311, t-v2by)
        //   14.2.0 (minor) ThemeKitUI `@ViewState`, which a view here writes in
        //          place of `@State`: the macOS 27 SDK has `@State` as a macro
        //          whose plugin only Xcode carries, and `brew install` builds
        //          facet with CommandLineTools alone where there is no Xcode
        //          (sill#317, t-6exf); the drag of a list row takes new style
        //          settings, which facet leaves alone (sill#315)
        // So there is no module facet can assume is insulated, and
        // ThemeKitUI is the highest-traffic one: two pin bumps
        // (#458 → 8.8.1, #462 → 8.8.2) shipped to fix a ThemeKitUI
        // regression facet's own suite did not catch. Read sill's release
        // notes for the linked thirteen and re-run the VM gate; a green
        // `swift build` proves nothing about the view layer.
        //
        // For local, atomic sill↔facet editing, temporarily swap this for
        // `.package(path: "../sill")`.
        .package(url: "https://github.com/akira-toriyama/sill.git",
                 .upToNextMinor(from: "14.2.0")),
        // swift-toml-edit — the family's ONE TOML implementation. It was
        // sill's in-tree `Toml` until sill 0.11.0 moved it into its own repo;
        // FacetCore takes `Toml` (pure, Foundation-only) from here now. The
        // module name is unchanged, so `import Toml` survives. The floor is
        // sill's own: 14.0.0 requires 4.x, and SwiftPM cannot resolve one of the
        // two without the other, so a major here moves in the same commit as the
        // sill pin.
        // facet reads the tree and the headers that sill's `ConfigFile` parsed, the
        // lossless `Toml.Annotated` DOM, and the scalar
        // `settingValue(_:atTable:forKey:)` that ConfigSnapshot writes an isolate
        // desktop's retargeted `[desktop.N] match=` with (t-sgqk).
        .package(url: "https://github.com/akira-toriyama/swift-toml-edit.git",
                 .upToNextMajor(from: "4.0.0")),
    ],
    // Each target declares every module its sources import, even one another
    // dependency already brings in: `scripts/check-target-deps.sh` holds that
    // in CI (t-67hz).
    targets: [
        // FacetCore links sill's PURE `Palette` module (AppKit-free, so it
        // doesn't break FacetCore's no-AppKit rule) for `canonical(_:)` —
        // the single source of truth for valid `--theme=` names — and the
        // `Toml` module (pure, Foundation-only) for config parsing, now from
        // swift-toml-edit (split out of sill at 0.11.0).
        .target(name: "FacetCore", dependencies: [
            .product(name: "Palette", package: "sill"),
            .product(name: "Toml", package: "swift-toml-edit"),
            // ConfigSchema: one declarative `Spec` drives the config.toml
            // decode, the JSON Schema emitted for taplo completion
            // (`facet config --emit-schema`), AND `facet config --validate`
            // — so all three never drift.
            .product(name: "ConfigSchema", package: "sill"),
            // LogKit: the family's two-level logger. FacetCore owns the
            // process-wide `log` (Logging.swift), so every layer logs
            // through one handle.
            .product(name: "LogKit", package: "sill"),
            // Motion: the rect lerp a window slide tweens along. Pure
            // (Foundation + CoreGraphics), like Palette.
            .product(name: "Motion", package: "sill"),
        ]),
        .target(name: "FacetAccessibility", dependencies: ["FacetCore"]),
        .target(name: "FacetAdapterNative",
                dependencies: [
                    "FacetCore", "FacetAccessibility",
                    // Motion: the easing curves of the window slide.
                    .product(name: "Motion", package: "sill"),
                ]),
        .target(name: "FacetView", dependencies: [
            "FacetCore",
            .product(name: "Palette", package: "sill"),
            .product(name: "PaletteKit", package: "sill"),
            .product(name: "Effects", package: "sill"),
            .product(name: "ThemeKit", package: "sill"),
            // ThemeKitUI: the tag editor and the section editor are SwiftUI
            // on sill parts (t-2d89) — ThemedTextFieldView and its handle,
            // ThemedListView, ThemedBackdropView, ThemedDividerView. The
            // context menus are its ThemedMenu (`ViewContextMenu`).
            // AnimatedBorderView, through `SurfaceBorder`, is the `[border]` of
            // the three facet views.
            .product(name: "ThemeKitUI", package: "sill"),
        ]),
        .target(name: "FacetViewTree", dependencies: [
            "FacetView", "FacetCore",
            .product(name: "ThemeKitUI", package: "sill"),
            // ListCore: the pure DnD math (dragCandidates / chunkMemberIDs /
            // DropTarget) behind the host-driven keyboard lift (facet-2).
            .product(name: "ListCore", package: "sill"),
        ]),
        .target(name: "FacetViewGrid", dependencies: [
            "FacetView", "FacetCore",
            .product(name: "Palette", package: "sill"),
            .product(name: "PaletteKit", package: "sill"),
            .product(name: "ThemeKitUI", package: "sill"),
            // GridCore: the pure grid math (nextGridIndex / fit sizing) behind
            // the host-driven keyboard nav, mirroring the tree's ListCore role.
            .product(name: "GridCore", package: "sill"),
        ]),
        .target(name: "FacetViewRail", dependencies: [
            "FacetView", "FacetCore",
            .product(name: "Palette", package: "sill"),
            .product(name: "PaletteKit", package: "sill"),
            // Motion: the carousel slide's easing curve. The carousel itself
            // is host-side (t-n3be: no sill grid kit under the rail —
            // rule-of-three fails).
            .product(name: "Motion", package: "sill"),
        ]),
        // Capture adapter: the sole ScreenCaptureKit consumer, behind
        // FacetCore's `WindowCapturing` port (so FacetView stays free of
        // OS-backend imports). Same role as FacetAdapterNative for AX/CGS.
        .target(name: "FacetCapture", dependencies: ["FacetCore"]),
        .executableTarget(
            name: "FacetApp",
            dependencies: [
                "FacetCore",
                "FacetAccessibility",
                "FacetAdapterNative",
                "FacetCapture",
                "FacetView",
                "FacetViewTree",
                "FacetViewGrid",
                "FacetViewRail",
                // CLIKit: the command line — `FacetApp.grammar` is the one
                // table argv, `--help` and the exit codes come from.
                .product(name: "CLIKit", package: "sill"),
                // DaemonKit: the client ↔ server link — the liveness lock and
                // the DNC post / observe (`FacetApp.link`).
                .product(name: "DaemonKit", package: "sill"),
                // Palette: `daemon --theme` classifies its NAME with sill's
                // `classifyThemeName`, and help lists `canonicalThemeNames`.
                .product(name: "Palette", package: "sill"),
                // FileWatch: config.toml hot reload (Main arms it before the
                // first load).
                .product(name: "FileWatch", package: "sill"),
                // ThemeKit: the window shell the tree panel and the grid and
                // rail overlays are built on (`makeWindowShell`, `ShellPanel`,
                // `ShellFade`, `ChildOverlayGlue`) and the tree's search field
                // (`ThemedTextField`).
                .product(name: "ThemeKit", package: "sill"),
                // ThemeKitUI: the tree's line-pets overlay (`OverlayShell` +
                // `LinePetsView`, t-yv9m).
                .product(name: "ThemeKitUI", package: "sill"),
                // ListCore: DragContext/DropTarget in the tree's drop route
                // (Controller.treeDrop — facet-2).
                .product(name: "ListCore", package: "sill"),
            ]),
        .testTarget(name: "FacetCoreTests",
                    dependencies: [
                        "FacetCore",
                        // Toml: ConfigSnapshotTests reads the written snapshot
                        // back through the lossless `Toml.Annotated` DOM.
                        .product(name: "Toml", package: "swift-toml-edit"),
                        // ConfigSchema: the config tests ask for the rule behind
                        // a report.
                        .product(name: "ConfigSchema", package: "sill"),
                    ]),
        .testTarget(name: "FacetAppTests",
                    dependencies: [
                        "FacetApp", "FacetCore", "FacetViewTree",
                        // FacetAdapterNative: the workspace catalog behind
                        // `CatalogBackend`.
                        "FacetAdapterNative",
                        .product(name: "CLIKit", package: "sill"),
                        .product(name: "DaemonKit", package: "sill"),
                        .product(name: "Palette", package: "sill"),
                    ]),
        .testTarget(name: "FacetAdapterNativeTests",
                    dependencies: [
                        "FacetAdapterNative", "FacetCore",
                        // Motion: the curves AnimPresetTests compares against.
                        .product(name: "Motion", package: "sill"),
                    ]),
        .testTarget(name: "FacetAccessibilityTests",
                    dependencies: ["FacetAccessibility", "FacetCore"]),
        .testTarget(name: "FacetViewTests",
                    dependencies: [
                        "FacetView",
                        // FacetCore: WindowID in the DnD prediction tests (t-yv9m).
                        "FacetCore",
                        // ThemeKit: a `ShellPanel` stands in for a window of
                        // facet's own in the editors' outside-click tests.
                        .product(name: "ThemeKit", package: "sill"),
                        // ThemeKitUI: the rows of the context menus are
                        // `ThemedMenu.MenuItem`s.
                        .product(name: "ThemeKitUI", package: "sill"),
                    ]),
        .testTarget(name: "FacetViewGridTests",
                    dependencies: [
                        "FacetViewGrid",
                        "FacetCore",
                        "FacetView",          // overviewDropAckTimeout (t-88qt)
                        .product(name: "Palette", package: "sill"),
                        .product(name: "PaletteKit", package: "sill"),
                        // ThemeKitUI: the grid spacing the fit test passes on.
                        .product(name: "ThemeKitUI", package: "sill"),
                        // GridCore: the fit test drives sill's REAL
                        // `gridFittedCellSize`, so a sill change to the fit
                        // rule fails this suite on the pin bump (t-4tjz).
                        .product(name: "GridCore", package: "sill"),
                    ]),
        .testTarget(name: "FacetViewRailTests",
                    dependencies: [
                        "FacetViewRail",
                        "FacetCore",
                        "FacetView",          // PaletteBox (t-9m1j)
                        .product(name: "Palette", package: "sill"),
                        .product(name: "PaletteKit", package: "sill"),
                    ]),
        .testTarget(name: "FacetViewTreeTests",
                    dependencies: [
                        "FacetViewTree", "FacetCore", "FacetView",
                        .product(name: "ListCore", package: "sill"),
                        .product(name: "ThemeKitUI", package: "sill"),
                    ]),
    ]
)
