// The window both inline editors live in — the tag editor (`TagEditPanel`)
// and the section editor (`SectionRenamePanel`).
//
// AppKit stops at the window shell (sill floor 2): a `makeWindowShell` panel
// with SwiftUI inside. What the shell is asked for, and why:
//
//   • keyMode `.always` — the field takes key + IME. The Controller makes the
//     app regular + active around show / close (the activation dance), so the
//     panel can take key without stealing it from another app.
//   • level `.popUpMenu` — above the tree panel it was opened from.
//   • hidesOnDeactivate — a key-taking editor makes no sense behind another
//     app: Cmd-Tab away hides it, coming back shows it again (AppKit does
//     both). A click in another app closes it outright (the global monitor).
//
// The content's height follows the SwiftUI layout: the card reports its
// height (`EditPopoverCard`) and the window resizes with its TOP edge pinned
// (the anchor), clamped on screen. Width is fixed per show by the caller. The
// host is an `NSHostingController` with no sizing options, so the window's
// frame is only ever set here (a self-sizing host would grow it from the
// bottom-left first).

import AppKit
import FacetCore
import Observation
import SwiftUI
import ThemeKit
import ThemeKitUI

@MainActor
final class EditPopover {
    let panel: ShellPanel
    private let host: NSViewController
    private let dismiss = ShellDismissMonitor()
    private var globalClick: Any?
    private let outsideClickCloses: @MainActor () -> Bool
    private let isComposing: @MainActor () -> Bool
    private let onOutsideClick: @MainActor (_ leavingFacet: Bool) -> Void
    // FACET_DEBUG trace: the panel's key edges, and where each key and each
    // mouse-down lands while it is up. An editor whose keys go nowhere shows
    // here as a keyDown routed to another window, or no keyDown at all; a row
    // right-click that opens nothing, as a mouse-down on another window, or
    // one taken while facet is not the active app.
    private var keyEdges: [NSObjectProtocol] = []
    private var keyTrace: Any?
    private var pointerTrace: Any?

