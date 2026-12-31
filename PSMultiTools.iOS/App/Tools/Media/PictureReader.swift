import CoreGraphics
import ImageIO

/// Reads pictures in the size that the page shows, so large ones do not fill the memory.
enum PictureReader {
    /// A picture on the screen has at most so many pixels. They need 64 MB.
    private static let mostPixels = 16 << 20
    private static let header = 1 << 20
    private static let tail = 64
    /// iOS needs the memory for all pixels of a large picture for a moment, so the app reads only one of them at a time.
    private static let large = Lock()

    static func read(_ source: RandomSource, _ side: Int) throws -> ShownPicture {
        let header = try source.readUpTo(0, header)
        if DdsImage.isDds(header) { return try TextureReader(source, header).read(side) }
        guard let provider = providerOf(source), let file = CGImageSourceCreateWithDataProvider(provider, [kCGImageSourceShouldCache: false] as CFDictionary),
              let facts = CGImageSourceCopyPropertiesAtIndex(file, 0, nil) as? [CFString: Any], let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else {
            // This tells the user whether the file is damaged or no picture at all.
            _ = try Pictures.sizeOf(header)
            throw UserException(t("The picture is damaged."))
        }
        let scale = min(1, Double(side) / Double(max(width, height)), (Double(mostPixels) / Double(width * height)).squareRoot())
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int((Double(max(width, height)) * scale).rounded(.up))),
        ]
        let decode = { CGImageSourceCreateThumbnailAtIndex(file, 0, options as CFDictionary) }
        guard let image = width * height > mostPixels ? large.run(decode) : decode() else { throw UserException(t("The picture is damaged.")) }
        if try isCut(source) && isEmpty(image) { throw UserException(t("The picture is damaged.")) }
        // Photos of phones are stored lying and carry their direction as a number. From 5 on width and height change places.
        let isTurned = facts[kCGImagePropertyOrientation] as? Int ?? 1 > 4
        return ShownPicture(image: image, width: isTurned ? height : width, height: isTurned ? width : height)
    }

    /// Lets iOS read the parts of the file that it needs.
    private static func providerOf(_ source: RandomSource) -> CGDataProvider? {
        var calls = CGDataProviderDirectCallbacks(
            version: 0, getBytePointer: nil, releaseBytePointer: nil,
            getBytesAtPosition: { owner, target, position, count in
                let source = Unmanaged<SourceOwner>.fromOpaque(owner!).takeUnretainedValue().source
                var done = 0
                while done < count {
                    guard let read = try? source.read(Int(position) + done, target + done, count - done), read > 0 else { break }
                    done += read
                }
                return done
            },
            releaseInfo: { Unmanaged<SourceOwner>.fromOpaque($0!).release() }
        )
        return CGDataProvider(directInfo: Unmanaged.passRetained(SourceOwner(source)).toOpaque(), size: off_t(source.size), callbacks: &calls)
    }

    /// iOS shows as much as it can read of a damaged file, and that can be nothing at all.
    private static func isEmpty(_ image: CGImage) -> Bool {
        let width = image.width, height = image.height
        var pixels = [UInt32](repeating: 0, count: width * height)
        let isDrawn = pixels.withUnsafeMutableBytes { memory in
            let layout = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            guard let context = CGContext(data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: layout) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        // The alpha value is the last of the four bytes. Black and transparent pixels have nothing else.
        return isDrawn && pixels.allSatisfy { $0.bigEndian >> 8 == 0 }
    }

    /// True when the end of a PNG or JPG file is missing.
    private static func isCut(_ source: RandomSource) throws -> Bool {
        let end = try source.readUpTo(max(0, source.size - tail), tail)
        return try source.readUpTo(0, 1).first == 0x89 ? end.indexOf("IEND".latin1) < 0 : end.indexOf([0xFF, 0xD9]) < 0
    }
}

private final class SourceOwner {
    let source: RandomSource

    init(_ source: RandomSource) { self.source = source }
}

/// Reads a texture (DDS) in the size that the page shows. Most textures contain smaller versions of themselves, then one of them is enough.
/// This decodes all others in strips, because a complete one can need more memory than a device has.
private struct TextureReader {
    /// Textures without compression are small in practice.
    private static let maxPlain = (128 << 20) + 256

    private let source: RandomSource
    private let header: [UInt8]
    private let width: Int
    private let height: Int
    private let dataStart: Int
    /// Bytes of 4 x 4 pixels, 0 when the file has the pixels one by one.
    private let blockSize: Int

    init(_ source: RandomSource, _ header: [UInt8]) {
        self.source = source
        self.header = header
        width = header.u32le(16)
        height = header.u32le(12)
        let name = header.i32le(80) & 4 != 0 ? header.text(84, 4, encoding: .isoLatin1) : ""
        let isNew = name == "DX10" && header.count >= 148
        dataStart = isNew ? 148 : 128
        blockSize = Self.blockSizeOf(name, isNew ? header.u32le(128) : 0)
    }

