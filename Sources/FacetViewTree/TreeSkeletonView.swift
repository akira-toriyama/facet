// The loading ghost painted over the tree while `--loading` masks a mac-desktop
// switch: three placeholder sections, each a short header bar and two full row
// bars. The bars are sill's `ThemedSkeletonView`, so the pulse and its Reduce
// Motion still come from there. When it goes up and down is `LoadingSkeleton`'s
// rule; the panel host (FacetApp's PanelHost) mounts it.

import SwiftUI
import AppKit
import FacetView
import ThemeKitUI

public struct TreeSkeletonView: View {
    public var palette: ResolvedPalette

    public init(palette: ResolvedPalette) {
        self.palette = palette
    }

    public var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width - 24, 0)
            VStack(alignment: .leading, spacing: 18) {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 10) {
                        bar(width: width * 0.45, height: 12)
                            .padding(.bottom, 4)
                        bar(width: width, height: 18)
                        bar(width: width, height: 18)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
        }
        // Opaque under every theme, `system` (no background, so vibrancy)
        // included: a see-through ghost shows the tree it is there to hide.
        .background(Color(nsColor: palette.background ?? .windowBackgroundColor))
        .clipped()
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        ThemedSkeletonView(palette: palette, variant: .rounded,
                           width: width, height: height)
    }
}
