import CoreGraphics
import Foundation

private let sRgb = CGColorSpace(name: CGColorSpace.sRGB)!

/// The way to and from the images of the system.
extension Picture {
    /// The picture as image of the system. It shares the pixels with this one, so it needs no more memory.
    func cgImage() -> CGImage? {
        // The provider keeps the list of pixels until the system has no more use for the image. Nobody can change the list, so its place in memory stays the same.
        let owner = Unmanaged.passRetained(PixelOwner(argb))
        let release: CGDataProviderReleaseDataCallback = { owner, _, _ in Unmanaged<PixelOwner>.fromOpaque(owner!).release() }
        let provider = owner.takeUnretainedValue().pixels.withUnsafeBytes { pixels in
            CGDataProvider(dataInfo: owner.toOpaque(), data: pixels.baseAddress!, size: pixels.count, releaseData: release)
        }
        guard let provider else {
            owner.release()
            return nil
        }
        let alpha = isOpaque ? CGImageAlphaInfo.noneSkipFirst : .first
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: sRgb,
            bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: provider, decode: nil, shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    /// Draws an image of the system in an exact size. It fills the size, and what stands out is cut off. Nil when the system refuses the size.
    init?(image: CGImage, width: Int, height: Int) {
        let hasAlpha = ![CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let count = width * height
        let pixels = [UInt32](unsafeUninitializedCapacity: count) { memory, filled in
            memory.initialize(repeating: 0)
            let alpha = hasAlpha ? CGImageAlphaInfo.premultipliedFirst : .noneSkipFirst
            guard let bitmap = CGContext(
                data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: sRgb,
                bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return }
            let factor = max(Double(width) / Double(image.width), Double(height) / Double(image.height))
            let size = CGSize(width: Double(image.width) * factor, height: Double(image.height) * factor)
            bitmap.interpolationQuality = .high
            bitmap.draw(image, in: CGRect(origin: CGPoint(x: (Double(width) - size.width) / 2, y: (Double(height) - size.height) / 2), size: size))
            for i in 0..<count { memory[i] = hasAlpha ? withoutAlpha(memory[i]) : memory[i] | 0xFF00_0000 }
            filled = count
        }
        if pixels.isEmpty { return nil }
        self.init(width: width, height: height, argb: pixels)
    }
}

private final class PixelOwner {
    let pixels: [UInt32]

    init(_ pixels: [UInt32]) { self.pixels = pixels }
}

/// The system multiplies the colors of what it draws with alpha. This gives them their own value back.
private func withoutAlpha(_ pixel: UInt32) -> UInt32 {
    let alpha = pixel >> 24
    if alpha == 0 { return 0 }
    if alpha == 255 { return pixel }
    func part(_ shift: UInt32) -> UInt32 { min(255, ((pixel >> shift & 255) * 255 + alpha / 2) / alpha) << shift }
    return alpha << 24 | part(16) | part(8) | part(0)
}
