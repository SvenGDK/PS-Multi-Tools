import Foundation

/// Decodes blocks of 4 x 4 pixels. The decoders have no state of their own, so all threads can use the same one.
protocol BlockDecoder {
    /// Fills 16 pixels with alpha, red, green and blue from the highest to the lowest byte.
    func decode(_ block: UnsafePointer<UInt8>, _ pixels: UnsafeMutablePointer<UInt32>)
}

private let opaque: UInt32 = 0xFF00_0000

/// The color of blocks with a mode that does not exist: magenta.
let damagedBlock: UInt32 = 0xFFFF_00FF

/// Two colors with 16 bits and an index of two bits for each pixel.
/// - Parameter canBeClear: The order of the two colors tells whether the last one is transparent. Formats with their own alpha values do not use this.
private func decodeColors(_ block: UnsafePointer<UInt8>, _ pixels: UnsafeMutablePointer<UInt32>, canBeClear: Bool) {
    let data = UInt64(littleEndian: UnsafeRawPointer(block).loadUnaligned(as: UInt64.self))
    let first = UInt32(truncatingIfNeeded: data & 0xFFFF)
    let second = UInt32(truncatingIfNeeded: data >> 16 & 0xFFFF)
    withUnsafeTemporaryAllocation(of: UInt32.self, capacity: 4) { colors in
        colors[0] = expand(first)
        colors[1] = expand(second)
        if canBeClear && first <= second {
            colors[2] = mix(colors[0], colors[1], 1, 2)
            colors[3] = 0
        } else {
            colors[2] = mix(colors[0], colors[1], 1, 3)
            colors[3] = mix(colors[0], colors[1], 2, 3)
        }
        var indices = data >> 32
        for i in 0..<16 {
            pixels[i] = colors[Int(indices & 3)]
            indices >>= 2
        }
    }
}

/// 5 bits red, 6 bits green and 5 bits blue. The highest bits fill the missing low ones.
@inline(__always)
private func expand(_ color: UInt32) -> UInt32 {
    let red = color >> 11
    let green = color >> 5 & 0x3F
    let blue = color & 0x1F
    return opaque | (red << 3 | red >> 2) << 16 | (green << 2 | green >> 4) << 8 | blue << 3 | blue >> 2
}

@inline(__always)
private func mix(_ first: UInt32, _ second: UInt32, _ part: UInt32, _ parts: UInt32) -> UInt32 {
    let red = mixByte(first >> 16 & 0xFF, second >> 16 & 0xFF, part, parts)
    let green = mixByte(first >> 8 & 0xFF, second >> 8 & 0xFF, part, parts)
    let blue = mixByte(first & 0xFF, second & 0xFF, part, parts)
    return opaque | red << 16 | green << 8 | blue
}

@inline(__always)
private func mixByte(_ first: UInt32, _ second: UInt32, _ part: UInt32, _ parts: UInt32) -> UInt32 { (first &* (parts &- part) &+ second &* part) / parts }

/// Two values with 8 bits and an index of three bits for each pixel. Puts 16 values from 0 to 255 into the result.
private func decodeValues(_ block: UnsafePointer<UInt8>, _ result: UnsafeMutablePointer<UInt32>) {
    let data = UInt64(littleEndian: UnsafeRawPointer(block).loadUnaligned(as: UInt64.self))
    let first = UInt32(truncatingIfNeeded: data & 0xFF)
    let second = UInt32(truncatingIfNeeded: data >> 8 & 0xFF)
    withUnsafeTemporaryAllocation(of: UInt32.self, capacity: 8) { values in
        values[0] = first
        values[1] = second
        if first > second {
            for i in 1..<7 {
                let part = UInt32(truncatingIfNeeded: i)
                values[i + 1] = (first &* (7 &- part) &+ second &* part &+ 3) / 7
            }
        } else {
            for i in 1..<5 {
                let part = UInt32(truncatingIfNeeded: i)
                values[i + 1] = (first &* (5 &- part) &+ second &* part &+ 2) / 5
            }
            values[6] = 0
            values[7] = 255
        }
        var indices = data >> 16
        for i in 0..<16 {
            result[i] = values[Int(indices & 7)]
            indices >>= 3
        }
    }
}

struct Bc1Decoder: BlockDecoder {
    @inline(__always)
    func decode(_ block: UnsafePointer<UInt8>, _ pixels: UnsafeMutablePointer<UInt32>) { decodeColors(block, pixels, canBeClear: true) }
}

