// Gives the tree panel its mouse tracking back after another app's window is
// dropped with the pointer over the panel (t-190p).
//
// While the window server moves a window by its title bar, it does not tell the
// windows the pointer passes over that the pointer entered them. A drag that
// ends over the panel leaves the pointer inside it for the window server, with
// no `mouseEntered` for AppKit, and AppKit takes mouse-moved events for a
// window of an inactive app only after one. Every move over the panel then goes
// to the active app: no row hover, no pointer shape, no tooltip, until the
// pointer leaves the panel and comes back.
//
// This is macOS, not facet or sill: in capsule VMs (2026-12-24), a bare
// `NSPanel` with an `NSHostingView` lost its hover after 23 of 23 such drops.
// It kept it after a drag that began in a window's content, after a drop off
// the panel, and when the panel was shown under a resting pointer. capsule's
// `facet-shell` gate holds the case: its step 4 drops a window with the pointer
// over the tree, and its step 6 asserts the hover.
//
// The missing event comes when the pointer changes windows. So a small clear
// window covers the pointer for a moment: the pointer leaves the panel for it,
// and enters the panel again once it is gone — about 0.3 s later for a resting
// pointer. New tracking areas, a new content view and `ignoresMouseEvents` do
// not bring the event back; hiding the panel does only if the pointer moves
// while it is hidden. A new panel around the same content, and a warp of the
// pointer away and back, bring it back too, at a higher price.

import AppKit
import FacetCore

@MainActor
final class PanelPointerReentry: NSResponder {
    private weak var panel: NSWindow?
    /// AppKit has the pointer inside the panel: a `mouseEntered` came, and no
    /// `mouseExited` since.
    private var inside = false
    private var monitor: Any?
    private var cover: NSPanel?

    /// How long the cover stays. The window server has to see the pointer in it:
    /// a cover that left within one turn of the run loop failed once in two
    /// tries, and one that stayed 50 ms worked in 16 of 16.
    private let hold: TimeInterval = 0.05
    private let side: CGFloat = 8

    init(panel: NSWindow, content: NSView) {
        self.panel = panel
        super.init()
        content.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil))
        // Another app's drag ends with a mouse-up that only a global monitor
        // sees. Observe-only, like `RealWindowDragMonitor`.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            MainActor.assumeIsolated { self?.dragEnded() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not coded") }

    override func mouseEntered(with event: NSEvent) { inside = true }
    override func mouseExited(with event: NSEvent) { inside = false }

    /// The panel left the screen. Whether AppKit sends a `mouseExited` for that
    /// is not measured, and a stale `inside` would skip the cover the next time
    /// it is needed; a wrong `false` costs one cover that was not needed.
    func panelDidHide() { inside = false }

    private func dragEnded() {
        guard let panel, panel.isVisible, !inside, cover == nil else { return }
        let point = NSEvent.mouseLocation
        // The window server has the pointer in the panel: nothing is above it there.
        guard NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
                == panel.windowNumber else { return }
        log.debug("tree pointer: a drag ended over the panel with no mouseEntered — covering the pointer")
        let cover = NSPanel(
            contentRect: NSRect(x: point.x - side / 2, y: point.y - side / 2,
                                width: side, height: side),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        cover.isReleasedWhenClosed = false
        cover.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        cover.collectionBehavior = panel.collectionBehavior
        cover.isOpaque = false
        cover.backgroundColor = .clear
        cover.hasShadow = false
        // Set explicitly, a clear window still takes the pointer; left alone, it
        // lets the pointer through to the panel.
        cover.ignoresMouseEvents = false
        cover.orderFrontRegardless()
        self.cover = cover
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) { [weak self] in
            cover.orderOut(nil)
            self?.cover = nil
        }
    }
}
