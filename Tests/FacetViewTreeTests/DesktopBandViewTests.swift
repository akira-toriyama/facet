// The tree panel's "Desktop N" band, drawn by SwiftUI since t-yv9m (it was
// the AppKit `HandleBar`). The label and the divider's place are what the
// panel host and the eye depend on; the gestures are the host's and run in
// the capsule VM gate.

import Testing
import CoreGraphics
import SwiftUI
import FacetView
@testable import FacetViewTree

struct DesktopBandLabelTests {

    @Test func theLabelNamesTheDesktopOrIsBlank() {
        #expect(desktopBandLabel(3) == "Desktop 3")
        #expect(desktopBandLabel(nil) == "")
    }
}

@MainActor
struct DesktopBandRenderTests {

    /// Alpha of the band's pixels down the column at `x` points, one sample per
    /// point row, rendered at the default tree width.
    private func alphaColumn(x: CGFloat, ordinal: Int?) -> [UInt8] {
        let band = RenderedView(
            DesktopBandView(ordinal: ordinal, palette: resolve(.terminal)),
            size: CGSize(width: defaultTreePanelWidth, height: DesktopBandView.height))
        // Max over the device rows of a point row, so a hairline that lands
        // across two rows at 1x is still seen.
        return band.column(x: x).map { $0.map(\.alpha).max() ?? 0 }
    }

    @Test func theDividerSitsSixPointsAboveTheBottom() {
        // Right of the label, where only the divider draws.
        let column = alphaColumn(x: 200, ordinal: 1)
        let inked = column.indices.filter { column[$0] > 0 }
        #expect(!inked.isEmpty, "the divider did not draw")
        #expect(inked.allSatisfy { (35...36).contains($0) },
                "the divider is a 1 pt line at y = 36, got rows \(inked)")
    }

    @Test func theDividerStopsAtTheRowInset() {
        #expect(alphaColumn(x: 4, ordinal: nil).allSatisfy { $0 == 0 },
                "nothing draws left of the grip's inset")
    }

    @Test func theLabelIsSetInTheThemesFont() {
        func width(_ font: FontKind) -> CGFloat {
            var theme = ThemeSpec.terminal
            theme.font = font
            return NSHostingView(rootView: DesktopBandView(
                ordinal: 1, palette: resolve(theme))).fittingSize.width
        }
        #expect(width(.rounded) < width(.mono))
    }
}
