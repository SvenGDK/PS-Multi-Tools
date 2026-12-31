import Accelerate
import ImageIO

/// Pictures of the user for a shortcut: photos, screenshots and textures of the consoles.
struct ShortcutPictures: PictureConverter {
    func toPng(_ picture: [UInt8], _ width: Int, _ height: Int) throws -> [UInt8] { try Self.decode(picture, width, height).toPng() }

    /// A picture that the builder can read. iOS knows more formats, for example the photos of its camera (HEIC). They become PNG files.
    static func forBuilder(_ picture: [UInt8]) throws -> [UInt8] {
        if (try? Pictures.sizeOf(picture)) != nil { return picture }
        let size = try sizeOf(picture)
        let factor = min(1, Double(Ps5Shortcut.backgroundWidth) / Double(max(size.width, size.height)))
        return try decode(picture, max(1, Int(Double(size.width) * factor)), max(1, Int(Double(size.height) * factor))).toPng()
    }

    /// The upright picture in an exact size. It fills the size, and what stands out is cut off.
    static func decode(_ picture: [UInt8], _ width: Int, _ height: Int) throws -> Picture {
        let size = try sizeOf(picture)
        // A long picture has to be read large enough for its short side.
        let needed = Double(max(size.width, size.height)) * max(Double(width) / Double(size.width), Double(height) / Double(size.height))
        guard let source = read(picture, max(1, Int(needed.rounded(.up)))) else { throw damaged }
        let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(source.alphaInfo)
        var pixels = [UInt32](repeating: 0, count: width * height)
        let isDrawn = pixels.withUnsafeMutableBytes { draw(source, $0.baseAddress!, width, height, isOpaque) }
        if !isDrawn { throw damaged }
        return Picture(width: width, height: height, argb: pixels)
    }

    private static var damaged: UserException { UserException(t("The picture is damaged.")) }

    private static func draw(_ source: CGImage, _ memory: UnsafeMutableRawPointer, _ width: Int, _ height: Int, _ isOpaque: Bool) -> Bool {
        let alpha: CGImageAlphaInfo = isOpaque ? .noneSkipFirst : .premultipliedFirst
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: memory, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return false }
        let factor = max(Double(width) / Double(source.width), Double(height) / Double(source.height))
        let drawn = CGSize(width: Double(source.width) * factor, height: Double(source.height) * factor)
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: (Double(width) - drawn.width) / 2, y: (Double(height) - drawn.height) / 2, width: drawn.width, height: drawn.height))
        if isOpaque {
            // The byte for transparency has no meaning in such a picture.
            let pixels = memory.assumingMemoryBound(to: UInt32.self)
            for i in 0..<width * height { pixels[i] |= 0xFF00_0000 }
            return true
        }
        // The system multiplies the colors with their transparency, PNG files do not. The transparency is the last byte here, and the order of the colors does not matter.
        var buffer = vImage_Buffer(data: memory, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
        return vImageUnpremultiplyData_RGBA8888(&buffer, &buffer, vImage_Flags(kvImageNoFlags)) == kvImageNoError
    }

    /// - Parameter needed: Pixels of the longer side.
    private static func read(_ picture: [UInt8], _ needed: Int) -> CGImage? {
        // The formats of the consoles only get smaller in large steps, which would cost quality.
        if DdsImage.isDds(picture) { return (try? DdsImage.decode(picture))?.cgImage() }
        if JpegXrImage.isJpegXr(picture) { return (try? JpegXrImage.decode(picture, minSize: needed))?.cgImage() }
        return Bitmaps.decode(picture, needed)
    }

    /// The size of the upright picture.
    private static func sizeOf(_ picture: [UInt8]) throws -> PictureSize {
        if JpegXrImage.isJpegXr(picture) { return try JpegXrImage.sizeOf(picture) }
        if !DdsImage.isDds(picture), let source = CGImageSourceCreateWithData(Data(picture) as CFData, nil),
           let values = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = values[kCGImagePropertyPixelWidth] as? Int, let height = values[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 {
            // Cameras store every photo as the sensor sees it, together with a number from 1 to 8. From 5 on the photo lies on its side.
            let isLying = values[kCGImagePropertyOrientation] as? Int ?? 1 >= 5
            return isLying ? PictureSize(width: height, height: width) : PictureSize(width: width, height: height)
        }
        // Also tells the user which formats work.
        return try Pictures.sizeOf(picture)
    }
}