/// The colors of BC1 and 4 bits of alpha for each pixel.
struct Bc2Decoder: BlockDecoder {
    @inline(__always)
    func decode(_ block: UnsafePointer<UInt8>, _ pixels: UnsafeMutablePointer<UInt32>) {
        decodeColors(block + 8, pixels, canBeClear: false)
        var alpha = UInt64(littleEndian: UnsafeRawPointer(block).loadUnaligned(as: UInt64.self))
        for i in 0..<16 {
            pixels[i] = pixels[i] & 0xFFFFFF | (UInt32(truncatingIfNeeded: alpha & 15) &* 17) << 24
            alpha >>= 4
        }
    }
}

struct Bc3Decoder: BlockDecoder {
    @inline(__always)
    func decode(_ block: UnsafePointer<UInt8>, _ pixels: UnsafeMutablePointer<UInt32>) {
        decodeColors(block + 8, pixels, canBeClear: false)
        withUnsafeTemporaryAllocation(of: UInt32.self, capacity: 16) { memory in
            let alpha = memory.baseAddress!
            decodeValues(block, alpha)
            for i in 0..<16 { pixels[i] = pixels[i] & 0xFFFFFF | alpha[i] << 24 }
        }
    }
}

/// One value for each pixel, shown as grey.
struct Bc4Decoder: BlockDecoder {
    @inline(__always)
    func decode(_ block: UnsafePointer<UInt8>, _ pixels: UnsafeMutablePointer<UInt32>) {
        decodeValues(block, pixels)
        for i in 0..<16 { pixels[i] = opaque | pixels[i] &* 0x010101 }
    }
}

/// Two directions of a surface. The third one follows from them.
struct Bc5Decoder: BlockDecoder {
    @inline(__always)
    func decode(_ block: UnsafePointer<UInt8>, _ pixels: UnsafeMutablePointer<UInt32>) {
        withUnsafeTemporaryAllocation(of: UInt32.self, capacity: 32) { memory in
            let reds = memory.baseAddress!
            let greens = reds + 16
            decodeValues(block, reds)
            decodeValues(block + 8, greens)
            for i in 0..<16 { pixels[i] = opaque | reds[i] << 16 | greens[i] << 8 | thirdDirection(reds[i], greens[i]) }
        }
    }

    @inline(__always)
    private func thirdDirection(_ red: UInt32, _ green: UInt32) -> UInt32 {
        let x = Float(red) / 127.5 - 1
        let y = Float(green) / 127.5 - 1
        let z = ((max(0, 1 - x * x - y * y).squareRoot() + 1) * 127.5).rounded(.toNearestOrEven)
        return UInt32(min(max(z, 0), 255))
    }
}

/// Takes numbers of any length out of a block, the lowest bits first.
struct BlockBits {
    private var low: UInt64
    private var high: UInt64

    @inline(__always)
    init(_ block: UnsafePointer<UInt8>) {
        low = UInt64(littleEndian: UnsafeRawPointer(block).loadUnaligned(as: UInt64.self))
        high = UInt64(littleEndian: UnsafeRawPointer(block).loadUnaligned(fromByteOffset: 8, as: UInt64.self))
    }

    /// Reads less than 32 bits.
    @inline(__always)
    mutating func read(_ count: Int) -> UInt32 {
        let count = UInt64(truncatingIfNeeded: count)
        let value = low & ((1 &<< count) &- 1)
        // Two shifts, because a shift by 64 does nothing.
        low = low &>> count | (high &<< 1) &<< (63 &- count)
        high = high &>> count
        return UInt32(truncatingIfNeeded: value)
    }
}

/// What BC6 and BC7 have in common.
enum BlockTables {
    /// The weight of the second color for indices with two, three and four bits, from 0 to 64. The place of a weight is 1 << number of bits + index.
    static let weights: UnsafeBufferPointer<UInt8> = permanentTable([
        0, 0, 0, 0,
        0, 21, 43, 64,
        0, 9, 18, 27, 37, 46, 55, 64,
        0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64,
    ])

