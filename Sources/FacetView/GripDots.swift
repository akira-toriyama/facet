// The 2-column dot grid: the drag-handle texture of every facet view. The
// tree's "Desktop N" band, the grid's workspace header and the rail's header
// all draw this one view, so the texture cannot drift between them (M9-5 #4).
// Before t-yv9m there were three copies: an AppKit `drawGripDots` for the
// tree and two identical SwiftUI twins in the grid and rail targets.

import SwiftUI

/// Two columns of dots, centred on the view's vertical midline. The tall form
/// is a strip spanning ±18 pt around the midline (a two-line header band); the
/// compact form is three rows 4 pt apart. The dots start 1 pt in from the
/// view's left edge, so give the view the grip's width.
public struct GripDots: View {
    public let tallForm: Bool
    public let color: Color
    public let alpha: CGFloat

    public init(tallForm: Bool, color: Color, alpha: CGFloat) {
        self.tallForm = tallForm
        self.color = color
        self.alpha = alpha
    }

    public var body: some View {
        Canvas { ctx, size in
            for center in gripDotCenters(height: size.height, tallForm: tallForm) {
                let r = CGRect(x: center.x - gripDotRadius, y: center.y - gripDotRadius,
                               width: gripDotRadius * 2, height: gripDotRadius * 2)
                ctx.fill(Path(ellipseIn: r), with: .color(color.opacity(alpha)))
            }
        }
    }
}

/// The radius of one grip dot, in points.
public let gripDotRadius: CGFloat = 1.15

/// The dot centres of a grip `height` points tall, in the view's own space
/// (top-left origin, y down). Pure, so the texture is pinned by a test.
public func gripDotCenters(height: CGFloat, tallForm: Bool) -> [CGPoint] {
    let xs: [CGFloat] = [gripDotRadius + 1, gripDotRadius + 5]
    let midY = height / 2
    let ys: [CGFloat] = tallForm
        ? stride(from: -18.0, through: 18.0, by: 4.0).map { midY + $0 }
        : [midY - 4, midY, midY + 4]
    return xs.flatMap { x in ys.map { CGPoint(x: x, y: $0) } }
}