    private static func blockSizeOf(_ name: String, _ format: Int) -> Int {
        switch name {
        case "DXT1", "ATI1", "BC4U": return 8
        case "DXT2", "DXT3", "DXT4", "DXT5", "ATI2", "BC5U": return 16
        case "DX10":
            switch format {
            case 70...72, 79...81: return 8
            case 73...78, 82...84, 94...99: return 16
            default: return 0
            }
        default: return 0
        }
    }

    func read(_ side: Int) throws -> ShownPicture {
        let size = try DdsImage.sizeOf(header)
        let picture = try blockSize == 0 ? DdsImage.decode(source.readUpTo(0, Self.maxPlain)).smaller(side) : readBlocks(side)
        guard let image = picture.cgImage() else { throw UserException(t("The picture is damaged.")) }
        return ShownPicture(image: image, width: size.width, height: size.height)
    }

    private func readBlocks(_ side: Int) throws -> Picture {
        var level = 0, start = dataStart
        let levels = min(max(header.i32le(28), 1), 16)
        while level + 1 < levels && max(width, height) >> (level + 1) >= side {
            let next = start + bytesOf(width >> level, height >> level)
            if next + bytesOf(width >> (level + 1), height >> (level + 1)) > source.size { break }
            start = next
            level += 1
        }
        return try readLevel(max(1, width >> level), max(1, height >> level), start, side)
    }

    private func bytesOf(_ width: Int, _ height: Int) -> Int { blocksOf(width) * blocksOf(height) * blockSize }

    private func blocksOf(_ pixels: Int) -> Int { (max(1, pixels) + 3) / 4 }

    private func readLevel(_ width: Int, _ height: Int, _ start: Int, _ side: Int) throws -> Picture {
        let step = max(1, max(width, height) / side)
        if step == 1 { return try decode(width, height, start) }
        let line = blocksOf(width) * blockSize
        let newWidth = max(1, width / step), newHeight = max(1, height / step)
        var pixels = [UInt32](repeating: 0, count: newWidth * newHeight)
        // A strip has complete blocks and complete squares of the result.
        let rows = step * 4 * max(1, 16 / step)
        for row in stride(from: 0, to: height, by: rows) {
            let strip = try autoreleasepool { try decode(width, min(rows, height - row), start + row / 4 * line) }
            Self.shrink(strip, step, &pixels, newWidth, row / step)
        }
        return Picture(width: newWidth, height: newHeight, argb: pixels)
    }

    /// Decodes a part of the texture as a file of its own.
    private func decode(_ width: Int, _ height: Int, _ start: Int) throws -> Picture {
        let size = bytesOf(width, height)
        if source.size - start < size { throw UserException(t("The DDS picture is incomplete.")) }
        var part = bytes(dataStart + size)
        part.put(0, header, count: dataStart)
        part.putI32le(12, height)
        part.putI32le(16, width)
        part.putI32le(28, 1)
        try source.readFully(start, &part, offset: dataStart, count: size)
        return try DdsImage.decode(part)
    }

    /// Writes the mean color of each square into the result. Colors count as much as they are visible, so transparent parts leave no dark edges.
    private static func shrink(_ strip: Picture, _ step: Int, _ result: inout [UInt32], _ width: Int, _ firstRow: Int) {
        let stripWidth = strip.width, stripHeight = strip.height
        // Very wide or high textures can have fewer pixels than a square on their short side.
        let rows = min((stripHeight + step - 1) / step, result.count / width - firstRow)
        if rows <= 0 { return }
        result.withUnsafeMutableBufferPointer { result in
            strip.argb.withUnsafeBufferPointer { source in
                for y in 0..<rows {
                    let top = y * step, bottom = min(top + step, stripHeight)
                    for x in 0..<width {
                        var alpha = 0, red = 0, green = 0, blue = 0
                        let left = x * step, right = min(left + step, stripWidth)
                        for row in top..<bottom {
                            for i in row * stripWidth + left..<row * stripWidth + right {
                                let pixel = Int(source[i]), part = pixel >> 24
                                alpha &+= part
                                red &+= (pixel >> 16 & 255) &* part
                                green &+= (pixel >> 8 & 255) &* part
                                blue &+= (pixel & 255) &* part
                            }
                        }
                        if alpha == 0 { continue }
                        let opacity = alpha / ((bottom - top) * (right - left))
                        result[(firstRow + y) * width + x] = UInt32(opacity << 24 | (red / alpha) << 16 | (green / alpha) << 8 | blue / alpha)
                    }
                }
            }
        }
    }
}
