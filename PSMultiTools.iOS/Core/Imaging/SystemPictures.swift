import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Reads pictures with the decoders of the system. They know more formats than ``Pictures``, for example the photos of iPhones (HEIC), but not the textures and HDR
/// screenshots of the consoles, so those use the own decoders. Photos that are stored lying stand upright in every result.
struct SystemPictures: PictureConverter {
    /// The picture with at least `size` pixels at its longer side when it has that many, but not much larger. Nil when the data is no picture.
    static func decode(_ data: [UInt8], _ size: Int) -> CGImage? {
        // The copies that the system makes on the way are large, so they must not wait for the end of the thread.
        autoreleasepool { read(data, size) }
    }

    private static func read(_ data: [UInt8], _ size: Int) -> CGImage? {
        if JpegXrImage.isJpegXr(data) { return try? JpegXrImage.decode(data, minSize: size).cgImage() }
        if DdsImage.isDds(data) {
            guard let picture = try? DdsImage.decode(data) else { return nil }
            let longer = max(picture.width, picture.height)
            let step = max(1, longer / max(1, size))
            return picture.smaller((longer + step - 1) / step).cgImage()
        }
        guard let (source, index) = open(data), let known = sizeOf(source, index) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(1, size), max(known.width, known.height)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
    }

    /// The picture in an exact size. It fills the size, and what stands out is cut off.
    static func decode(_ data: [UInt8], _ width: Int, _ height: Int) throws -> Picture {
        let size = try sizeOf(data)
        // A long picture has to be read large enough for its short side.
        let factor = max(Double(width) / Double(size.width), Double(height) / Double(size.height))
        let needed = Int((Double(max(size.width, size.height)) * factor).rounded(.up))
        guard let image = decode(data, max(1, needed)), let picture = Picture(image: image, width: width, height: height) else { throw damaged() }
        return picture
    }

    /// The picture as PNG file in an exact size, for the content of packages.
    func toPng(_ picture: [UInt8], _ width: Int, _ height: Int) throws -> [UInt8] { try Self.decode(picture, width, height).toPng() }

    /// The picture as JPG file in its own size.
    static func toJpg(_ picture: [UInt8]) throws -> [UInt8] {
        guard let image = decode(picture, .max) else { throw damaged() }
        let data = NSMutableData()
        if let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
            if CGImageDestinationFinalize(target) { return [UInt8](data as Data) }
        }
        throw UserException(t("The picture could not be written as JPG."))
    }

    /// A picture that the builder for packages can read. All formats that only the system knows become PNG files.
    static func forBuilder(_ picture: [UInt8]) throws -> [UInt8] {
        if (try? Pictures.sizeOf(picture)) != nil { return picture }
        let size = try sizeOf(picture)
        let factor = min(1, Double(Ps5Shortcut.backgroundWidth) / Double(max(size.width, size.height)))
        return try decode(picture, max(1, Int(Double(size.width) * factor)), max(1, Int(Double(size.height) * factor))).toPng()
    }

    private static func damaged() -> UserException { UserException(t("The picture is damaged.")) }

    /// The size of the upright picture. The error tells which formats work.
    private static func sizeOf(_ data: [UInt8]) throws -> PictureSize {
        if !DdsImage.isDds(data) && !JpegXrImage.isJpegXr(data), let (source, index) = open(data), let size = sizeOf(source, index) { return size }
        return try Pictures.sizeOf(data)
    }

    private static func sizeOf(_ source: CGImageSource, _ index: Int) -> PictureSize? {
        guard let values = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any], let width = values[kCGImagePropertyPixelWidth] as? Int,
              let height = values[kCGImagePropertyPixelHeight] as? Int, width > 0 && height > 0 else { return nil }
        // Cameras store every photo as the sensor sees it, together with a number from 1 to 8. From 5 on the photo lies on its side.
        let direction = values[kCGImagePropertyOrientation] as? Int ?? 1
        return direction > 4 ? PictureSize(width: height, height: width) : PictureSize(width: width, height: height)
    }

    /// The reader of the system and the number of the main picture. Icons have several sizes, there it is the largest one.
    private static func open(_ data: [UInt8]) -> (CGImageSource, Int)? {
        guard let source = CGImageSourceCreateWithData(Data(data) as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        if CGImageSourceGetType(source) as String? != UTType.ico.identifier { return (source, CGImageSourceGetPrimaryImageIndex(source)) }
        let sizes = (0..<CGImageSourceGetCount(source)).map { index in sizeOf(source, index).map { $0.width * $0.height } ?? 0 }
        return (source, sizes.indices.max { sizes[$0] < sizes[$1] } ?? 0)
    }
}
