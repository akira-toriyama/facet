// The tree panel's "Desktop N" band, drawn by SwiftUI since t-yv9m (it was
// the AppKit `HandleBar`). The label and the divider's place are what the
// panel host and the eye depend on; the gestures are the host's and run in
// the capsule VM gate.

import Testing
import AppKit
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
        let width = defaultTreePanelWidth, height = DesktopBandView.height
        let host = NSHostingView(rootView: DesktopBandView(ordinal: ordinal,
                                                           palette: resolve(.terminal)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        let img = rep.cgImage!
        var buf = [UInt8](repeating: 0, count: img.width * img.height * 4)
        buf.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: img.width, height: img.height,
                                bitsPerComponent: 8, bytesPerRow: img.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        }
        let scale = CGFloat(img.width) / width
        let col = Int(x * scale)
        return (0..<Int(height)).map { y in
            // Max over the device rows of this point row, so a hairline that
            // lands across two rows at 1x is still seen.
            (Int(CGFloat(y) * scale)..<Int(CGFloat(y + 1) * scale))
                .map { buf[($0 * img.width + col) * 4 + 3] }.max() ?? 0
        }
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
}
