import AppKit
import SwiftUI

/// A SwiftUI view rendered off screen through `NSHostingView`, read back pixel
/// by pixel in points from the top left.
@MainActor
struct RenderedView {
    struct Pixel: Equatable {
        let red, green, blue, alpha: UInt8

        /// The largest difference in one channel.
        func distance(to other: Pixel) -> Int {
            [(red, other.red), (green, other.green),
             (blue, other.blue), (alpha, other.alpha)]
                .map { abs(Int($0.0) - Int($0.1)) }.max()!
        }
    }

    private let size: CGSize
    private let scale: CGFloat
    private let rowPixels: Int
    private let bytes: [UInt8]

    init(_ view: some View, size: CGSize) {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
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
        self.size = size
        scale = CGFloat(img.width) / size.width
        rowPixels = img.width
        bytes = buf
    }

    /// The column at `x` points: for each point row, its device pixels.
    func column(x: CGFloat) -> [[Pixel]] {
        let col = Int(x * scale)
        return (0..<Int(size.height)).map { y in
            (Int(CGFloat(y) * scale)..<Int(CGFloat(y + 1) * scale)).map { row in
                let i = (row * rowPixels + col) * 4
                return Pixel(red: bytes[i], green: bytes[i + 1],
                             blue: bytes[i + 2], alpha: bytes[i + 3])
            }
        }
    }
}
