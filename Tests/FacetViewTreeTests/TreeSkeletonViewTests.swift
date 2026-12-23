// The loading ghost: it must hide the tree under it, and its bars stand where
// three sections of a header and two rows would. When it shows is
// `LoadingSkeletonTests`.

import Testing
import SwiftUI
import FacetView
@testable import FacetViewTree

@MainActor
struct TreeSkeletonViewTests {

    private let size = CGSize(width: 260, height: 300)
    /// The point rows the bars cover: header 12 pt, then two rows of 18 pt.
    private let headers = [10..<22, 100..<112, 190..<202]
    private let rows = [36..<54, 64..<82, 126..<144, 154..<172, 216..<234, 244..<262]

    private func column(x: CGFloat, _ theme: ThemeSpec) -> [RenderedView.Pixel] {
        RenderedView(TreeSkeletonView(palette: resolve(theme)), size: size)
            .column(x: x).map { $0[0] }
    }

    /// The point rows that differ from the backdrop (row 0 is above the bars).
    private func inked(_ column: [RenderedView.Pixel]) -> [Int] {
        column.indices.filter { column[$0].distance(to: column[0]) > 2 }
    }

    @Test(arguments: [ThemeSpec.terminal, .system])
    func nothingShowsThroughIt(theme: ThemeSpec) {
        for x: CGFloat in [2, 60, 200] {
            #expect(column(x: x, theme).allSatisfy { $0.alpha == 255 })
        }
    }

    @Test func theBarsStandInThreeSections() {
        // Left of a header bar's end, every bar is on the column.
        #expect(inked(column(x: 60, .terminal))
                == (headers + rows).flatMap(Array.init).sorted())
        // A header bar is 45 % of the width; the rows go on to the inset.
        #expect(inked(column(x: 200, .terminal)) == rows.flatMap(Array.init))
        #expect(inked(column(x: 255, .terminal)).isEmpty)
    }

    @Test func aShortPanelCutsTheBarsOff() {
        let short = TreeSkeletonView(palette: resolve(.terminal)).frame(height: 50)
        let panel = RenderedView(short.frame(maxHeight: .infinity, alignment: .top), size: size)
        #expect(panel.column(x: 60).map { $0[0].alpha } == (0..<300).map { $0 < 50 ? 255 : 0 })
    }
}
