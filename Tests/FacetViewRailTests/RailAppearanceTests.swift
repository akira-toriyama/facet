// The rail draws on solid black, so it must look the same whether macOS is light or
// dark. The colors of the `system` theme follow macOS: in the light appearance they
// are black (t-9m1j).

import Testing
import AppKit
import SwiftUI
import FacetCore
import FacetView
import PaletteKit
import Palette
@testable import FacetViewRail

@MainActor
struct RailAppearanceTests {

    private func win(_ n: Int, mark: String? = nil) -> FacetCore.Window {
        FacetCore.Window(id: WindowID(serverID: n), pid: 100 + n, appName: "app\(n)",
                         title: "w\(n)", isFocused: n == 1, isFloating: false,
                         frame: CGRect(x: 0, y: 0, width: 800, height: 900), mark: mark)
    }

    /// The rail's pixels, with the theme resolved and the view hosted under `name`.
    private func pixels(_ theme: ThemeSpec, _ name: NSAppearance.Name,
                        lifted: Bool) throws -> Data {
        let appearance = try #require(NSAppearance(named: name))
        var data: Data?
        appearance.performAsCurrentDrawingAppearance {
            let vm = RailViewModel(palette: PaletteBox { resolve(theme) }.onBlack)
            vm.screenFrame = CGRect(x: 0, y: 0, width: 1600, height: 900)
            vm.viewSize = CGSize(width: 800, height: 450)
            vm.reduceMotionCheck = { true }     // no slide timer
            vm.apply(workspaces: [
                Workspace(index: 0, name: "mail", isActive: true, layoutMode: "bsp",
                          windows: [win(1)]),
                Workspace(index: 1, name: "code", isActive: false, layoutMode: "stack",
                          windows: [win(2, mark: "a")]),
                Workspace(index: 2, name: "empty", isActive: false, layoutMode: "bsp",
                          windows: []),
            ])
            if lifted {
                vm.kbSpaceLift()
            }
            let host = NSHostingView(rootView: RailContentView(model: vm))
            host.appearance = appearance
            host.frame = NSRect(x: 0, y: 0, width: 800, height: 450)
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            data = rep.tiffRepresentation
        }
        return try #require(data)
    }

    @Test(arguments: [false, true])
    func theSystemThemeLooksTheSameInALightAndADarkMacOS(lifted: Bool) throws {
        let dark = try pixels(.system, .darkAqua, lifted: lifted)
        #expect(try pixels(.system, .darkAqua, lifted: lifted) == dark,
                "the render is not repeatable")
        #expect(try pixels(.system, .aqua, lifted: lifted) == dark)
    }
}
