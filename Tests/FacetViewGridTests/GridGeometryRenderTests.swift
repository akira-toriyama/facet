// The grid's cell geometry while a workspace is lifted, read from the real
// view (t-67hz ⑤). Menus, the zoom and the keyboard ghost hit-test against the
// frames the cells report through `GridGeomKey`. sill renders the lifted cell
// twice during a drag, once in its slot and once as the drag ghost, and the
// preference merge is last-wins, so the ghost's frame used to replace the
// slot's for the whole drag. The cells now skip the report on the ghost render
// (`GridCellState.isGhost`).
//
// `onPreferenceChange` fires inside a plain `layoutSubtreeIfNeeded` (measured
// in sill's ThemedListRowRectTests), so hosting the view is enough, with no
// window and no run loop. Each pose gets a fresh host, so nothing depends on
// how an `@Observable` change reaches an already-hosted view.

import Testing
import AppKit
import SwiftUI
import CoreGraphics
import FacetCore
import PaletteKit
import Palette
@testable import FacetViewGrid

@MainActor
struct GridGeometryRenderTests {

    // `FacetCore.Window`, spelled out: SwiftUI has a `Window` too.
    private func win(_ n: Int) -> FacetCore.Window {
        FacetCore.Window(id: WindowID(serverID: n), pid: 100 + n, appName: "app\(n)",
                         title: "w\(n)", isFocused: false, isFloating: false,
                         frame: CGRect(x: 0, y: 0, width: 800, height: 600), mark: nil)
    }

    private func makeVM() -> GridViewModel {
        let vm = GridViewModel(palette: resolve(Theme.terminal.spec))
        vm.screenFrame = CGRect(x: 0, y: 0, width: 1600, height: 900)
        vm.apply(workspaces: [
            Workspace(index: 0, name: "ws0", isActive: true, layoutMode: "bsp",
                      windows: [win(1)]),
            Workspace(index: 1, name: "ws1", isActive: false, layoutMode: "bsp",
                      windows: [win(2)]),
        ], sections: [])
        return vm
    }

    /// Host the grid at screen size and lay it out, so the cells report their
    /// frames into `vm`. The host is returned to keep it alive while the
    /// caller reads the frames.
    private func host(_ vm: GridViewModel) -> NSHostingView<GridContentView> {
        let h = NSHostingView(rootView: GridContentView(model: vm))
        h.frame = NSRect(x: 0, y: 0, width: 1600, height: 900)
        h.layoutSubtreeIfNeeded()
        _ = h.fittingSize
        h.layoutSubtreeIfNeeded()
        return h
    }

    @Test func aLiftedWorkspaceKeepsReportingItsSlot() throws {
        let vm = makeVM()
        let idle = host(vm)
        let cell = try #require(vm.cellFrames["ws:0"], "the idle grid reports no frames")
        let mini = try #require(vm.miniFrames["ws:0"])
        let header = try #require(vm.headerFrames["ws:0"])
        _ = idle

        vm.kbSeedToActiveCell()
        vm.kbSpaceLift()                   // header slot → workspace lift
        try #require(vm.kitPreview?.dragSource == "ws:0",
                     "the lift must put sill's ghost on screen for this test to mean anything")
        let lifted = host(vm)
        #expect(vm.cellFrames["ws:0"] == cell, "the ghost's frame replaced the slot's")
        #expect(vm.miniFrames["ws:0"] == mini)
        #expect(vm.headerFrames["ws:0"] == header)
        _ = lifted
    }
}
