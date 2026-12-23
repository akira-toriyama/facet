// The `[border]` config as sill's `AnimatedBorderView` takes it, one per facet
// view. The drawing, the clock and the flash roll are sill's; what stays here is
// facet's reading of the config: `min-width` / `max-width` replace `width` only
// as a pair and only under an effect, and an effect holds its steady colour
// unless `color-cycle-ms` is set.

import Effects
import PaletteKit
import SwiftUI
import ThemeKitUI

public struct SurfaceBorder {
    /// nil while `[border] effect` is "off" or unknown. The grid and the rail
    /// draw no border then; the tree panel keeps a plain `primary` one.
    public private(set) var effect: EffectSpec?
    public private(set) var glow = false
    public private(set) var lineWidth: CGFloat = 1.5
    /// The widest stroke; equal to `lineWidth` when the width is fixed.
    public private(set) var breathTo: CGFloat = 1.5
    public private(set) var cycleSeconds: Double = 6
    public private(set) var cyclesColors = false
    /// One more for every workspace-switch flash.
    public private(set) var flashToken = 0

    public init() {}

    public mutating func configure(effectName: String, glow: Bool, width: CGFloat,
                                   cycleSeconds: CGFloat, cycleColors: Bool,
                                   minWidth: CGFloat?, maxWidth: CGFloat?) {
        effect = borderEffectFor(effectName)
        self.glow = glow && effect != nil
        if effect != nil, let minWidth, let maxWidth, maxWidth > minWidth {
            lineWidth = minWidth
            // The stroke widens to both sides of a line that lies `minWidth / 2`
            // inside the edge, and the surface cuts the outer side off. This is
            // the stroke that leaves `maxWidth` in sight.
            breathTo = 2 * maxWidth - minWidth
        } else {
            lineWidth = width
            breathTo = width
        }
        self.cycleSeconds = max(1, Double(cycleSeconds))
        cyclesColors = cycleColors
    }

    /// The workspace-switch flash. Nothing to flash while the effect is off.
    public mutating func flash() {
        guard effect != nil else { return }
        flashToken += 1
    }

    @MainActor
    public func view<S: Shape>(palette: ResolvedPalette, in shape: S) -> AnimatedBorderView<S> {
        var view = AnimatedBorderView(
            palette: palette, effect: effect, in: shape,
            lineWidth: lineWidth, breathTo: breathTo, cycleSeconds: cycleSeconds,
            glow: glow ? .bloom : .none, flashToken: flashToken)
        view.cyclesColors = cyclesColors
        return view
    }
}
