// The content of facet's overlays and drag handles, which t-yv9m moved from
// AppKit `draw(_:)` methods into SwiftUI on sill's overlay shell: the grip-dot
// texture every view shares (`GripDots`) and the DnD prediction veil
// (`dndPredictionSlots` + `DndPredictionView`). The shells themselves are
// sill's and are tested there; the capsule VM gate covers them on screen.

import Testing
import AppKit
import SwiftUI
import FacetCore
@testable import FacetView

struct GripDotsTests {

    @Test func theCompactFormIsThreeRowsAroundTheMidline() {
        let centers = gripDotCenters(height: 36, tallForm: false)
        #expect(Set(centers.map(\.x)) == [gripDotRadius + 1, gripDotRadius + 5])
        #expect(Set(centers.map(\.y)) == [14, 18, 22])
        #expect(centers.count == 6)
    }

    @Test func theTallFormIsAStripOf18PointsEachWay() {
        let centers = gripDotCenters(height: 60, tallForm: true)
        let ys = Set(centers.map(\.y))
        #expect(ys.min() == 12)
        #expect(ys.max() == 48)
        #expect(ys.count == 10)
        #expect(centers.count == 20)
    }
}

struct DndPredictionSlotsTests {

    private let a = WindowID(serverID: 1)
    private let b = WindowID(serverID: 2)
    private let c = WindowID(serverID: 3)
    private let d = WindowID(serverID: 5)

    @Test func onlyTheMovedWindowsAreSpotlitInOverlaySpace() {
        let frames: [WindowID: CGRect] = [
            a: CGRect(x: 100, y: 100, width: 200, height: 100),
            b: CGRect(x: 300, y: 100, width: 200, height: 100),
            c: CGRect(x: 500, y: 100, width: 100, height: 100),
        ]
        // The overlay is the union grown by 8 on every side, as the caller
        // builds it: (92, 92) … (608, 208).
        let overlay = CGRect(x: 92, y: 92, width: 516, height: 116)
        let slots = dndPredictionSlots(frames: frames, dragged: b, affected: [a, b],
                                       overlayFrame: overlay)
        #expect(slots == [
            DndPredictionSlot(window: a, rect: CGRect(x: 8, y: 8, width: 200, height: 100),
                              isDragged: false),
            DndPredictionSlot(window: b, rect: CGRect(x: 208, y: 8, width: 200, height: 100),
                              isDragged: true),
        ])
    }

    @Test func theFlipMeasuresFromTheOverlaysTop() {
        let overlay = CGRect(x: 0, y: 0, width: 400, height: 300)
        let slots = dndPredictionSlots(
            frames: [a: CGRect(x: 10, y: 0, width: 50, height: 40)],
            dragged: a, affected: [], overlayFrame: overlay)
        #expect(slots.map(\.rect) == [CGRect(x: 10, y: 260, width: 50, height: 40)])
    }

    @Test func theDraggedWindowIsDrawnLastAndTheRestByID() {
        let r = CGRect(x: 0, y: 0, width: 10, height: 10)
        let slots = dndPredictionSlots(frames: [a: r, b: r, c: r, d: r], dragged: a,
                                       affected: [d, c], overlayFrame: r)
        #expect(slots.map(\.window) == [c, d, a])
        #expect(slots.map(\.isDragged) == [false, false, true])
    }

    @Test func aWindowWithoutAPredictedFrameIsLeftOut() {
        let r = CGRect(x: 0, y: 0, width: 10, height: 10)
        let slots = dndPredictionSlots(frames: [c: r], dragged: a, affected: [b, c],
                                       overlayFrame: r)
        #expect(slots.map(\.window) == [c])
    }
}

@MainActor
struct DndPredictionViewRenderTests {

    /// Rasterise at `size` points through `NSHostingView` + `cacheDisplay`
    /// into premultiplied RGBA8, row 0 at the top. Returns the pixel reader
    /// in POINTS, so the assertions hold at any backing scale.
    private func raster(_ view: some View, size: CGFloat)
        -> (_ x: CGFloat, _ y: CGFloat) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let host = NSHostingView(rootView: AnyView(view.frame(width: size, height: size)))
        host.frame = NSRect(x: 0, y: 0, width: size, height: size)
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
        let scale = CGFloat(img.width) / size
        let w = img.width
        return { x, y in
            let i = (Int(y * scale) * w + Int(x * scale)) * 4
            return (buf[i], buf[i + 1], buf[i + 2], buf[i + 3])
        }
    }

    @Test func theVeilDimsAroundTheSlotAndCutsItOut() {
        let view = DndPredictionView(
            slots: [DndPredictionSlot(window: WindowID(serverID: 1),
                                      rect: CGRect(x: 30, y: 30, width: 40, height: 40),
                                      isDragged: true)],
            primary: Color(red: 1, green: 0, blue: 0), secondary: .blue)
        let px = raster(view, size: 100)

        let veil = px(5, 5)
        #expect(veil.r == 0 && veil.g == 0 && veil.b == 0)
        #expect((120...135).contains(veil.a), "the veil is black at 50 %, got alpha \(veil.a)")
        #expect(px(50, 50).a == 0, "the slot is cut out of the veil")
        let edge = px(30, 50)                      // the dragged slot's left outline
        #expect(edge.r > 150 && edge.g < 60, "the dragged window has the primary outline")
    }

    @Test func noSlotDrawsNothing() {
        let px = raster(DndPredictionView(), size: 40)
        #expect(px(5, 5).a == 0)
        #expect(px(20, 20).a == 0)
    }
}