    /// Build the shell around `content` (which fixes its own width), its
    /// top-left where a context menu opened at `anchor` would have its own
    /// (sill's `popupFrame`: flipped up or left where it would leave the
    /// screen). `outsideClickCloses` is consulted on every outside click: false
    /// keeps the panel (a child menu of the panel is up and owns the click).
    /// `isComposing` says that the field holds marked text (`outsideClick(on:)`).
    /// `onOutsideClick` closes the editor, and hears whether the click activates
    /// another app.
    init<Content: View>(content: Content, anchor: NSPoint,
                        outsideClickCloses: @escaping @MainActor () -> Bool,
                        isComposing: @escaping @MainActor () -> Bool,
                        onOutsideClick: @escaping @MainActor (_ leavingFacet: Bool) -> Void) {
        self.outsideClickCloses = outsideClickCloses
        self.isComposing = isComposing
        self.onOutsideClick = onOutsideClick
        var spec = WindowShellSpec(keyMode: .always, level: .popUpMenu)
        spec.hidesOnDeactivate = true
        panel = makeWindowShell(spec)
        let hc = NSHostingController(rootView: content)
        hc.sizingOptions = []            // the popover sizes the window, not the host
        host = hc
        // The first frame is the content's real size, so the panel never shows
        // at a guess and the placement flips on the true height.
        let fit = hc.sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude,
                                             height: CGFloat.greatestFiniteMagnitude))
        let size = NSSize(width: max(fit.width, 1), height: max(fit.height, 1))
        panel.contentViewController = hc
        panel.setFrame(popupFrame(at: anchor, size: size), display: false)
        // Lay out now so the SwiftUI field exists (its handle attaches) before show.
        hc.view.layoutSubtreeIfNeeded()

        dismiss.start(panel: panel, onEscape: false, onOutsideClick: true) { [weak self] in
            // The monitor does not pass its event on; it is the current one.
            self?.outsideClick(on: NSApp.currentEvent?.window)
        }
        if log.debugEnabled { startTrace() }
        // A click in ANOTHER app: the local monitor never sees it.
        globalClick = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
                let number = e.windowNumber
                let activates = Self.clickActivates(
                    e.type, modifiers: e.modifierFlags, windowLevel: Self.level(ofWindow: number))
                MainActor.assumeIsolated {
                    self?.outsideClick(on: NSApp.window(withWindowNumber: number),
                                       activatesItsApp: activates)
                }
            }
    }

    /// A click outside the panel, on `window` (nil: not a window of this process).
    ///
    /// The candidate list of Kotoeri IS a window of this process: macOS
    /// hosts it in a panel of its own class (`NSPanel.ViewBridge.rendezvous`), and
    /// both the local and the global monitor report a click on it (VMs of macOS
    /// 27.3 and 26.5, 2026-12-30). That click picks a candidate, so it must not
    /// close the editor under the conversion. facet's own windows are `ShellPanel`s,
    /// but for the editor's menu, which owns its clicks (`outsideClickCloses`), and
    /// the cover that `PanelPointerReentry` lays on the tree for 50 ms after a drag.
    /// azooKey draws its list in its own process and lets no click pick from it, so
    /// a click there counts as one in another app.
    ///
    /// `activatesItsApp`: `clickActivates`, for a click that the global monitor saw.
    func outsideClick(on window: NSWindow?, activatesItsApp: Bool = false) {
        if isComposing(), let window, !(window is ShellPanel) {
            log.debug("editPopover: click on \(type(of: window)) while composing — the input method's")
            return
        }
        if outsideClickCloses() { onOutsideClick(window == nil && activatesItsApp) }
    }

    /// Whether macOS activates the app whose window was clicked. A left click does it
    /// on a normal, floating or modal window and on the desktop. A right-click, a ⌘-click and
    /// a click on the menu bar leave facet active; so does the Dock, which activates
    /// the app of the clicked icon by itself (VMs of macOS 27.3 and 26.5, 2026-12-31).
    /// Read from the level alone, an app's window at the Dock's level or above counts as
    /// the Dock, and a panel that does not activate its app counts as one that does.
    nonisolated static func clickActivates(_ type: NSEvent.EventType, modifiers: NSEvent.ModifierFlags,
                                           windowLevel: Int) -> Bool {
        type == .leftMouseDown && !modifiers.contains(.command)
            && windowLevel < Int(CGWindowLevelForKey(.dockWindow))
    }

    /// The level of any app's window; normal for one that is gone already.
    nonisolated private static func level(ofWindow number: Int) -> Int {
        let normal = NSWindow.Level.normal.rawValue
        guard let id = CGWindowID(exactly: number),
              let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]]
        else { return normal }
        return list.first?[kCGWindowLayer as String] as? Int ?? normal
    }

    func show() {
        panel.makeKeyAndOrderFront(nil)
        if log.debugEnabled {
            let pointer = NSEvent.mouseLocation
            log.debug("editPopover shown at \(panel.frame), pointer \(pointer) "
                      + "\(panel.frame.contains(pointer) ? "inside" : "outside"), facet active \(NSApp.isActive)")
        }
    }

    /// The content's laid-out height changed: resize with the top edge pinned.
    func contentHeightChanged(_ height: CGFloat) {
        guard height > 0, abs(height - panel.frame.height) > 0.5 else { return }
        panel.setFrame(popupFrame(resizing: panel.frame, toHeight: height), display: true)
        panel.invalidateShadow()
    }

    /// A point in the content's coordinates (top-left origin, y down) on screen.
    func screenPoint(fromContent p: CGPoint) -> NSPoint {
        NSPoint(x: panel.frame.minX + p.x, y: panel.frame.maxY - p.y)
    }

    func close() {
        dismiss.stop()
        if let g = globalClick { NSEvent.removeMonitor(g) }
        globalClick = nil
        stopTrace()
        panel.orderOut(nil)
    }

    private func startTrace() {
        let nc = NotificationCenter.default
        keyEdges = [
            nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel,
                           queue: .main) { _ in log.debug("editPopover key gained") },
            nc.addObserver(forName: NSWindow.didResignKeyNotification, object: panel,
                           queue: .main) { _ in log.debug("editPopover key lost") },
            // Who took it: another facet window, or nobody (facet went inactive).
            nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil,
                           queue: .main) { [weak self] n in
                // Only Sendable values cross into the main-actor block.
                guard let object = n.object else { return }
                let obj = object as AnyObject
                let id = ObjectIdentifier(obj), kind = "\(type(of: obj))"
                MainActor.assumeIsolated {
                    guard let panel = self?.panel, id != ObjectIdentifier(panel) else { return }
                    let w = NSApp.windows.first { ObjectIdentifier($0) == id }
                    log.debug("editPopover: \(kind) took key — \(w.map { Self.describe($0) } ?? "not in NSApp.windows")")
                }
            },
            // When a window that took key lets it go, or closes.
            nc.addObserver(forName: NSWindow.didResignKeyNotification, object: nil,
                           queue: .main) { [weak self] n in
                guard let object = n.object else { return }
                let obj = object as AnyObject
                let id = ObjectIdentifier(obj), kind = "\(type(of: obj))"
                MainActor.assumeIsolated {
                    guard let panel = self?.panel, id != ObjectIdentifier(panel) else { return }
                    log.debug("editPopover: \(kind) let key go")
                }
            },
            nc.addObserver(forName: NSWindow.willCloseNotification, object: nil,
                           queue: .main) { n in
                guard let object = n.object else { return }
                let kind = "\(type(of: object as AnyObject))"
                log.debug("editPopover: \(kind) closes")
            },
            nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil,
                           queue: .main) { _ in log.debug("editPopover: facet went inactive") },
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                           queue: .main) { _ in log.debug("editPopover: facet became active") },
        ]
        keyTrace = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let target = e.window == nil ? "no window"
                : e.window === self?.panel ? "the editor" : "\(type(of: e.window!))"
            let responder = e.window?.firstResponder.map { "\(type(of: $0))" } ?? "none"
            log.debug("editPopover keyDown \(e.keyCode) → \(target), first responder \(responder)")
            return e
        }
        pointerTrace = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            let target = e.window == nil ? "no window"
                : e.window === self?.panel ? "the editor" : "\(type(of: e.window!))"
            let screen = e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? NSEvent.mouseLocation
            let button = e.type == .rightMouseDown ? "rightMouseDown" : "leftMouseDown"
            log.debug("editPopover \(button) at \(screen) → \(target), facet active \(NSApp.isActive) "
                      + "t=\(String(format: "%.3f", e.timestamp))")
            return e
        }
    }

    /// Enough about a foreign window to name its owner: the framework its
    /// class ships in, where it sits, whether it takes the mouse, and what
    /// it holds.
    private static func describe(_ w: NSWindow) -> String {
        let cls: AnyClass = type(of: w)
        let content = w.contentView.map { v in
            "\(type(of: v))[" + v.subviews.prefix(4).map { "\(type(of: $0))" }.joined(separator: ",") + "]"
        } ?? "none"
        return "from \(Bundle(for: cls).bundlePath), frame \(w.frame), level \(w.level.rawValue), "
            + "visible \(w.isVisible), ignoresMouse \(w.ignoresMouseEvents), alpha \(w.alphaValue), "
            + "style \(w.styleMask.rawValue), title \"\(w.title)\", content \(content), "
            + "first responder \(w.firstResponder.map { "\(type(of: $0))" } ?? "none")"
    }

    private func stopTrace() {
        for edge in keyEdges { NotificationCenter.default.removeObserver(edge) }
        keyEdges = []
        if let t = keyTrace { NSEvent.removeMonitor(t) }
        keyTrace = nil
        if let t = pointerTrace { NSEvent.removeMonitor(t) }
        pointerTrace = nil
    }
}

