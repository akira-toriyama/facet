// The tree panel's content around the list: its shape, its border, and the parts
// that must take the first click of a passive panel. What a click then does is the
// host's and runs in the capsule VM gate.

import AppKit
import SwiftUI
import Testing
import FacetView
@testable import FacetViewTree

@MainActor
struct TreePanelViewTests {
    private let size = CGSize(width: 260, height: 300)
    private let panel = TreePanelModel()

    private func view(_ theme: ThemeSpec = .terminal) -> TreePanelView {
        TreePanelView(panel: panel,
                      tree: TreeContentView(model: TreeViewModel(palette: resolve(theme))))
    }

    private func pixel(_ color: NSColor) -> RenderedView.Pixel {
        let c = color.usingColorSpace(.sRGB)!
        func byte(_ x: CGFloat) -> UInt8 { UInt8((x * 255).rounded()) }
        return .init(red: byte(c.redComponent), green: byte(c.greenComponent),
                     blue: byte(c.blueComponent), alpha: 255)
    }

    /// Whether the view under a point (from the top left) takes the click that
    /// would activate the window.
    private func takesFirstMouse(at p: CGPoint) -> Bool {
        let window = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view())
        host.sizingOptions = []
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let point = CGPoint(x: p.x, y: size.height - p.y)
        let click = NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1)
        return host.hitTest(point)?
            .acceptsFirstMouse(for: click) ?? false
    }

    @Test func theCornersAreClearAndTheEdgeIsThePrimaryLine() {
        let palette = resolve(.terminal)
        let render = RenderedView(view(), size: size)
        #expect(render.column(x: 0)[0].allSatisfy { $0.alpha == 0 }, "a square corner")
        let edge = render.column(x: 0)[150][0]
        #expect(edge.distance(to: pixel(palette.primary)) <= 8, "got \(edge)")
        let inside = render.column(x: 100)[290][0]
        #expect(inside.distance(to: pixel(palette.background!)) <= 8, "got \(inside)")
    }

    @Test func theBlankBelowTheRowsTakesTheFirstClick() {
        panel.rowsBottom = 100
        let listTop = DesktopBandView.height
        #expect(takesFirstMouse(at: CGPoint(x: 130, y: listTop + 150)))
        #expect(!takesFirstMouse(at: CGPoint(x: 130, y: listTop + 50)),
                "the handle covers the rows")
    }

    @Test(arguments: [0, 30, 900])
    func rowsThatFillTheListLeaveNoHandle(pastItsEnd: CGFloat) {
        panel.rowsBottom = size.height - DesktopBandView.height + pastItsEnd
        #expect(!takesFirstMouse(at: CGPoint(x: 130, y: size.height - 20)))
    }

    @Test func theBandTakesTheFirstClickAlsoBelowTheSearchBand() {
        panel.rowsBottom = size.height
        #expect(takesFirstMouse(at: CGPoint(x: 130, y: 20)))
        panel.isSearching = true
        #expect(!takesFirstMouse(at: CGPoint(x: 130, y: 20)))
        #expect(takesFirstMouse(at: CGPoint(x: 130, y: treeSearchBandH + 20)))
    }
}
