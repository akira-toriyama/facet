// The window-move animation: one window's tween (`WindowSlide`) and the
// `[animation]` settings. The easing curves are sill's `Motion`, tested there;
// which curve a name runs on is `AnimPresetTests`.

import Testing
import CoreGraphics
@testable import FacetCore

struct SlideAnimationTests {

    @Test func aTranslationKeepsTheSize() {
        // Pure translation (WS-switch slide): size constant, origin
        // tweens, resizes == false so the adapter skips setSize.
        let move = WindowSlide(id: WindowID(serverID: 1),
                               from: CGRect(x: 100, y: 50, width: 300, height: 200),
                               to: CGRect(x: 700, y: 50, width: 300, height: 200))
        #expect(!(move.resizes))
        #expect(abs(move.frame(atEased: 0).minX - 100) < 0.0001)
        #expect(abs(move.frame(atEased: 1).minX - 700) < 0.0001)
        #expect(abs(move.frame(atEased: 0.5).minX - 400) < 0.0001)
        #expect(abs(move.frame(atEased: 0.5).width - 300) < 0.0001)
    }

    @Test func aResizeInterpolatesTheSize() {
        // Retile / layout-change: size tweens too; resizes == true.
        let grow = WindowSlide(id: WindowID(serverID: 2),
                               from: CGRect(x: 0, y: 0, width: 200, height: 100),
                               to: CGRect(x: 0, y: 0, width: 600, height: 500))
        #expect(grow.resizes)
        #expect(abs(grow.frame(atEased: 0.5).width - 400) < 0.0001)
        #expect(abs(grow.frame(atEased: 0.5).height - 300) < 0.0001)
        #expect(abs(grow.frame(atEased: 1).width - 600) < 0.0001)
    }

    @Test func animationDefaultsOff() {
        // Opt-in: a fresh install animates nothing until enabled = true.
        let c = FacetConfig.from(toml: [:])
        #expect(!(c.effectiveAnimationsEnabled))
    }

    @Test func animationEnabledParsed() {
        let on = FacetConfig.from(toml: ["animation": ["enabled": .bool(true)]])
        #expect(on.effectiveAnimationsEnabled)
        let off = FacetConfig.from(toml: ["animation": ["enabled": .bool(false)]])
        #expect(!(off.effectiveAnimationsEnabled))
    }

    @Test func animationCurveDefaultsToCubic() {
        #expect(FacetConfig.from(toml: [:]).effectiveAnimationCurve == "cubic")
    }

    @Test func animationCurveParsedAndClamped() {
        func curve(_ s: String) -> String {
            FacetConfig.from(toml: ["animation": ["curve": .string(s)]])
                .effectiveAnimationCurve
        }
        #expect(curve("spring") == "spring")
        #expect(curve("RANDOM") == "random")   // case-insensitive
        #expect(curve("bogus") == "cubic")     // unknown → default
        #expect(curve("none") == "cubic")      // "none" dropped → default
    }

    @Test func animationEventDrivenFollowsMasterByDefault() {
        // Sub-key unset: tracks master `enabled`.
        let off = FacetConfig.from(toml: [:])
        #expect(!(off.effectiveAnimationEventDriven))
        let on = FacetConfig.from(toml: ["animation": ["enabled": .bool(true)]])
        #expect(on.effectiveAnimationEventDriven)
    }

    @Test func animationEventDrivenOptOut() {
        // Master on + sub-key off → master animations work but
        // background open/close stays a snap.
        let c = FacetConfig.from(toml: ["animation": [
            "enabled": .bool(true),
            "event-driven": .bool(false),
        ]])
        #expect(c.effectiveAnimationsEnabled)
        #expect(!(c.effectiveAnimationEventDriven))
    }

    @Test func animationEventDrivenCannotOverrideMasterOff() {
        // Sub-key alone can't turn animation on — master is the floor.
        let c = FacetConfig.from(toml: ["animation": [
            "enabled": .bool(false),
            "event-driven": .bool(true),
        ]])
        #expect(!(c.effectiveAnimationEventDriven))
    }
}
