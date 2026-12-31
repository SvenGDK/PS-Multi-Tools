// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Reads PNG pictures for the DDS versions of icon0.png, pic0.png, pic1.png and pic2.png. All color types, bit depths and filters work, also transparency and
/// interlaced pictures. The result has the exact colors of the file, which the decoder of the system does not give for transparent pixels.
struct PngDecoder {
    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    // Color types.
    private static let gray = 0
    private static let color = 2
    private static let indexed = 3
    private static let grayAlpha = 4
    private static let colorAlpha = 6

    /// Packed data never gets smaller than this part of its size.
    private static let bestRatio = 1032

    /// The first column and row of a pass of an interlaced picture, and the distance to the next ones.
    private struct Pass {
        let left: Int
        let top: Int
        let stepX: Int
        let stepY: Int
    }

    private static let passes = [
        Pass(left: 0, top: 0, stepX: 8, stepY: 8), Pass(left: 4, top: 0, stepX: 8, stepY: 8), Pass(left: 0, top: 4, stepX: 4, stepY: 8),
        Pass(left: 2, top: 0, stepX: 4, stepY: 4), Pass(left: 0, top: 2, stepX: 2, stepY: 4), Pass(left: 1, top: 0, stepX: 2, stepY: 2),
        Pass(left: 0, top: 1, stepX: 1, stepY: 2),
    ]

    private let file: [UInt8]
    private var width = 0
    private var height = 0
    private var bitDepth = 0
    private var colorType = -1
    private var interlace = 0
    private var palette: [UInt8]?
    private var paletteAlpha: [UInt8] = []
    private var transparentColor: [UInt8] = []

    /// Samples of a pixel.
    private var channels = 0

    /// Fails with a ``FormatException`` or an error of the decompression when the picture is damaged.
    static func decode(_ file: [UInt8]) throws -> Picture {
        var decoder = PngDecoder(file: file)
        return try decoder.decode()
    }

    private init(file: [UInt8]) { self.file = file }