    /// Which pixels belong to the second pair of colors: one bit for each pixel.
    static let twoParts: UnsafeBufferPointer<UInt32> = permanentTable([
        0xCCCC, 0x8888, 0xEEEE, 0xECC8, 0xC880, 0xFEEC, 0xFEC8, 0xEC80, 0xC800, 0xFFEC, 0xFE80, 0xE800, 0xFFE8, 0xFF00, 0xFFF0, 0xF000,
        0xF710, 0x008E, 0x7100, 0x08CE, 0x008C, 0x7310, 0x3100, 0x8CCE, 0x088C, 0x3110, 0x6666, 0x366C, 0x17E8, 0x0FF0, 0x718E, 0x399C,
        0xAAAA, 0xF0F0, 0x5A5A, 0x33CC, 0x3C3C, 0x55AA, 0x9696, 0xA55A, 0x73CE, 0x13C8, 0x324C, 0x3BDC, 0x6996, 0xC33C, 0x9966, 0x0660,
        0x0272, 0x04E4, 0x4E40, 0x2720, 0xC936, 0x936C, 0x39C6, 0x639C, 0x9336, 0x9CC6, 0x817E, 0xE718, 0xCCF0, 0x0FCC, 0x7744, 0xEE22,
    ])

    /// The number of the pair of colors with two bits for each pixel.
    static let threeParts: UnsafeBufferPointer<UInt32> = permanentTable([
        0xAA685050, 0x6A5A5040, 0x5A5A4200, 0x5450A0A8, 0xA5A50000, 0xA0A05050, 0x5555A0A0, 0x5A5A5050,
        0xAA550000, 0xAA555500, 0xAAAA5500, 0x90909090, 0x94949494, 0xA4A4A4A4, 0xA9A59450, 0x2A0A4250,
        0xA5945040, 0x0A425054, 0xA5A5A500, 0x55A0A0A0, 0xA8A85454, 0x6A6A4040, 0xA4A45000, 0x1A1A0500,
        0x0050A4A4, 0xAAA59090, 0x14696914, 0x69691400, 0xA08585A0, 0xAA821414, 0x50A4A450, 0x6A5A0200,
        0xA9A58000, 0x5090A0A8, 0xA8A09050, 0x24242424, 0x00AA5500, 0x24924924, 0x24499224, 0x50A50A50,
        0x500AA550, 0xAAAA4444, 0x66660000, 0xA5A0A5A0, 0x50A050A0, 0x69286928, 0x44AAAA44, 0x66666600,
        0xAA444444, 0x54A854A8, 0x95809580, 0x96969600, 0xA85454A8, 0x80959580, 0xAA141414, 0x96960000,
        0xAAAA1414, 0xA05050A0, 0xA0A5A5A0, 0x96000000, 0x40804080, 0xA9A8A9A8, 0xAAAAAA44, 0x2A4A5254,
    ])

    /// The pixel of the second part of two whose index has one bit less. In the first part it is always the first pixel.
    static let twoAnchors: UnsafeBufferPointer<UInt8> = permanentTable([
        15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 2, 8, 2, 2, 8, 8, 15, 2, 8, 2, 2, 8, 8, 2, 2,
        15, 15, 6, 8, 2, 8, 15, 15, 2, 8, 2, 2, 2, 15, 15, 6, 6, 2, 6, 8, 15, 15, 2, 2, 15, 15, 15, 15, 15, 2, 2, 15,
    ])

    /// The same for the second part of three.
    static let threeAnchorsSecond: UnsafeBufferPointer<UInt8> = permanentTable([
        3, 3, 15, 15, 8, 3, 15, 15, 8, 8, 6, 6, 6, 5, 3, 3, 3, 3, 8, 15, 3, 3, 6, 10, 5, 8, 8, 6, 8, 5, 15, 15,
        8, 15, 3, 5, 6, 10, 8, 15, 15, 3, 15, 5, 15, 15, 15, 15, 3, 15, 5, 5, 5, 8, 5, 10, 5, 10, 8, 13, 15, 12, 3, 3,
    ])

    /// The same for the last part of three.
    static let threeAnchorsThird: UnsafeBufferPointer<UInt8> = permanentTable([
        15, 8, 8, 3, 15, 15, 3, 8, 15, 15, 15, 15, 15, 15, 15, 8, 15, 8, 15, 3, 15, 8, 15, 8, 3, 15, 6, 10, 15, 15, 10, 8,
        15, 3, 15, 10, 10, 8, 9, 10, 6, 15, 8, 15, 3, 6, 6, 8, 15, 3, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 3, 15, 15, 8,
    ])
}
