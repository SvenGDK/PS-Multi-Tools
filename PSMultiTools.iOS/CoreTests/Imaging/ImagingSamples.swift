import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Core

/// Pictures of all formats, made without files, and helpers for the tests of pictures.
enum ImagingSamples {
    // 61 x 67 pixels need 16 x 17 blocks, the last ones only in part.
    static let width = 61
    static let height = 67
    private static let blocks = 16 * 17
    private static let side = 256
    private static let many = 64 * 64

    /// The same bytes as the class Noise of the desktop program gives.
    static func noise(_ seed: Int, _ count: Int) -> [UInt8] {
        var state = UInt32(seed)
        return (0..<count).map { _ in
            state = state &* 1664525 &+ 1013904223
            return UInt8(state >> 24)
        }
    }

    /// The same DDS files as the desktop program writes with the command "textures".
    static let textures: [(name: String, data: [UInt8])] = {
        var all: [(name: String, data: [UInt8])] = [
            ("dxt1", header(code: "DXT1") + noise(1, blocks * 8)),
            ("dxt3", header(code: "DXT3") + noise(2, blocks * 16)),
            ("dxt5", header(code: "DXT5") + noise(3, blocks * 16)),
            ("ati1", header(code: "ATI1") + noise(4, blocks * 8)),
            ("ati2", header(code: "ATI2") + noise(5, blocks * 16)),
        ]
        // The first bits of a block name its mode.
        var bc7 = noise(6, many * 16)
        for i in 0..<many {
            let mode = i % 9
            bc7[i * 16] = mode == 8 ? 0 : bc7[i * 16] & ~UInt8((2 << mode) - 1) | 1 << UInt8(mode)
        }
        all.append(("bc7", header(side, side, format: 98) + bc7))
        var bc6 = noise(7, many * 16)
        for i in 0..<many { bc6[i * 16] = bc6[i * 16] & 0xE0 | UInt8(i % 32) }
        all.append(("bc6u", header(side, side, format: 95) + bc6))
        all.append(("bc6s", header(side, side, format: 96) + bc6))

        let plain: [(format: Int, bytes: Int)] = [(28, 4), (87, 4), (88, 4), (24, 4), (61, 1), (65, 1), (49, 2), (85, 2), (86, 2), (115, 2)]
        for (i, (format, bytes)) in plain.enumerated() { all.append(("plain\(format)", header(format: format) + noise(20 + i, width * height * bytes))) }
        all.append(("masks24", header(flags: 0x40, bits: 24, masks: [0xFF0000, 0xFF00, 0xFF, 0]) + noise(40, width * height * 3)))
        all.append(("masks32", header(flags: 0x41, bits: 32, masks: [0xFF0000, 0xFF00, 0xFF, 0xFF << 24]) + noise(41, width * height * 4)))
        all.append(("masks16", header(flags: 0x41, bits: 16, masks: [0x7C00, 0x3E0, 0x1F, 0x8000]) + noise(42, width * height * 2)))
        all.append(("grey8", header(flags: 0x20000, bits: 8, masks: [0xFF, 0, 0, 0]) + noise(43, width * height)))
        all.append(("greyalpha16", header(flags: 0x20001, bits: 16, masks: [0xFF, 0, 0, 0xFF00]) + noise(44, width * height * 2)))
        all.append(("pitch", header(flags: 0x40, bits: 24, masks: [0xFF, 0xFF00, 0xFF0000, 0], pitch: 192) + noise(45, 192 * height)))
        return all
    }()

    static func texture(_ name: String) -> [UInt8] { textures.first { $0.name == name }!.data }

