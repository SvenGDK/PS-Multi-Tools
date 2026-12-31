// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names "ooz" by Powzix as the source of this part, https://github.com/powzix/ooz. License: GPL-3.0
import Foundation

/// The codes of one array: how large the coded array gets, whether that pays, and how it is written.
///
///     5 bytes     kind 2 (4 bits), original size less 1 (18 bits), size of the rest (18 bits)
///     bits        the length of the code of each byte value, at most 11 bits
///     2 bytes     size of the first stream
///     streams     the codes of the bytes 0, 3, 6 ..., then of 2, 5, 8 ..., then of 1, 4, 7 ... in reverse
///
/// An array with only one byte value has 8 bytes: the first 5 and the value.
final class KrakenArrayCode {
    /// The price of a slow result. This many bytes are added for each unit of time that decoding takes.
    static let priceOfTime: Float = 0.04

    /// Bytes in front of a coded array.
    private static let header = 5

    /// Size of an array with only one byte value.
    static let smallestSize = 8

    /// With fewer byte values than this, the lengths of the codes are a simple list.
    private static let fewValues = 5

    private let count: Int
    private let onlyValue: Int

    /// The length of the code of each byte value, 0 for values that do not occur. Empty when there is only one value.
    private let lengths: [UInt8]
    private let headerBits: Int
    private let firstStream: Int
    private let secondStream: Int
    private let thirdStream: Int

    /// Size of the coded array in bytes.
    let size: Int

    /// How long decoding takes. There is no unit, the number is only for comparisons.
    let time: Float

    /// The size and the price of the time.
    let score: Float

    /// A score with a rough size. The packing tool decides with it whether coding pays.
    let estimate: Float

    /// An array with only one byte value.
    init(count: Int, onlyValue: Int) {
        self.count = count
        self.onlyValue = onlyValue
        lengths = []
        headerBits = 0
        firstStream = 0
        secondStream = 0
        thirdStream = 0
        size = Self.smallestSize
        time = Self.timeOfCopy(count)
        score = Self.priceOfTime * time + Float(size)
        estimate = score
    }

    /// - Parameters:
    ///   - lengths: The length of the code of each byte value.
    ///   - counts: How often each value occurs.
    init(lengths: [UInt8], counts: KrakenCounts) {
        count = counts.size
        onlyValue = 0
        self.lengths = lengths

        var first = 0
        var second = 0
        var third = 0
        var values = 0
        var runs = 0
        let numbers = counts.numbers
        for i in 0..<lengths.count {
            let length = Int(lengths[i])
            if length == 0 { continue }
            values += 1
            if i == 0 || lengths[i - 1] == 0 { runs += 1 }
            first += Int(numbers[i]) * length
            second += Int(numbers[i + lengths.count]) * length
            third += Int(numbers[i + 2 * lengths.count]) * length
        }
        firstStream = (first + 7) >> 3
        secondStream = (second + 7) >> 3
        thirdStream = (third + 7) >> 3
        headerBits = Self.writeLengths(lengths, nil)
        let headerSize = (headerBits + 7) >> 3
        let bits = first + second + third
        size = Self.header + headerSize + 2 + firstStream + secondStream + thirdStream

        // Codes with more than 6 bits on average are slower to decode. The order of these steps matters for the last bits of the numbers.
        let slower = min(max(Float(bits) / Float(count) - 6, 0), 1)
        let timeOfCodes = (0.25 + slower * 0.125) * Float(count)
        time = timeOfCodes + 20 + Float(values) + Float(runs) * 4
        let extra = Self.priceOfTime * time + 5
        score = Float(size) + extra
        estimate = Float((bits + 7) >> 3 + 13 + headerSize) + extra
    }

    /// Place of the two bytes with the size of the first stream, or 0 when the array has no streams.
    var streamSizeAt: Int { lengths.isEmpty ? 0 : Self.header + (headerBits + 7) >> 3 }

    /// True when the coded array is better than the stored one and not too slow.
    func isWorthwhile(_ longestTime: Float) -> Bool { time <= longestTime && estimate < Float(count + KrakenCodeLengths.storedHeader) }

    /// Writes the coded array, ``size`` bytes.
    func write(_ data: UnsafePointer<UInt8>, _ target: UnsafeMutablePointer<UInt8>) {
        let sizes = 2 << 36 | (count - 1) << 18 | (size - Self.header)
        for i in 0..<Self.header { target[i] = UInt8(truncatingIfNeeded: sizes >> (32 - 8 * i)) }
        var at = target + Self.header
        if lengths.isEmpty {
            at[0] = 0
            at[1] = UInt8(0x40 | onlyValue >> 2)
            at[2] = UInt8(truncatingIfNeeded: onlyValue << 6)
            return
        }

        var bits = KrakenBitWriter(at)
        _ = Self.writeLengths(lengths, &bits)
        at = bits.finish()
        at[0] = UInt8(truncatingIfNeeded: firstStream)
        at[1] = UInt8(truncatingIfNeeded: firstStream >> 8)
        at += 2

        findCodes().withUnsafeBufferPointer { codes in
            Self.writeStream(data, count, codes, at, firstStream)
            at += firstStream
            Self.writeStream(data + 2, count - 2, codes, at, thirdStream)
            at += thirdStream
            Self.writeStream(data + 1, count - 1, codes, at, secondStream)
            var stream = UnsafeMutableBufferPointer(start: at, count: secondStream)
            stream.reverse()
        }
    }

