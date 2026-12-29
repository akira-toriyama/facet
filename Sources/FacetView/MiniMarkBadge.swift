// The window-mark badge on a mini thumbnail, shared by the grid and the rail
// so it reads the same in both.

import SwiftUI
import AppKit
import PaletteKit

/// The tiny window-mark badge: an accent pill holding the mark, its text cut
/// off with "…" when the thumb is too narrow, else an accent dot — a marked
/// window stays signalled even in the smallest cells (M9-5 #3).
public struct MiniMarkBadge: View {
    let mark: String
    let thumbSize: CGSize
    let pal: PaletteKit.ResolvedPalette

    public init(mark: String, thumbSize: CGSize, pal: PaletteKit.ResolvedPalette) {
        self.mark = mark
        self.thumbSize = thumbSize
        self.pal = pal
    }

    public var body: some View {
        Group {
            if miniMarkPillFits(thumbSize) {
                Text(mark)
                    .font(Font(pal.uiFont(7, .bold)))
                    .foregroundColor(Color(nsColor: pal.primary))
                    .lineLimit(1)
                    .padding(.horizontal, 3)
                    .frame(height: miniMarkPillHeight)
                    .background(
                        Capsule().fill(Color(nsColor: pal.background ?? .black).opacity(0.6)))
                    .overlay(
                        Capsule().stroke(Color(nsColor: pal.primary), lineWidth: 0.75))
            } else {
                Circle()
                    .fill(Color(nsColor: pal.primary))
                    .frame(width: 4, height: 4)
            }
        }
        .padding(miniMarkInset)
    }
}

/// The badge's inset from the thumb's edges.
let miniMarkInset: CGFloat = 2
let miniMarkPillHeight: CGFloat = 9
/// The narrowest pill worth drawing: its 3 pt side paddings plus a sliver.
let miniMarkPillMinWidth: CGFloat = 8

/// Whether the thumb has room for the pill. The mark's length plays no part:
/// a long mark truncates inside the pill rather than falling back to the dot.
func miniMarkPillFits(_ thumb: CGSize) -> Bool {
    thumb.width - miniMarkInset * 2 >= miniMarkPillMinWidth
        && thumb.height - miniMarkInset * 2 >= miniMarkPillHeight
}