    static func header(
        _ width: Int = width, _ height: Int = height, code: String = "", format: Int = 0, flags: Int = 4, bits: Int = 0, masks: [Int] = [0, 0, 0, 0], pitch: Int = 0
    ) -> [UInt8] {
        var data = bytes(format == 0 ? 128 : 148)
        data.put(0, "DDS ".latin1)
        data.putI32le(4, 124)
        data.putI32le(8, 0x1007 | (pitch > 0 ? 8 : 0))
        data.putI32le(0x0C, height)
        data.putI32le(0x10, width)
        data.putI32le(0x14, pitch)
        data.putI32le(0x4C, 32)
        data.putI32le(0x50, flags)
        data.put(0x54, (format == 0 ? code : "DX10").latin1)
        data.putI32le(0x58, bits)
        for (i, mask) in masks.enumerated() { data.putI32le(0x5C + i * 4, mask) }
        if format != 0 {
            data.putI32le(0x80, format)
            data.putI32le(0x84, 3)
            data.putI32le(0x8C, 1)
        }
        return data
    }

    /// Pictures of the common formats with 40 x 30 pixels, only WebP and ICO are nothing but headers.
    static func files() throws -> [(name: String, data: [UInt8])] {
        let picture = make(40, 30) { x, y in color(x * 6, y * 8, 0) }
        var files: [(name: String, data: [UInt8])] = []
        for (name, type) in [("png", UTType.png), ("jpg", .jpeg), ("bmp", .bmp), ("gif", .gif)] { files.append((name, try encode(picture, type))) }
        var turned = files[2].data
        turned.putI32le(22, -30)
        files.append(("bmp from top to bottom", turned))
        var short = bytes(40)
        short.put(0, "BM".latin1)
        short.putI32le(14, 12)
        short.putI32le(18, 40 | 30 << 16)
        files.append(("bmp with short header", short))
        files.append(("webp", webp("VP8 ", 26, 40 | 30 << 16)))
        files.append(("webp without loss", webp("VP8L", 21, 39 | 29 << 14)))
        var extended = webp("VP8X", 24, 39)
        extended[27] = 29
        files.append(("webp with extras", extended))
        var icon: [UInt8] = [0, 0, 1, 0, 2, 0] + bytes(32)
        icon.put(6, [16, 16])
        icon.put(22, [40, 30])
        files.append(("ico", icon))
        return files
    }

    /// A picture whose pixels come from a function.
    static func make(_ width: Int, _ height: Int, _ color: (_ x: Int, _ y: Int) -> UInt32) -> Picture {
        var pixels: [UInt32] = []
        pixels.reserveCapacity(width * height)
        for y in 0..<height { for x in 0..<width { pixels.append(color(x, y)) } }
        return Picture(width: width, height: height, argb: pixels)
    }

    static func color(_ red: Int, _ green: Int, _ blue: Int, alpha: Int = 255) -> UInt32 { UInt32(alpha << 24 | red << 16 | green << 8 | blue) }

    /// A JPG file with a direction in its Exif data.
    static func photo(_ jpg: [UInt8], _ direction: Int, isLittle: Bool) -> [UInt8] {
        func short(_ value: Int) -> [UInt8] {
            var data = bytes(2)
            if isLittle { data.putU16le(0, value) } else { data.putU16be(0, value) }
            return data
        }
        func int(_ value: Int) -> [UInt8] {
            var data = bytes(4)
            if isLittle { data.putI32le(0, value) } else { data.putI32be(0, value) }
            return data
        }
        var content = "Exif\0\0".latin1 + (isLittle ? "II" : "MM").latin1 + short(42) + int(8) + short(2)
        content += short(0x0100) + short(3) + int(1) + short(40) + short(0)
        content += short(0x0112) + short(3) + int(1) + short(direction) + short(0) + int(0)
        // The length of a segment is always stored from the highest byte on.
        let length = content.count + 2
        return Array(jpg[0..<2]) + [0xFF, 0xE1, UInt8(length >> 8), UInt8(length & 255)] + content + Array(jpg[2...])
    }

    private static func webp(_ kind: String, _ at: Int, _ value: Int) -> [UInt8] {
        var data = bytes(40)
        data.put(0, "RIFF".latin1)
        data.put(8, "WEBP\(kind)".latin1)
        data.putI32le(at, value)
        return data
    }