    private mutating func decode() throws -> Picture {
        if !file.hasAt(0, Self.signature) { throw FormatException(t(mark("LibProsperoPkg", "This is not a PNG picture."))) }
        let data = try readChunks()
        if width <= 0 || height <= 0 { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has no pixels."))) }
        if colorType == Self.indexed && palette == nil { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has no palette."))) }
        try checkBitDepth()
        switch colorType {
        case Self.color: channels = 3
        case Self.grayAlpha: channels = 2
        case Self.colorAlpha: channels = 4
        default: channels = 1
        }
        let packedSize = data.reduce(0) { $0 + $1.count }
        if packedSize < 2 { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has no data."))) }
        // The console has no larger pictures than 3840 x 2160, and one that fills the memory of the app cannot be used either. The product of the sides of a damaged
        // picture can be too large for a number.
        let most = min(Workers.memoryOfApp / 3, Int(Int32.max)) / 4
        if width > most / height { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is too large."))) }
        // The sides of a damaged picture can be wrong. This saves the memory for pixels that cannot be there.
        if width * height * bitDepth * channels / 8 > packedSize * Self.bestRatio { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is not complete."))) }

        let input = PixelInput(file, data)
        defer { input.close() }
        let pixels = try [UInt32](unsafeUninitializedCapacity: width * height) { pixels, count in
            pixels.initialize(repeating: 0)
            count = pixels.count
            switch interlace {
            case 0: try decodePass(input, width, height, Pass(left: 0, top: 0, stepX: 1, stepY: 1), pixels.baseAddress!)
            case 1:
                for pass in Self.passes {
                    let passWidth = (width - pass.left + pass.stepX - 1) / pass.stepX
                    let passHeight = (height - pass.top + pass.stepY - 1) / pass.stepY
                    if passWidth > 0 && passHeight > 0 { try decodePass(input, passWidth, passHeight, pass, pixels.baseAddress!) }
                }
            default: throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has an unknown order of its lines.")))
            }
        }
        try input.readToEnd()
        return Picture(width: width, height: height, argb: pixels)
    }

    /// Reads everything in front of the pixels and returns the places of the packed ones.
    private mutating func readChunks() throws -> [Range<Int>] {
        var data: [Range<Int>] = []
        var hasHeader = false
        var position = Self.signature.count
        while position + 8 <= file.count {
            let size = file.i32be(position)
            let start = position + 8
            if size < 0 || start + size + 4 > file.count { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is not complete."))) }
            if file.hasAt(position + 4, "IHDR") {
                if size < 13 { throw FormatException(t(mark("LibProsperoPkg", "The header of the PNG picture is damaged."))) }
                width = file.i32be(start)
                height = file.i32be(start + 4)
                bitDepth = file.u8(start + 8)
                colorType = file.u8(start + 9)
                if file.u8(start + 10) != 0 { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has an unknown compression."))) }
                if file.u8(start + 11) != 0 { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has an unknown filter."))) }
                interlace = file.u8(start + 12)
                hasHeader = true
            } else if file.hasAt(position + 4, "PLTE") {
                palette = file.part(start, size)
            } else if file.hasAt(position + 4, "tRNS") {
                if colorType == Self.indexed { paletteAlpha = file.part(start, size) } else { transparentColor = file.part(start, size) }
            } else if file.hasAt(position + 4, "IDAT") {
                data.append(start..<(start + size))
            } else if file.hasAt(position + 4, "IEND") {
                break
            }
            // The checksum behind the data is not used.
            position = start + size + 4
        }
        if !hasHeader { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has no header."))) }
        return data
    }

    private func checkBitDepth() throws {
        let possible: [Int]
        switch colorType {
        case Self.gray: possible = [1, 2, 4, 8, 16]
        case Self.indexed: possible = [1, 2, 4, 8]
        case Self.color, Self.grayAlpha, Self.colorAlpha: possible = [8, 16]
        default: possible = []
        }
        if possible.contains(bitDepth) { return }
        throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has {0} bits, which is not possible for the color type {1}."), bitDepth, colorType))
    }

    /// Reads the complete picture or one of the seven passes of an interlaced one.
    private func decodePass(_ input: PixelInput, _ passWidth: Int, _ passHeight: Int, _ pass: Pass, _ pixels: UnsafeMutablePointer<UInt32>) throws {
        let bits = bitDepth * channels
        let bytesPerPixel = max(1, bits / 8)
        let rowSize = (passWidth * bits + 7) / 8
        // Both rows have zeros in front of them for the pixel left of the first one.
        let memory = UnsafeMutablePointer<UInt8>.allocate(capacity: 2 * (Self.edge + rowSize))
        memory.initialize(repeating: 0, count: 2 * (Self.edge + rowSize))
        defer { memory.deallocate() }
        var above = memory + Self.edge
        var row = above + rowSize + Self.edge
        for y in 0..<passHeight {
            var filter: UInt8 = 0
            if try !input.readFully(&filter, 1) || !input.readFully(row, rowSize) {
                throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is not complete.")))
            }
            try undoFilter(filter, row, above, rowSize, bytesPerPixel)
            writeRow(row, passWidth, pixels + (pass.top + y * pass.stepY) * width + pass.left, pass.stepX)
            swap(&row, &above)
        }
    }

    /// The largest pixel has 8 bytes.
    private static let edge = 8

    private func undoFilter(_ filter: UInt8, _ row: UnsafeMutablePointer<UInt8>, _ above: UnsafePointer<UInt8>, _ size: Int, _ pixel: Int) throws {
        switch filter {
        case 0: break
        case 1: for i in 0..<size { row[i] &+= row[i - pixel] }
        case 2: for i in 0..<size { row[i] &+= above[i] }
        case 3: for i in 0..<size { row[i] &+= UInt8(truncatingIfNeeded: (Int(row[i - pixel]) + Int(above[i])) >> 1) }
        case 4: for i in 0..<size { row[i] &+= Self.predict(Int(row[i - pixel]), Int(above[i]), Int(above[i - pixel])) }
        default: throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has the unknown filter {0}."), Int(filter)))
        }
    }

    /// The one of three neighbors that is nearest to the value that they suggest.
    @inline(__always)
    private static func predict(_ left: Int, _ above: Int, _ corner: Int) -> UInt8 {
        let a = abs(above - corner)
        let b = abs(left - corner)
        let c = abs(left + above - 2 * corner)
        return UInt8(truncatingIfNeeded: a <= b && a <= c ? left : b <= c ? above : corner)
    }

    private func writeRow(_ row: UnsafePointer<UInt8>, _ count: Int, _ pixels: UnsafeMutablePointer<UInt32>, _ step: Int) {
        if bitDepth == 8 && colorType == Self.colorAlpha {
            for x in 0..<count { pixels[x * step] = Self.colorOf(row[x * 4 + 3], row[x * 4], row[x * 4 + 1], row[x * 4 + 2]) }
        } else if bitDepth == 8 && colorType == Self.color && transparentColor.isEmpty {
            for x in 0..<count { pixels[x * step] = Self.colorOf(255, row[x * 3], row[x * 3 + 1], row[x * 3 + 2]) }
        } else {
            for x in 0..<count { pixels[x * step] = readPixel(row, x) }
        }
    }

    private func readPixel(_ row: UnsafePointer<UInt8>, _ x: Int) -> UInt32 {
        let first = sample(row, x * channels)
        switch colorType {
        case Self.gray:
            let gray = toByte(first)
            return Self.colorOf(transparentColor.count >= 2 && transparentColor.u16be(0) == first ? 0 : 255, gray, gray, gray)
        case Self.indexed:
            let alpha = first < paletteAlpha.count ? paletteAlpha[first] : 255
            guard let palette, first * 3 + 2 < palette.count else { return Self.colorOf(alpha, 0, 0, 0) }
            return Self.colorOf(alpha, palette[first * 3], palette[first * 3 + 1], palette[first * 3 + 2])
        case Self.grayAlpha:
            let gray = toByte(first)
            return Self.colorOf(toByte(sample(row, x * 2 + 1)), gray, gray, gray)
        case Self.color:
            let green = sample(row, x * 3 + 1)
            let blue = sample(row, x * 3 + 2)
            let isTransparent = transparentColor.count >= 6 && transparentColor.u16be(0) == first && transparentColor.u16be(2) == green && transparentColor.u16be(4) == blue
            return Self.colorOf(isTransparent ? 0 : 255, toByte(first), toByte(green), toByte(blue))
        default:
            return Self.colorOf(toByte(sample(row, x * 4 + 3)), toByte(first), toByte(sample(row, x * 4 + 1)), toByte(sample(row, x * 4 + 2)))
        }
    }

    /// Samples with less than 8 bits start with the highest bits of a byte.
    private func sample(_ row: UnsafePointer<UInt8>, _ index: Int) -> Int {
        switch bitDepth {
        case 8: return Int(row[index])
        case 16: return Int(row[index * 2]) << 8 | Int(row[index * 2 + 1])
        default:
            let bit = index * bitDepth
            return Int(row[bit >> 3]) >> (8 - bitDepth - bit & 7) & (1 << bitDepth - 1)
        }
    }

    /// A sample in the range from 0 to 255.
    private func toByte(_ value: Int) -> UInt8 {
        switch bitDepth {
        case 16: UInt8(value >> 8)
        case 4: UInt8(value * 0x11)
        case 2: UInt8(value * 0x55)
        case 1: UInt8(value * 0xFF)
        default: UInt8(value)
        }
    }

    @inline(__always)
    private static func colorOf(_ alpha: UInt8, _ red: UInt8, _ green: UInt8, _ blue: UInt8) -> UInt32 {
        UInt32(alpha) << 24 | UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue)
    }
}

/// Unpacks the pixels, whose packed data is in several parts of the file.
private final class PixelInput {
    private let file: [UInt8]
    private var parts: ArraySlice<Range<Int>>
    private let inflater = Inflater()
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
    private var position = 0
    private var limit = 0
    private static let size = 1 << 16

    init(_ file: [UInt8], _ parts: [Range<Int>]) {
        self.file = file
        self.parts = parts[...]
    }

    deinit { buffer.deallocate() }

    func close() { inflater.close() }

    /// Unpacks the next bytes into the buffer. Returns false at the end of the data, and fails when the packed data ends before.
    private func fill() throws -> Bool {
        while true {
            position = 0
            limit = try inflater.inflate(buffer, Self.size)
            if limit > 0 { return true }
            if inflater.isFinished || inflater.needsDictionary { return false }
            guard let part = parts.popFirst() else { throw EOFException() }
            inflater.setInput(file, offset: part.lowerBound, count: part.count)
        }
    }

    /// Fills the memory. Returns false when the data ends before.
    func readFully(_ target: UnsafeMutablePointer<UInt8>, _ count: Int) throws -> Bool {
        var done = 0
        while done < count {
            if position == limit, try !fill() { return false }
            let part = min(count - done, limit - position)
            (target + done).update(from: buffer + position, count: part)
            position += part
            done += part
        }
        return true
    }

    /// The checksum at the end of the packed data shows whether it is damaged. A picture without its end has all of its pixels, so it can be used.
    func readToEnd() throws {
        var size = 0
        while true {
            do {
                if try !fill() { return }
            } catch is EOFException {
                return
            }
            size += limit
            if size > Int(Int32.max) { throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is too large."))) }
        }
    }
}
