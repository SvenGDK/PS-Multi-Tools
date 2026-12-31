// Follows the LZRC decoder of libkirk and sign_np (tlzrc.c), https://github.com/swarzesherz/sign_np.
// Copyright (C) 2013 tpu, 2015 Hykem. License: GPL-3.0
// The model for this file was its copy in pkg2zip (pkg2zip_psp.c), https://github.com/lusid1/pkg2zip.
import Foundation

/// Decompresses LZRC, the compression in the disc images of PSP games from the PlayStation Store. It is a relative of LZMA: a range coder with probabilities of
/// eight bits, and matches whose length and distance are numbers with a tree for their count of bits.
/// One object is for one thread and any number of blocks.
final class Lzrc {
    /// The data does not have the form of LZRC.
    struct DamagedDataException: Error {}

    private static let lengthRow = 31
    private static let distanceRow = 39
    /// This length marks the end of the data.
    private static let end = 255

    // The places of the groups of probabilities.
    private static let literals = 0
    private static let matches = literals + 8 * 256
    private static let lengths = matches + 8 * 8
    private static let distanceBits = lengths + 8 * lengthRow
    private static let distances = distanceBits + 9 * distanceRow
    private static let modelSize = distances + 18 * 8

    private var model = bytes(modelSize)

    /// Decompresses the first `count` bytes and returns the size of the content.
    func decode(_ data: [UInt8], _ count: Int, _ output: inout [UInt8]) throws -> Int {
        if count < 0 || count > data.count { throw DamagedDataException() }
        return try data.withUnsafeBufferPointer { input in
            try output.withUnsafeMutableBufferPointer { try decode(UnsafeBufferPointer(rebasing: input[..<count]), $0) }
        }
    }

    func decode(_ data: UnsafeBufferPointer<UInt8>, _ target: UnsafeMutableBufferPointer<UInt8>) throws -> Int {
        guard data.count >= 5, let input = data.baseAddress else { throw DamagedDataException() }
        let shift = Int(input[0])
        let number = UnsafeRawPointer(input + 1).loadUnaligned(as: UInt32.self).bigEndian
        if shift & 0x80 != 0 {
            // The block has no compression, only its size in front.
            let size = Int(number)
            if size > data.count - 5 || size > target.count { throw DamagedDataException() }
            if size > 0 { target.baseAddress!.update(from: input + 5, count: size) }
            return size
        }
        return try model.withUnsafeMutableBufferPointer { model in
            model.update(repeating: 0x80)
            var coder = RangeCoder(input: input, end: data.count, code: number, model: model.baseAddress!)
            return try Self.decode(&coder, shift & 31, target)
        }
    }

    @inline(__always) private static func decode(_ coder: inout RangeCoder, _ shift: Int, _ target: UnsafeMutableBufferPointer<UInt8>) throws -> Int {
        var size = 0
        var state = 0
        var last = 0
        while !coder.isOver {
            if coder.bit(matches + state * 8) == 0 {
                if state > 0 { state -= 1 }
                if size == target.count { throw DamagedDataException() }
                last = coder.tree(literals + (last >> shift & 7) * 256, 256) - 256
                target[size] = UInt8(truncatingIfNeeded: last)
                size += 1
                continue
            }

            var lengthBits = 0
            while lengthBits < 7 && coder.bit(matches + state * 8 + 1 + lengthBits) == 1 { lengthBits += 1 }
            let length = lengthBits == 0 ? 1 : coder.number(lengths + state * lengthRow + (lengthBits - 1) * 4 + (size << (lengthBits - 1) & 3), lengthBits)
            if length == end {
                if coder.isOver { break }
                return size
            }

            // Short matches are only useful with a short distance, so they have a small tree of their own.
            let isLong = length > 2
            let limit = isLong ? 44 : 8
            let bits = coder.tree(distanceBits + lengthBits * distanceRow + (isLong ? 7 : 0), limit) - limit
            if bits > 17 { throw DamagedDataException() }
            let distance = bits == 0 ? 1 : coder.number(distances + bits * 8, bits)
            if distance > size || size + length + 1 > target.count { throw DamagedDataException() }
            // Source and target may overlap, then the match repeats its start.
            for i in size...size + length { target[i] = target[i - distance] }
            size += length + 1
            last = Int(target[size - 1])
            state = 6 + (size + 1) % 2
        }
        throw DamagedDataException()
    }
}

/// Reads single bits whose probabilities change with every bit.
private struct RangeCoder {
    private let input: UnsafePointer<UInt8>
    private let end: Int
    private let model: UnsafeMutablePointer<UInt8>
    private var next = 5
    private var range = UInt32.max
    private var code: UInt32
    /// The data ends before it is complete. All further bits are worthless then.
    private(set) var isOver = false

    init(input: UnsafePointer<UInt8>, end: Int, code: UInt32, model: UnsafeMutablePointer<UInt8>) {
        self.input = input
        self.end = end
        self.code = code
        self.model = model
    }

    @inline(__always) private mutating func refill() {
        if range >> 24 != 0 { return }
        // The last numbers can need more bytes than there are. What is in them does not matter then.
        if next > end + 4 { isOver = true }
        range <<= 8
        code = code << 8 | (next < end ? UInt32(input[next]) : 0)
        next += 1
    }

    @inline(__always) mutating func bit(_ index: Int) -> Int {
        refill()
        let chance = UInt32(model[index])
        let bound = (range >> 8) &* chance
        if code < bound {
            range = bound
            model[index] = UInt8(truncatingIfNeeded: chance &- (chance >> 3) &+ 31)
            return 1
        }
        code &-= bound
        range &-= bound
        model[index] = UInt8(truncatingIfNeeded: chance &- (chance >> 3))
        return 0
    }

    @inline(__always) mutating func tree(_ start: Int, _ limit: Int) -> Int {
        var number = 1
        while number < limit { number = number &* 2 &+ bit(start + number) }
        return number
    }

    /// A number with a known highest bit. `bits` more bits follow: up to two with an own chance, then even ones, then three with own chances.
    @inline(__always) mutating func number(_ start: Int, _ bits: Int) -> Int {
        var number = 1
        if bits > 3 { for _ in 0..<min(bits - 3, 2) { number = number &* 2 &+ bit(start + 3) } }
        if bits > 5 {
            refill()
            for _ in 0..<bits - 5 {
                range >>= 1
                number &*= 2
                if code < range { number &+= 1 } else { code &-= range }
            }
        }
        for i in 0..<min(bits, 3) { number = number &* 2 &+ bit(start + i) }
        return number
    }
}