    /// Writes the lengths of the codes. The complex form has the groups of values in a row, and each length as the difference to an average of the ones before it.
    /// - Parameter bits: Gets the bits, nil to count them only.
    /// - Returns: Number of bits.
    private static func writeLengths(_ lengths: [UInt8], _ bits: UnsafeMutablePointer<KrakenBitWriter>?) -> Int {
        var values = 0
        var longest = 0
        for length in lengths where length != 0 {
            values += 1
            longest = max(longest, Int(length))
        }
        if values < fewValues {
            let size = Int.bitWidth - (longest - 1).leadingZeroBitCount
            if let bits {
                bits.pointee.write(0, 2)
                bits.pointee.write(values, 8)
                bits.pointee.write(size, 3)
                for i in 0..<lengths.count where lengths[i] != 0 {
                    bits.pointee.write(i, 8)
                    bits.pointee.write(Int(lengths[i]) - 1, size)
                }
            }
            return 13 + values * (8 + size)
        }

        // The differences can be written in four ways: with 0, 1, 2 or 3 low bits. The shortest one wins.
        var differences = [Int](repeating: 0, count: lengths.count)
        var sizes = [0, 0, 0, 0]
        var groups = 0
        var average = 32
        var i = 0
        var behind = 0
        while i < lengths.count {
            if lengths[i] == 0 {
                i += 1
                continue
            }
            let start = i
            while i < lengths.count && lengths[i] != 0 {
                let length = Int(lengths[i])
                let difference = length - (average + 2) >> 2
                differences[i] = difference << 1 ^ difference >> 63
                average = length + (3 * average + 2) >> 2
                for low in 0..<4 { sizes[low] += differences[i] >> low + 1 + low }
                i += 1
            }
            if start > 0 { groups += KrakenBitWriter.bitsOfNumber(start - behind + 1, 2) }
            groups += KrakenBitWriter.bitsOfNumber(i - start + 1, 2)
            behind = i
        }
        var lowBits = 0
        for low in 1..<4 where sizes[low] < sizes[lowBits] { lowBits = low }
        let end = behind
        if end < lengths.count { groups += KrakenBitWriter.bitsOfNumber(lengths.count - end + 1, 2) }
        let count = 5 + groups + sizes[lowBits]
        guard let bits else { return count }

        bits.pointee.write(1, 2)
        bits.pointee.write(lowBits, 2)
        bits.pointee.write(lengths[0] != 0 ? 1 : 0, 1)
        i = 0
        behind = 0
        while i < end {
            var start = i
            while lengths[start] == 0 { start += 1 }
            if start > 0 { bits.pointee.writeNumber(start - behind + 1, 2) }
            i = start
            while i < end && lengths[i] != 0 { i += 1 }
            bits.pointee.writeNumber(i - start + 1, 2)
            for k in start..<i {
                bits.pointee.write(1, differences[k] >> lowBits + 1)
                bits.pointee.write(differences[k] & (1 << lowBits - 1), lowBits)
            }
            behind = i
        }
        if end < lengths.count { bits.pointee.writeNumber(lengths.count - end + 1, 2) }
        return count
    }

    /// Gives each value its code: the short codes first, and values with the same length in their order. The streams start with the lowest bit, so the codes are
    /// reversed. The upper half of a number is the length of the code.
    private func findCodes() -> [UInt32] {
        var codes = [UInt32](repeating: 0, count: lengths.count)
        var next = 0
        for length in 1...KrakenCodeLengths.longestCode {
            for i in 0..<lengths.count where Int(lengths[i]) == length {
                var code = 0
                for bit in 0..<length { code |= (next >> (KrakenCodeLengths.longestCode - 1 - bit) & 1) << bit }
                codes[i] = UInt32(length << 16 | code)
                next += 1 << (KrakenCodeLengths.longestCode - length)
            }
        }
        return codes
    }

    /// Writes the codes of every third byte.
    private static func writeStream(_ data: UnsafePointer<UInt8>, _ count: Int, _ codes: UnsafeBufferPointer<UInt32>, _ target: UnsafeMutablePointer<UInt8>, _ size: Int) {
        let codes = codes.baseAddress!
        var bits: UInt64 = 0
        var waiting: UInt64 = 0
        var at = 0
        var i = 0
        while i < count {
            let code = codes[Int(data[i])]
            bits |= UInt64(code & 0xFFFF) &<< waiting
            waiting &+= UInt64(code &>> 16)
            i &+= 3
            if waiting < 32 { continue }
            UnsafeMutableRawPointer(target + at).storeBytes(of: UInt32(truncatingIfNeeded: bits).littleEndian, as: UInt32.self)
            at &+= 4
            bits &>>= 32
            waiting &-= 32
        }
        while at < size {
            target[at] = UInt8(truncatingIfNeeded: bits)
            at += 1
            bits &>>= 8
        }
    }

    /// How long it takes to copy a stored array.
    static func timeOfCopy(_ count: Int) -> Float { Float(count) * 0.0625 }
}
