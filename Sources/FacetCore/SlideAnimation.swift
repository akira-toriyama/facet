import CoreGraphics
import Motion

/// One window's tween: interpolate its frame from `from` to `to`.
/// Workspace-switch slides keep the size constant (so `resizes` is false
/// and the adapter skips setSize — pure translation); layout / retile
/// transitions change size too, and `resizes` flips on.
public struct WindowSlide: Sendable {
    public let id: WindowID
    public let from: CGRect
    public let to: CGRect

    public init(id: WindowID, from: CGRect, to: CGRect) {
        self.id = id
        self.from = from
        self.to = to
    }

    /// Frame at eased progress `e ∈ [0, 1]` (caller passes the curve
    /// output, not raw `t`).
    public func frame(atEased e: Double) -> CGRect {
        ThemedTransition.lerp(from, to, CGFloat(e))
    }

    /// True when the size changes across the tween — the adapter only
    /// issues a per-frame setSize (heavier than setPosition) when so.
    public var resizes: Bool { from.size != to.size }
}
