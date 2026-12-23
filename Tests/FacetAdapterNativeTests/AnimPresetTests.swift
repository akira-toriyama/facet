// Which easing curve and default duration each `[animation] curve` name runs
// the window slide on. The curves themselves are sill's `Motion`; the values
// here pin that a name reaches the right one.

import Testing
import Motion
@testable import FacetAdapterNative

struct AnimPresetTests {

    /// The curve's value a quarter of the way in, and the default duration.
    private func sample(_ name: String, springZeta: Double = 0.5)
        -> (value: Double, ms: Double)
    {
        let preset = NativeAdapter.animPreset(named: name, springZeta: springZeta)
        return (preset.curve(0.25), preset.defaultMs)
    }

    @Test(arguments: [
        ("cubic", 0.578125, 280.0),        // 1 - 0.75³
        ("snappy", 0.7626953125, 220.0),   // 1 - 0.75⁵
        ("silky", 0.0625, 420.0),          // 4 · 0.25³
    ])
    func aNameRunsOnItsCurve(name: String, value: Double, ms: Double) {
        let got = sample(name)
        #expect(abs(got.value - value) < 1e-9)
        #expect(got.ms == ms)
    }

    @Test func springTakesTheGivenZeta() {
        for zeta in [0.3, 0.5, 0.8] {
            let got = sample("spring", springZeta: zeta)
            #expect(abs(got.value - ThemedTransition.spring(0.25, zeta: zeta)) < 1e-9)
            #expect(got.ms == 420)
        }
    }

    @Test func anUnknownNameIsCubic() {
        #expect(sample("wobbly") == sample("cubic"))
    }
}
