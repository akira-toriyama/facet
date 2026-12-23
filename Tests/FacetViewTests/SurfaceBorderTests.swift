// How the `[border]` config becomes the inputs of sill's border view, for all
// three facet views.

import CoreGraphics
import Testing
import FacetView

struct SurfaceBorderTests {

    private func border(_ effect: String, glow: Bool = true, cycleColors: Bool = false,
                        min: CGFloat? = nil, max: CGFloat? = nil) -> SurfaceBorder {
        var b = SurfaceBorder()
        b.configure(effectName: effect, glow: glow, width: 2, cycleSeconds: 6,
                    cycleColors: cycleColors, minWidth: min, maxWidth: max)
        return b
    }

    @Test(arguments: ["off", "no-such-effect"])
    func withNoEffectItIsAPlainLineOfTheConfiguredWidth(name: String) {
        // min / max set too: the breath needs an effect, the plain line does not
        // take its narrow end.
        var b = border(name, min: 1, max: 4)
        #expect(b.effect == nil)
        #expect(!b.glow)
        #expect(b.lineWidth == 2)
        #expect(b.breathTo == 2)
        b.flash()
        #expect(b.flashToken == 0, "nothing to flash")
    }

    @Test func anEffectBreathesBetweenMinAndMax() {
        var b = border("neon", cycleColors: true, min: 1, max: 4)
        #expect(b.effect != nil)
        #expect(b.glow)
        #expect(b.lineWidth == 1)
        // Half of the growth falls outside the surface: 0.5 + 7 / 2 is in sight.
        #expect(b.breathTo == 7)
        #expect(b.cyclesColors)
        b.flash()
        #expect(b.flashToken == 1)
    }

    @Test func aBareWidthIsFixed() {
        let b = border("neon", glow: false)
        #expect(!b.glow)
        #expect(b.lineWidth == 2)
        #expect(b.breathTo == 2)
    }

    @Test func aReloadKeepsTheFlashCount() {
        // A token that went back would flash the border on an unrelated save.
        var b = border("neon")
        b.flash()
        b.configure(effectName: "neon", glow: true, width: 3, cycleSeconds: 6,
                    cycleColors: false, minWidth: nil, maxWidth: nil)
        #expect(b.flashToken == 1)
    }
}
