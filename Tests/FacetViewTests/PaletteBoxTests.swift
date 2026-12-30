// The palette of the overlays that draw on black (t-9m1j).

import AppKit
import Testing
import FacetView

@MainActor
struct PaletteBoxTests {

    private func rgb(_ c: NSColor) throws -> [CGFloat] {
        let c = try #require(c.usingColorSpace(.sRGB))
        return [c.redComponent, c.greenComponent, c.blueComponent]
    }

    /// The user can pick another accent color in System Settings while facet runs.
    /// The theme is not set again then, but the next grid or rail must have the color.
    @Test func theOverlayPaletteTakesAnAccentColorPickedAfterTheThemeWasSet() throws {
        var picked = NSColor(hex: 0xFF0000)
        let box = PaletteBox { resolve(.system).with(primary: picked) }
        #expect(try rgb(box.onBlack.primary) == [1, 0, 0])
        picked = NSColor(hex: 0x00FF00)
        #expect(try rgb(box.onBlack.primary) == [0, 1, 0])
    }
}
