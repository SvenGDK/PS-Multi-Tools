import Foundation

/// A picture in memory.
struct Picture {
    let width: Int
    let height: Int

    /// One number for each pixel, row by row, with alpha, red, green and blue from the highest to the lowest byte. So the bytes in memory are blue, green, red
    /// and alpha. The colors are not multiplied with alpha.
    let argb: [UInt32]

    init(width: Int, height: Int, argb: [UInt32]) {
        precondition(width > 0 && height > 0 && argb.count == width * height, "The number of pixels does not fit the size.")
        self.width = width
        self.height = height
        self.argb = argb
    }

    /// True when no pixel is transparent. This looks at all pixels, so code that needs it more than once keeps the result.
    var isOpaque: Bool {
        argb.withUnsafeBufferPointer { pixels in
            var start = 0
            while start < pixels.count {
                let end = min(start + 4096, pixels.count)
                var common = UInt32.max
                for i in start..<end { common &= pixels[i] }
                if common < 0xFF00_0000 { return false }
                start = end
            }
            return true
        }
    }

    /// The picture as PNG file.
    func toPng() -> [UInt8] { PngWriter.write(self) }
}

/// Width and height in pixels.
struct PictureSize: Hashable {
    let width: Int
    let height: Int
}
