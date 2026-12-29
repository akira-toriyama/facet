// The pinned "Desktop N" band at the top of the tree panel — the panel's
// drag-to-move grip plus the mac-desktop label. It used to be row 0 of the
// scrolling AppKit tree, which meant a long workspace list scrolled the only
// panel-move handle off-screen, so the panel host keeps it OUTSIDE the list
// (a sibling in the chrome) and pins it to the top.
//
// This view draws the grip dots, the label and a hairline divider, and is a grab
// area. The gestures are the host's (FacetApp's PanelHost, in its mouse
// monitor): a drag hands off to the window server (`performDrag(with:)`, which
// needs the AppKit mouse-down event), a double-click resets the panel geometry
// and a right-click opens the desktop menu (SwiftUI has no secondary click).

import SwiftUI
import AppKit
import FacetView
import ThemeKitUI

public struct DesktopBandView: View {
    /// Mac-desktop ordinal shown as "Desktop N"; nil → blank (SkyLight
    /// unavailable).
    public var ordinal: Int?
    public var palette: ResolvedPalette
    /// The pointer is over the band: the grip takes the accent.
    @ViewState private var hot = false

    /// Height the band reserves at the panel top; the host lays the list out
    /// below it.
    public static let height: CGFloat = desktopBandH

    public init(ordinal: Int?, palette: ResolvedPalette) {
        self.ordinal = ordinal
        self.palette = palette
    }

    public var body: some View {
        // Grip + label centred in the zone above the divider, which sits
        // `desktopBandDividerPad` up from the bottom edge.
        let zoneH = Self.height - desktopBandDividerPad
        ZStack(alignment: .topLeading) {
            HStack(spacing: desktopBandLabelGap) {
                GripDots(tallForm: false,
                         color: Color(nsColor: hot ? palette.primary : palette.muted),
                         alpha: hot ? 0.85 : 0.45)
                    .frame(width: headerGripW, height: zoneH)
                Text(desktopBandLabel(ordinal))
                    .font(Font(palette.uiFont(desktopBandFontSize, .bold)))
                    .kerning(0.5)
                    .foregroundColor(Color(nsColor: palette.foreground))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, rowPadX)
            .frame(height: zoneH)
            GeometryReader { geo in
                Path { p in
                    p.move(to: CGPoint(x: rowPadX, y: zoneH))
                    p.addLine(to: CGPoint(x: geo.size.width - rowPadX, y: zoneH))
                }
                .stroke(Color(nsColor: palette.border), lineWidth: 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay {
            // The outer sliver keeps the OS resize cursor.
            PanelGrabArea().padding([.horizontal, .top], treePanelResizeBand)
        }
        .onHover { hot = $0 }
    }
}

/// The band's label: "Desktop N", or empty when the ordinal is unknown.
public func desktopBandLabel(_ ordinal: Int?) -> String {
    ordinal.map { "Desktop \($0)" } ?? ""
}
