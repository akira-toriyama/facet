import AppKit
import SwiftUI

/// Rasterise `view` in a square of `size` points through `NSHostingView` +
/// `cacheDisplay` into premultiplied RGBA8, row 0 at the top. Returns the pixel
/// reader in POINTS, so the assertions hold at any backing scale.
@MainActor
func raster(_ view: some View, size: CGFloat)
    -> (_ x: CGFloat, _ y: CGFloat) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
    let host = NSHostingView(rootView: AnyView(view.frame(width: size, height: size)))
    host.frame = NSRect(x: 0, y: 0, width: size, height: size)
    host.layoutSubtreeIfNeeded()
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    let img = rep.cgImage!
    var buf = [UInt8](repeating: 0, count: img.width * img.height * 4)
    buf.withUnsafeMutableBytes { raw in
        let ctx = CGContext(data: raw.baseAddress, width: img.width, height: img.height,
                            bitsPerComponent: 8, bytesPerRow: img.width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    }
    let scale = CGFloat(img.width) / size
    let w = img.width
    return { x, y in
        let i = (Int(y * scale) * w + Int(x * scale)) * 4
        return (buf[i], buf[i + 1], buf[i + 2], buf[i + 3])
    }
}
