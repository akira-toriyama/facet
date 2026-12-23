// The card a lifted window is drawn as while it is dragged over the grid or
// the rail. The two overviews place it, and send it home, on their own.

import SwiftUI
import AppKit
import PaletteKit

/// What the card shows of the window it stands for.
public enum WindowGhostContent {
    /// The window's cached screen capture, stretched over the card like the
    /// thumb it was lifted from.
    case capture(NSImage)
    /// No capture yet: the app's icon, centred on an accent tile.
    case icon(NSImage)
    /// No capture and no icon: the accent tile alone.
    case blank
}

/// How much larger than its thumb the card is (the dnd-kit "lift").
let windowGhostLift: CGFloat = 1.06

/// Side of the icon on a card of `card` size. A fixed cap, not a share of the
/// card: an icon stretched over the card no longer reads as the app's.
func windowGhostIconSide(card: CGSize) -> CGFloat {
    max(16, min(min(card.width, card.height) - 8, 48))
}

public struct WindowGhostCard: View {
    let content: WindowGhostContent
    let card: CGSize
    let palette: ResolvedPalette

    /// `thumbSize` is the size of the thumb the window was lifted from.
    public init(content: WindowGhostContent, thumbSize: CGSize,
                palette: ResolvedPalette) {
        self.content = content
        self.card = CGSize(width: thumbSize.width * windowGhostLift,
                           height: thumbSize.height * windowGhostLift)
        self.palette = palette
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        ZStack {
            switch content {
            case .capture(let img):
                Color.black.opacity(0.15)
                Image(nsImage: img)
                    .resizable()
            case .icon(let icon):
                accentTile
                let side = windowGhostIconSide(card: card)
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: side, height: side)
            case .blank:
                accentTile
            }
        }
        .frame(width: card.width, height: card.height)
        .clipShape(shape)                  // the icon's 16 pt floor can overhang
        .overlay {
            shape.strokeBorder(Color(nsColor: palette.primary), lineWidth: 1.5)
        }
        .compositingGroup()                // one shadow, of the card
        .shadow(color: .black.opacity(0.45), radius: 14, y: 4)
    }

    private var accentTile: some View {
        Color(nsColor: palette.primary).opacity(0.45)
    }
}
