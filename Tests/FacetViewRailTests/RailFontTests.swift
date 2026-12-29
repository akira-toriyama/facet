// The rail's header lines and the label of an empty workspace's ghost are set in
// the rail's own theme font. A header's ideal width follows its text, so the same
// words in two fonts differ in width.

import Testing
import AppKit
import SwiftUI
import PaletteKit
import Palette
@testable import FacetViewRail

@MainActor
struct RailFontTests {

    private func model(_ font: FontKind) -> RailViewModel {
        var theme = ThemeSpec.terminal
        theme.font = font
        return RailViewModel(palette: resolve(theme))
    }

    private func cell(caption: String, mode: String = "") -> RailCellVM {
        RailCellVM(id: "ws:0", wsIndex: 0, caption: caption, mode: mode,
                   isActive: false, thumbs: [], kbOrder: [])
    }

    // One line at a time: the header is as wide as its wider line.
    @Test(arguments: [("1 (mail)", ""), ("", "bsp")])
    func eachHeaderLineIsSetInTheThemesFont(caption: String, mode: String) {
        func width(_ font: FontKind) -> CGFloat {
            NSHostingView(rootView: RailHeaderView(
                model: model(font), cell: cell(caption: caption, mode: mode),
                bandH: 40)).fittingSize.width
        }
        #expect(width(.rounded) < width(.mono))
    }

    /// The ghost has the lifted cell's size whatever its label, so this one
    /// compares pixels.
    @Test func theGhostsLabelIsSetInTheThemesFont() {
        func pixels(_ font: FontKind) -> Data {
            let size = CGSize(width: 240, height: 150)
            let host = NSHostingView(rootView: RailWorkspaceGhost(
                model: model(font), cell: cell(caption: "1 (mail)"), size: size))
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            return rep.tiffRepresentation!
        }
        #expect(pixels(.mono) == pixels(.mono), "the render is not repeatable")
        #expect(pixels(.rounded) != pixels(.mono))
    }
}
