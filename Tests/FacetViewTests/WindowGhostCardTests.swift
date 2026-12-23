// The card a dragged window is drawn as in the grid and the rail. A window with
// no capture yet used to stretch its app icon over the whole card (t-886s).

import AppKit
import SwiftUI
import Testing
@testable import FacetView

@MainActor
struct WindowGhostCardTests {

    /// 200×100 pt once lifted, so the numbers below are the card's.
    private let thumb = CGSize(width: 200 / windowGhostLift, height: 100 / windowGhostLift)

    /// Magenta, which shares no channel with the terminal theme's green accent.
    private let picture = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { r in
        NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1).setFill()
        r.fill()
        return true
    }

    /// The card centred in a 260 pt square: it covers x 30…230, y 80…180.
    private func card(_ content: WindowGhostContent)
        -> (_ x: CGFloat, _ y: CGFloat) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        raster(WindowGhostCard(content: content, thumbSize: thumb,
                               palette: resolve(Theme.terminal.spec)),
               size: 260)
    }

    @Test func theIconStaysBetween16And48PointsAndLeavesAMargin() {
        #expect(windowGhostIconSide(card: CGSize(width: 200, height: 100)) == 48)
        #expect(windowGhostIconSide(card: CGSize(width: 200, height: 40)) == 32)
        #expect(windowGhostIconSide(card: CGSize(width: 12, height: 40)) == 16)
    }

    @Test func anIconSitsInTheMiddleOfAnAccentTile() {
        let px = card(.icon(picture))
        #expect(px(130, 130).b > 200)                    // inside the 48 pt icon
        #expect(px(130 - 22, 130 + 22).b > 200)
        for (x, y) in [(130 - 27, 130), (130 + 27, 130), (130, 130 - 27), (130, 130 + 27)]
            as [(CGFloat, CGFloat)] {
            let tile = px(x, y)
            #expect(tile.b < 80, "the icon reaches (\(x), \(y))")
            #expect(tile.g > 80, "no accent at (\(x), \(y))")
        }
    }

    @Test func aCaptureFillsTheCard() {
        let px = card(.capture(picture))
        for (x, y) in [(130, 130), (35, 130), (225, 130), (130, 85), (130, 175)]
            as [(CGFloat, CGFloat)] {
            #expect(px(x, y).b > 200, "no capture at (\(x), \(y))")
        }
    }

    @Test func aBlankCardIsTheAccentTileAlone() {
        let px = card(.blank)
        let middle = px(130, 130)
        #expect(middle.g > 80 && middle.b < 80)
        #expect(middle.a < 255, "the tile is translucent")
    }
}
