// The grid header's two lines are set in the grid's own theme font. The header's
// ideal width follows its text, so the same words in two fonts differ in width.

import Testing
import SwiftUI
import PaletteKit
import Palette
@testable import FacetViewGrid

@MainActor
struct GridHeaderFontTests {

    private func width(caption: String, mode: String, _ font: FontKind) -> CGFloat {
        var theme = ThemeSpec.terminal
        theme.font = font
        return NSHostingView(rootView: GridHeaderView(
            model: GridViewModel(palette: resolve(theme)),
            cell: GridCellVM(id: "ws:0", wsIndex: 0, caption: caption, mode: mode,
                             isActive: false, thumbs: [], kbOrder: []),
            bandH: 48)).fittingSize.width
    }

    // One line at a time: the header is as wide as its wider line.
    @Test(arguments: [("1 (mail)", ""), ("", "bsp")])
    func eachLineIsSetInTheThemesFont(caption: String, mode: String) {
        #expect(width(caption: caption, mode: mode, .rounded)
                < width(caption: caption, mode: mode, .mono))
    }
}