    /// Writes a picture with the encoders of the system.
    static func encode(_ picture: Picture, _ type: UTType) throws -> [UInt8] {
        let data = NSMutableData()
        let target = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, try XCTUnwrap(picture.cgImage()), [kCGImageDestinationLossyCompressionQuality: 1] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        return [UInt8](data as Data)
    }

    /// Reads a picture with the decoders of the system.
    static func decode(_ data: [UInt8]) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(Data(data) as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    /// The bytes of the pixels in the order of the desktop program: red, green, blue and alpha.
    static func bytesOf(_ pixels: [UInt32]) -> [UInt8] {
        pixels.flatMap { [UInt8(truncatingIfNeeded: $0 >> 16), UInt8(truncatingIfNeeded: $0 >> 8), UInt8(truncatingIfNeeded: $0), UInt8($0 >> 24)] }
    }

    /// A small PNG reader for pictures with 8 bits per channel.
    static func readPng(_ png: [UInt8]) throws -> [UInt32] {
        let width = png.i32be(16)
        let height = png.i32be(20)
        let size = png[25] == 6 ? 4 : 3
        var packed: [UInt8] = []
        var at = 8
        while at < png.count {
            let count = png.i32be(at)
            XCTAssertEqual(crc32(png, offset: at + 4, count: count + 4), png.u32be(at + 8 + count))
            if png.hasAt(at + 4, "IDAT") { packed += png.part(at + 8, count) }
            at += count + 12
        }
        XCTAssertEqual(at, png.count)
        let line = width * size
        let rows = try Zlib.unpack(packed, size: (line + 1) * height)
        var pixels = bytes(line * height)
        for y in 0..<height {
            let filter = rows[y * (line + 1)]
            for x in 0..<line {
                let left = x < size ? 0 : Int(pixels[y * line + x - size])
                let above = y == 0 ? 0 : Int(pixels[(y - 1) * line + x])
                let corner = x < size || y == 0 ? 0 : Int(pixels[(y - 1) * line + x - size])
                let guess = switch filter {
                case 0: 0
                case 1: left
                case 2: above
                case 3: (left + above) / 2
                default: nearest(left, above, corner)
                }
                pixels[y * line + x] = UInt8(truncatingIfNeeded: Int(rows[y * (line + 1) + 1 + x]) + guess)
            }
        }
        return (0..<width * height).map { i in
            let alpha: UInt32 = size == 4 ? UInt32(pixels[i * size + 3]) : 255
            return alpha << 24 | UInt32(pixels[i * size]) << 16 | UInt32(pixels[i * size + 1]) << 8 | UInt32(pixels[i * size + 2])
        }
    }

    private static func nearest(_ left: Int, _ above: Int, _ corner: Int) -> Int {
        let toLeft = abs(above - corner)
        let toAbove = abs(left - corner)
        let toCorner = abs(left + above - 2 * corner)
        return toLeft <= toAbove && toLeft <= toCorner ? left : toAbove <= toCorner ? above : corner
    }

    /// Runs a reader on changed and cut copies of a file. Only errors for the user may come out, everything else would end the app.
    static func checkDamaged(_ data: [UInt8], _ rounds: Int = 300, seed: Int64 = 1, _ read: ([UInt8]) throws -> Void) {
        var random = JavaRandom(seed)
        for round in 0..<rounds {
            var copy = round % 3 == 0 ? Array(data[0..<random.nextInt(data.count + 1)]) : data
            if round % 3 != 0 {
                // Damage near the start hits the tables, damage elsewhere the content.
                let limit = round % 3 == 1 ? min(data.count, 512) : data.count
                for _ in 0..<1 + random.nextInt(8) {
                    let place = random.nextInt(limit)
                    copy[place] = random.nextInt(3) == 0 ? 255 : UInt8(truncatingIfNeeded: random.nextInt())
                }
            }
            do {
                try read(copy)
            } catch is FormatException {
                // The expected answer.
            } catch {
                XCTFail("Round \(round) ends with \(error)")
            }
        }
    }
}
