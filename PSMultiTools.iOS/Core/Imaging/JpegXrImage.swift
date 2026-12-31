import Foundation

/// JPEG XR pictures (.jxr, .wdp, .hdp). The PS5 stores its screenshots in this format while the TV shows HDR.
enum JpegXrImage {
    private static let largestReduction = 16

    /// A phone has not enough memory for more. The largest pictures of the consoles have 3840 x 2160 pixels.
    private static let maxPixels = 1 << 25

    static func isJpegXr(_ data: [UInt8]) -> Bool { JpegXrContainer.isJpegXr(data) }

    /// Size of the upright picture. The first part of the file is enough when it contains the tags.
    static func sizeOf(_ data: [UInt8]) throws -> PictureSize {
        let container = try readContainer(data)
        var width = container.width
        var height = container.height
        do {
            let header = try data.withUnsafeBufferPointer { try JpegXrHeader(reader: JpegXrBitReader($0), offset: container.imageOffset, withPackets: false) }
            width = header.width
            height = header.height
        } catch {
            if width <= 0 || height <= 0 { throw error }
            try Pictures.checkSize(width, height)
        }
        return container.orientation > 3 ? PictureSize(width: height, height: width) : PictureSize(width: width, height: height)
    }

    /// The upright picture. HDR pictures become ordinary sRGB pictures: only the parts that are brighter than white get darker.
    /// - Parameter minSize: For previews: the result can be smaller, but its longer side has at least this number of pixels. 0 for the full size.
    static func decode(_ data: [UInt8], minSize: Int = 0, operation: Operation? = nil) throws -> Picture {
        let container = try readContainer(data)
        // The profile tells if the numbers are HDR colors.
        let hasPqProfile = JpegXrProfile.isPq(data.part(container.profileOffset, container.profileLength))
        return try data.withUnsafeBufferPointer { file in
            let header = try JpegXrHeader(reader: JpegXrBitReader(file), offset: container.imageOffset, withPackets: true)
            try checkColors(header, file.count)
            var reduction = 1
            while minSize > 0 && reduction < largestReduction && max(header.width, header.height) / (reduction * 2) >= minSize { reduction *= 2 }
            try Pictures.checkSize(header.width, header.height, maxPixels: maxPixels * reduction * reduction)
            try Pictures.checkMemory(memoryFor(header, reduction))

            // Pictures with 10 bits and without a profile only come from HDR programs.
            let isPq = container.profileLength == 0 ? header.depth == .bit10 : hasPqProfile
            let decoder = JpegXrDecoder(data: file, header: header, reduction: reduction)
            var size = PictureSize(width: 0, height: 0)
            let count = decoder.width * decoder.height
            let pixels = try [UInt32](unsafeUninitializedCapacity: count) { memory, filled in
                let painter = JpegXrPainter(
                    header: header, lineWidth: decoder.width, lineCount: decoder.height, orientation: container.orientation, isPq: isPq,
                    isPremultiplied: container.isPremultiplied, pixels: UnsafeMutableBufferPointer(rebasing: memory[0..<count])
                )
                if container.alphaOffset > 0 && header.alpha == nil {
                    let alphaHeader = try JpegXrHeader(reader: JpegXrBitReader(file), offset: container.alphaOffset, withPackets: true)
                    try checkColors(alphaHeader, file.count)
                    if alphaHeader.width != header.width || alphaHeader.height != header.height || alphaHeader.alpha != nil { throw damagedPicture() }
                    try painter.readAlpha(JpegXrDecoder(data: file, header: alphaHeader, reduction: reduction), alphaHeader.depth, operation)
                }
                try decoder.decode(painter.take, operation)
                size = painter.finish()
                filled = count
            }
            return Picture(width: size.width, height: size.height, argb: pixels)
        }
    }

    /// Bytes that the decoder needs at most.
    private static func memoryFor(_ header: JpegXrHeader, _ reduction: Int) -> Int {
        // Four bytes for the finished pixel, six for the light of HDR pictures and one for the transparency. Each plane has nine lines of macroblocks in memory.
        let pixels = (header.width / reduction + 1) * (header.height / reduction + 1) * 11
        return pixels + header.columns * 9 * 256 * 4 * (header.planes.channels + 1)
    }

    private static func readContainer(_ data: [UInt8]) throws -> JpegXrContainer {
        guard let container = try JpegXrContainer.read(data) else { throw damagedPicture() }
        return container
    }

    /// Refuses colors that nobody uses for pictures, and sizes that cannot be in such a small file.
    private static func checkColors(_ header: JpegXrHeader, _ length: Int) throws {
        if header.colors == .yuv420 || header.colors == .yuv422 || header.colors == .yuv444 {
            throw FormatException(t("PS Multi Tools cannot read the JPEG XR format {0}.", String(describing: header.colors).capitalizedFirst))
        }
        // Every macroblock has at least one bit.
        if header.columns * header.rows > length * 8 { throw incompletePicture() }
    }
}