/// The card both editors draw: the theme's surface, a 1.5pt `primary` frame
/// (the panel chrome — the tree panel's frame colour), the content padded
/// inside. Reports its laid-out height so the window can follow it.
struct EditPopoverCard<Content: View>: View {
    let palette: ResolvedPalette
    let width: CGFloat
    let onHeight: (CGFloat) -> Void
    @ViewBuilder let content: () -> Content

    static var padX: CGFloat { 12 }
    static var padV: CGFloat { 10 }
    static var radius: CGFloat { 9 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.padX)
            .padding(.vertical, Self.padV)
            .background {
                ThemedBackdropView(palette: palette,
                                   in: RoundedRectangle(cornerRadius: Self.radius, style: .continuous),
                                   fill: .solid)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .inset(by: 0.75)
                    .stroke(Color(nsColor: palette.primary), lineWidth: 1.5)
            }
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
            .coordinateSpace(.named(EditPopoverSpace.name))
    }
}

/// The content coordinate space both editors measure their lists in, so a
/// row can anchor a menu on screen (`EditPopover.screenPoint(fromContent:)`).
enum EditPopoverSpace {
    static let name = "facet.editPopover"
}

extension ResolvedPalette {
    /// A SwiftUI font from the theme's font factory (keeps `FontKind`).
    /// Named apart from the stored `font` (the theme's `FontKind`).
    func swiftUIFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font {
        Font(uiFont(size, weight) as CTFont)
    }
}
