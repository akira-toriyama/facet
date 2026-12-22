// Real-window DnD prediction overlay (Frame C PR-3, the showpiece).
//
// While the user drags a tiled window, this shows the layout that WILL
// result if they drop right now — HazeOver-style: a dark veil dims the
// whole tiled area, and the windows the drop MOVES are punched back to
// clear so they stand out (spotlit), outlined in the DnD palette. The
// frames come from the backend's `predictedDrop`, which runs the SAME
// swap / insert + tiling math the commit runs, so "what you see is what
// lands" (no drift).
//
// The window is sill's overlay shell (`OverlayShell`, t-yv9m): click-through,
// never key, never activates facet, no shadow, at `.statusBar`, so it floats
// above the desktop windows while facet stays fully operable. The veil is the
// SwiftUI `DndPredictionView`; which rects it cuts and outlines is the pure
// `dndPredictionSlots`. Palette echoes the tree DnD: the dragged window (X)
// gets a solid accent outline, the windows it reshapes get a dashed secondary
// outline.

import AppKit
import SwiftUI
import FacetCore
import ThemeKit
import ThemeKitUI

@MainActor
public final class DndPredictionOverlay {
    private let shell = OverlayShell(rootView: DndPredictionView())

    /// Per-surface palette (PR-B). The Controller wires the tree box —
    /// the drag-prediction outline echoes the tree DnD palette.
    public var paletteBox: PaletteBox!

    public init() {}

    /// Show the predicted layout. `screen` bounds the dimmed area and
    /// `frames` are the predicted window rects — both AppKit screen
    /// coords (bottom-left origin). `dragged` is the grabbed window;
    /// `affected` are the other windows the drop relocates. Only those
    /// are spotlit (cut out of the veil); everything else is dimmed.
    public func show(screen: NSRect, frames: [WindowID: NSRect],
                     dragged: WindowID, affected: Set<WindowID>) {
        let pal = paletteBox.pal
        let slots = dndPredictionSlots(frames: frames, dragged: dragged,
                                       affected: affected, overlayFrame: screen)
        if !shell.isVisible {
            log.debug("dndOverlay show slots=\(slots.count) frame=\(screen)")
        }
        shell.rootView = DndPredictionView(
            slots: slots,
            primary: Color(nsColor: pal.primary),
            secondary: Color(nsColor: pal.secondary))
        shell.show(at: screen)                // orderFrontRegardless: never key
    }

    public func hide() {
        shell.hide()
    }
}

/// One spotlit window of the prediction: its predicted rect in the overlay's
/// own content space (top-left origin, y down) and whether it is the window
/// being dragged.
public struct DndPredictionSlot: Equatable, Sendable {
    public let window: WindowID
    public let rect: CGRect
    public let isDragged: Bool
}

/// The windows the drop moves — `dragged` and every `affected` window that has
/// a predicted frame — with their frames (AppKit screen space) re-expressed in
/// the content space of an overlay whose frame is `overlayFrame`. Every other
/// window in `frames` stays under the veil and is not returned.
///
/// The order is the draw order: the reshaped windows by window id, then the
/// dragged one, so its solid outline lands on top wherever two outlines meet.
public func dndPredictionSlots(frames: [WindowID: CGRect], dragged: WindowID,
                               affected: Set<WindowID>,
                               overlayFrame: CGRect) -> [DndPredictionSlot] {
    let others = affected.subtracting([dragged])
        .compactMap { id in frames[id].map { (id, $0) } }
        .sorted { $0.0.serverID < $1.0.serverID }
        .map { DndPredictionSlot(window: $0.0, rect: overlayLocalRect($0.1, in: overlayFrame),
                                 isDragged: false) }
    let top = frames[dragged].map {
        DndPredictionSlot(window: dragged, rect: overlayLocalRect($0, in: overlayFrame),
                          isDragged: true)
    }
    return others + (top.map { [$0] } ?? [])
}

/// The veil: black at 50 % over the whole overlay with each slot cut out
/// (even-odd), then the outlines — solid 2 pt `primary` for the dragged
/// window, dashed 1.5 pt `secondary` for the windows it reshapes. Draws
/// nothing when there is no slot.
struct DndPredictionView: View {
    var slots: [DndPredictionSlot] = []
    var primary: Color = .clear
    var secondary: Color = .clear

    var body: some View {
        Canvas { ctx, size in
            guard !slots.isEmpty else { return }
            var veil = Path(CGRect(origin: .zero, size: size))
            for slot in slots { veil.addPath(slotPath(slot.rect)) }
            ctx.fill(veil, with: .color(.black.opacity(0.5)), style: FillStyle(eoFill: true))
            for slot in slots {
                if slot.isDragged {
                    ctx.stroke(slotPath(slot.rect), with: .color(primary), lineWidth: 2)
                } else {
                    ctx.stroke(slotPath(slot.rect), with: .color(secondary),
                               style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
        }
    }

    private func slotPath(_ rect: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: 4, style: .circular)
    }
}
