import Foundation
import os

/// Tells the size of a picture from its first bytes. The system decodes all common formats itself. The textures of the consoles (DDS) need ``DdsImage``, HDR
/// screenshots need ``JpegXrImage``.
enum Pictures {
    private static let maxSide = 65535
    private static let maxPixels = 16384 * 16384

    static func isPng(_ picture: [UInt8]) -> Bool { picture.count > 8 && picture.u32be(0) == 0x8950_4E47 && picture.u32be(4) == 0x0D0A_1A0A }

    /// Size of a PNG, JPG, JPEG XR, BMP, WebP, GIF, ICO or DDS file, for photos of phones after they were turned upright.
    static func sizeOf(_ picture: [UInt8]) throws -> PictureSize {
        if DdsImage.isDds(picture) { return try DdsImage.sizeOf(picture) }
        if JpegXrImage.isJpegXr(picture) { return try JpegXrImage.sizeOf(picture) }
        guard let size = PictureHead(picture).size() else {
            throw FormatException(t("The picture is damaged or has an unknown format. PNG, JPG, JPEG XR, BMP, WebP, GIF, ICO and DDS work."))
        }
        try checkSize(size.width, size.height)
        return size
    }

    /// A picture that the system can show: DDS textures and HDR screenshots become PNG files, all others stay as they are. Fails when the picture is damaged.
    static func toDisplayable(_ picture: [UInt8]) throws -> [UInt8] {
        if DdsImage.isDds(picture) { return try DdsImage.decode(picture).toPng() }
        if JpegXrImage.isJpegXr(picture) { return try JpegXrImage.decode(picture).toPng() }
        _ = try sizeOf(picture)
        return picture
    }

    /// Stops at sizes that no console picture has.
    static func checkSize(_ width: Int, _ height: Int, maxPixels: Int = Pictures.maxPixels) throws {
        if !(1...maxSide).contains(width) || !(1...maxSide).contains(height) || width * height > maxPixels {
            throw FormatException(t("The picture has a size that cannot be read ({0} x {1}).", width, height))
        }
    }

    /// Stops when the pixels need more memory than the app can get. The system would end the app without a word.
    static func checkMemory(_ bytes: Int) throws {
        #if os(iOS)
        let free = os_proc_available_memory()
        if free > 0 && bytes > free { throw FormatException(t("The picture is too large to be shown.")) }
        #endif
    }
}

/// Finds the size in the first bytes of a picture. All numbers can be outside of a damaged file, then the result is nil.
private struct PictureHead {
    private let data: [UInt8]

    init(_ data: [UInt8]) { self.data = data }

    private func u8(_ at: Int) -> Int? { at < data.count ? data.u8(at) : nil }

    private func u16le(_ at: Int) -> Int? { at + 2 <= data.count ? data.u16le(at) : nil }

    private func u16be(_ at: Int) -> Int? { at + 2 <= data.count ? data.u16be(at) : nil }

    private func u32le(_ at: Int) -> Int? { at + 4 <= data.count ? data.u32le(at) : nil }

    private func sizeOf(_ width: Int?, _ height: Int?) -> PictureSize? {
        guard let width, let height else { return nil }
        return PictureSize(width: width, height: height)
    }

    func size() -> PictureSize? {
        if Pictures.isPng(data) { return data.hasAt(12, "IHDR") && data.count >= 24 ? sizeOf(data.u32be(16), data.u32be(20)) : nil }
        if data.hasAt(0, [0xFF, 0xD8, 0xFF]) { return readJpg() }
        if data.hasAt(0, "GIF8") { return sizeOf(u16le(6), u16le(8)) }
        if data.hasAt(0, "BM") { return readBmp() }
        if data.hasAt(0, "RIFF") && data.hasAt(8, "WEBP") { return readWebp() }
        return data.hasAt(0, [0, 0, 1, 0]) ? readIco() : nil
    }

    private func readBmp() -> PictureSize? {
        guard let head = u32le(14) else { return nil }
        if head == 12 { return sizeOf(u16le(18), u16le(20)) }
        // The height is negative when the first row is the upper one.
        return data.count >= 26 ? sizeOf(data.i32le(18), abs(data.i32le(22))) : nil
    }

    private func readWebp() -> PictureSize? {
        if data.hasAt(12, "VP8 ") { return sizeOf(u16le(26).map { $0 & 0x3FFF }, u16le(28).map { $0 & 0x3FFF }) }
        if data.hasAt(12, "VP8L") { return u32le(21).flatMap { sizeOf(($0 & 0x3FFF) + 1, ($0 >> 14 & 0x3FFF) + 1) } }
        if data.hasAt(12, "VP8X") { return sizeOf(u32le(24).map { ($0 & 0xFFFFFF) + 1 }, u32le(26).map { ($0 >> 8) + 1 }) }
        return nil
    }

    /// The largest picture of an icon. The number 0 stands for 256 pixels.
    private func readIco() -> PictureSize? {
        guard let count = u16le(4) else { return nil }
        var largest: PictureSize?
        for i in 0..<count {
            guard let width = u8(6 + i * 16), let height = u8(7 + i * 16) else { return nil }
            let size = PictureSize(width: width == 0 ? 256 : width, height: height == 0 ? 256 : height)
            if largest.map({ size.width * size.height > $0.width * $0.height }) ?? true { largest = size }
        }
        return largest
    }

    private func readJpg() -> PictureSize? {
        var isTurned = false
        var at = 2
        while at + 4 <= data.count {
            if data.u8(at) != 0xFF { return nil }
            let marker = data.u8(at + 1)
            // Fill bytes and markers without content.
            if marker == 0xFF {
                at += 1
                continue
            }
            if marker == 0x01 || (0xD0...0xD8).contains(marker) {
                at += 2
                continue
            }
            let length = data.u16be(at + 2)
            if length < 2 || marker == 0xD9 || marker == 0xDA { return nil }
            if marker == 0xE1 && !isTurned && data.hasAt(at + 4, "Exif\0\0") { isTurned = hasTurnedPhoto(at + 10, min(data.count, at + 2 + length)) }
            // C4, C8 and CC are tables, all others from C0 to CF are the start of the picture.
            if (0xC0...0xCF).contains(marker) && marker != 0xC4 && marker != 0xC8 && marker != 0xCC {
                let height = u16be(at + 5)
                let width = u16be(at + 7)
                return isTurned ? sizeOf(height, width) : sizeOf(width, height)
            }
            at += 2 + length
        }
        return nil
    }

    /// Photos of phones are stored lying and carry the direction as a number. From 5 on width and height change places.
    private func hasTurnedPhoto(_ start: Int, _ end: Int) -> Bool {
        let isLittle = data.hasAt(start, "II")
        if !isLittle && !data.hasAt(start, "MM") { return false }
        func short(_ at: Int) -> Int { at + 2 > end ? 0 : isLittle ? data.u16le(at) : data.u16be(at) }
        func int(_ at: Int) -> Int { at + 4 > end ? 0 : isLittle ? data.u32le(at) : data.u32be(at) }
        let list = start + int(start + 4)
        if list + 2 > end { return false }
        for i in 0..<short(list) {
            let item = list + 2 + i * 12
            if item + 12 > end { return false }
            if short(item) == 0x0112 { return (5...8).contains(short(item + 8)) }
        }
        return false
    }
}
