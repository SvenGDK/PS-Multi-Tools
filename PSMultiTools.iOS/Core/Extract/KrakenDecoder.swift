// Decompresses the blocks of PS5 packages. Their format has the name Kraken.
//
// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
// Its decoder is a translation of "ooz" by Powzix, https://github.com/powzix/ooz. License: GPL-3.0
import Foundation

/// The values are part of an error message.
enum KrakenResult: String, CaseIterable {
    case success = "Success"
    case malformed = "Malformed"
    case unsupportedEntropy = "UnsupportedEntropy"
}

/// Decompresses blocks of up to 256 KB. A block has one or two halves with up to 128 KB. Most halves have four arrays: bytes that are not repeated, commands,
/// distances and lengths. Each array can have codes of different lengths (Huffman).
///
/// One object belongs to one thread at a time. Its memory is used for every block again.
final class KrakenDecoder {
    static let blockSize = 0x40000

    /// Size of the first half of a block. Smaller blocks have only one.
    static let halfSize = 0x20000

    /// The literals are differences to the bytes of the last match.
    static let deltaLiterals = 1

    /// The half has matches. Without this flag it is a single array.
    static let matches = 2

    /// The half does not refer to the first one.
    static let startsNew = 4

    /// The half is stored as it is. The sizes tell the same.
    static let stored = 8
    private static let secondStartsNew = startsNew << 4

    private static let malformed = -1
    private static let unsupported = -2
    private static let seedSize = 8
    private static let mostLongLengths = 512

    /// The code of a length that has a number of its own.
    private static let long: UInt8 = 255

    /// Free bytes around every part of the memory. The fast copies and the streams go over the end of a part, also when it is damaged.
    private static let edge = 64

    /// So many short commands are done at once. They can go 48 literals too far before it is noticed, and a copy reads 8 of them.
    private static let group = 24

    /// The packed block. The caller fills it before ``decode(_:_:_:_:_:)``. The memory belongs to this object.
    let packed: UnsafeMutableBufferPointer<UInt8>

    private let memory: UnsafeMutableRawPointer
    private let source: UnsafePointer<UInt8>
    private let literals: UnsafeMutablePointer<UInt8>
    private let commands: UnsafeMutablePointer<UInt8>
    private let distanceCodes: UnsafeMutablePointer<UInt8>
    private let distanceRests: UnsafeMutablePointer<UInt8>
    private let lengthCodes: UnsafeMutablePointer<UInt8>
    private let distances: UnsafeMutablePointer<Int32>
    private let lengths: UnsafeMutablePointer<Int32>
    private let longLengths: UnsafeMutablePointer<Int32>
    private let codes = HuffmanCodes()

    init() {
        let half = Self.halfSize
        let sizes = [Self.blockSize, half, half, half, half, half / 4, half * 4, half, Self.mostLongLengths * 4]
        let total = sizes.reduce(Self.edge) { $0 + $1 + Self.edge }
        memory = .allocate(byteCount: total, alignment: 64)
        let start = memory.initializeMemory(as: UInt8.self, repeating: 0, count: total)
        var next = Self.edge
        let parts = sizes.map { size in
            defer { next += size + Self.edge }
            return start + next
        }
        packed = UnsafeMutableBufferPointer(start: parts[0], count: Self.blockSize)
        source = UnsafePointer(parts[0])
        literals = parts[1]
        commands = parts[2]
        distanceCodes = parts[3]
        distanceRests = parts[4]
        lengthCodes = parts[5]
        distances = UnsafeMutableRawPointer(parts[6]).assumingMemoryBound(to: Int32.self)
        lengths = UnsafeMutableRawPointer(parts[7]).assumingMemoryBound(to: Int32.self)
        longLengths = UnsafeMutableRawPointer(parts[8]).assumingMemoryBound(to: Int32.self)
    }

    deinit { memory.deallocate() }

    /// Decompresses the first `packedSize` bytes of ``packed``.
    /// - Parameters:
    ///   - firstSize: Packed size of the first half. It only matters when there are two halves.
    ///   - flags: Four bits for each half, see the constants.
    ///   - target: Place for the block. It has garbage after an error.
    ///   - size: Size of the block.
    func decode(_ packedSize: Int, _ firstSize: Int, _ flags: Int, _ target: UnsafeMutableRawPointer, _ size: Int) -> KrakenResult {
        if size <= 0 { return packedSize == 0 ? .success : .malformed }
        let hasTwo = size > Self.halfSize
        let first = hasTwo ? firstSize : packedSize
        if size > Self.blockSize || packedSize > Self.blockSize || first <= 0 || first > packedSize { return .malformed }

        var error = decodeHalf(0, first, flags, target, target, min(size, Self.halfSize))
        // The second half can refer to the first one, except when it starts new.
        if error == 0 && hasTwo {
            let start = target + Self.halfSize
            error = decodeHalf(first, packedSize, flags >> 4, flags & Self.secondStartsNew != 0 ? start : target, start, size - Self.halfSize)
        }
        return error == 0 ? .success : error == Self.unsupported ? .unsupportedEntropy : .malformed
    }

    /// Decompresses into a part of a list.
    func decode(_ packedSize: Int, _ firstSize: Int, _ flags: Int, _ target: inout [UInt8], _ offset: Int, _ size: Int) -> KrakenResult {
        if size <= 0 || size > Self.blockSize { return size <= 0 && packedSize == 0 ? .success : .malformed }
        precondition(offset >= 0 && size <= target.count - offset)
        return target.withUnsafeMutableBytes { decode(packedSize, firstSize, flags, $0.baseAddress! + offset, size) }
    }

    /// Decompresses the packed bytes `from` to `end`. Matches can refer to all bytes from `first` on. Returns 0 or an error.
    private func decodeHalf(_ from: Int, _ end: Int, _ flags: Int, _ first: UnsafeMutableRawPointer, _ start: UnsafeMutableRawPointer, _ size: Int) -> Int {
        if end - from == size {
            start.copyMemory(from: source + from, byteCount: size)
            return 0
        }
        if flags & Self.matches != 0 { return decodeMatches(from, end, flags & Self.deltaLiterals != 0, first, start, size) }

        // The half is a single array. It has to use all bytes.
        let output = start.assumingMemoryBound(to: UInt8.self)
        let array = readArray(from, end, size, output)
        if array.used < 0 { return array.used }
        if array.used != end - from || array.size != size { return Self.malformed }
        if array.data != UnsafePointer(output) { output.update(from: array.data, count: size) }
        return 0
    }

    private func decodeMatches(_ from: Int, _ packedEnd: Int, _ areDeltas: Bool, _ first: UnsafeMutableRawPointer, _ start: UnsafeMutableRawPointer, _ size: Int) -> Int {
        var end = packedEnd
        var at = from
        var output = start
        // Matches need something to refer to, so the first bytes are stored.
        if first == start {
            if end - at < Self.seedSize || size < Self.seedSize { return Self.malformed }
            output.copyMemory(from: source + at, byteCount: Self.seedSize)
            at += Self.seedSize
            output += Self.seedSize
        }

        // The long lengths can have a part of their own at the end.
        var longSize = -1
        if at < end && source[at] >= 0x80 {
            let flag = source[at]
            at += 1
            if flag & 0x40 != 0 { return Self.malformed }
            longSize = Int(flag & 0x3F)
            if longSize > 0x1F {
                if at >= end { return Self.malformed }
                longSize += Int(source[at]) * 0x20
                at += 1
            }
            end -= longSize
            if end < at { return Self.malformed }
        }

        let literals = readArray(at, end, size, self.literals)
        if literals.used < 0 { return literals.used }
        at += literals.used
        let commands = readArray(at, end, size, self.commands)
        if commands.used < 0 { return commands.used }
        at += commands.used
        if end - at < 3 { return Self.malformed }

        // Distances can be a multiple of a number and a rest.
        var scale = 0
        if source[at] >= 0x80 {
            scale = Int(source[at]) - 127
            at += 1
        }
        let codes = readArray(at, end, commands.size, distanceCodes)
        if codes.used < 0 { return codes.used }
        at += codes.used
        var rests = codes
        if scale > 1 {
            rests = readArray(at, end, codes.size, distanceRests)
            if rests.used < 0 { return rests.used }
            if rests.size != codes.size { return Self.malformed }
            at += rests.used
        }

        let lengths = readArray(at, end, size / 4, lengthCodes)
        if lengths.used < 0 { return lengths.used }
        at += lengths.used
        if !readNumbers(at, end, longSize, codes, scale, lengths) { return Self.malformed }
        if scale > 1 { for i in 0..<codes.size { distances[i] = distances[i] &* Int32(scale) &- Int32(rests.data[i]) } }

        let isComplete = areDeltas
            ? runCommands(literals, commands, codes.size, lengths.size, first, output, start + size, true)
            : runCommands(literals, commands, codes.size, lengths.size, first, output, start + size, false)
        return isComplete ? 0 : Self.malformed
    }

    // MARK: - Arrays

    /// One of the arrays of a half.
    private struct Part {
        /// How many packed bytes it needs, or an error.
        let used: Int
        /// An array without codes stays in the packed bytes.
        let data: UnsafePointer<UInt8>
        let size: Int
    }

    /// Reads one array with at most `most` bytes. `output` gets it when it has codes.
    private func readArray(_ from: Int, _ end: Int, _ most: Int, _ output: UnsafeMutablePointer<UInt8>) -> Part {
        func failed(_ error: Int) -> Part { Part(used: error, data: source, size: 0) }
        if end - from < 2 { return failed(Self.malformed) }
        let first = byte(from)
        let isShort = first >= 0x80
        let type = first >> 4 & 7
        if type == 0 {
            let head = isShort ? 2 : 3
            if end - from < head { return failed(Self.malformed) }
            let size = isShort ? (first << 8 | byte(from + 1)) & 0xFFF : first << 16 | byte(from + 1) << 8 | byte(from + 2)
            if size > most || end - from - head < size { return failed(Self.malformed) }
            return Part(used: head + size, data: source + from + head, size: size)
        }

        let head = isShort ? 3 : 5
        if end - from < head { return failed(Self.malformed) }
        let packedSize: Int
        let size: Int
        if isShort {
            let bits = first << 16 | byte(from + 1) << 8 | byte(from + 2)
            packedSize = bits & 0x3FF
            size = packedSize + (bits >> 10 & 0x3FF) + 1
        } else {
            let bits = byte(from + 1) << 24 | byte(from + 2) << 16 | byte(from + 3) << 8 | byte(from + 4)
            packedSize = bits & 0x3FFFF
            size = ((bits >> 18 | first << 14) & 0x3FFFF) + 1
            if packedSize >= size { return failed(Self.malformed) }
        }
        if end - from - head < packedSize || size > most { return failed(Self.malformed) }
        // Packages have no other types.
        if type != 2 && type != 4 { return failed(Self.unsupported) }
        let start = from + head
        if !decodeCodes(start, start + packedSize, output, size, type == 4) { return failed(Self.malformed) }
        return Part(used: head + packedSize, data: UnsafePointer(output), size: size)
    }

    @inline(__always) private func byte(_ at: Int) -> Int { Int(source[at]) }

    private func decodeCodes(_ from: Int, _ end: Int, _ output: UnsafeMutablePointer<UInt8>, _ size: Int, _ hasSixStreams: Bool) -> Bool {
        let symbols = codes.read(source, from, end)
        if symbols < 1 { return false }
        if symbols == 1 {
            output.update(repeating: codes.onlySymbol, count: size)
            return true
        }
        if !codes.fillTable() { return false }

        var at = codes.end
        if !hasSixStreams {
            if at + 3 > end { return false }
            return decodeStreams(at + 2, at + 2 + (byte(at) | byte(at + 1) << 8), end, output, size)
        }
        if at + 6 > end { return false }
        let split = byte(at) | byte(at + 1) << 8 | byte(at + 2) << 16
        at += 3
        if split > end - at { return false }
        let half = at + split
        let left = byte(at) | byte(at + 1) << 8
        at += 2
        if half - at < left + 2 || end - half < 3 { return false }
        let right = byte(half) | byte(half + 1) << 8
        if end - half - 2 < right + 2 { return false }
        let firstSize = (size + 1) / 2
        return decodeStreams(at, at + left, half, output, firstSize) && decodeStreams(half + 2, half + 2 + right, end, output + firstSize, size - firstSize)
    }

    /// Reads three streams of codes that take turns: the first one goes from `from` to `middle`, the second one from `end` back, and the third one from `middle`
    /// on, until it meets the second one. The lowest bit of a byte comes first.
    private func decodeStreams(_ from: Int, _ middle: Int, _ end: Int, _ output: UnsafeMutablePointer<UInt8>, _ size: Int) -> Bool {
        if middle > end { return false }
        let table = UnsafePointer(codes.table)
        let start = UnsafeRawPointer(source)
        let last = start + end - 8
        // Places are counted in bits from the first packed byte on, and for the second stream from its end.
        let firstLimit = middle * 8
        let otherLimit = end * 8
        var a = from * 8
        var b = 0
        var c = firstLimit
        var at = output
        let stop = output + size

        /// The symbol of the code at the start of the bits. The low byte of a code is its length, and a shift only looks at the lowest six bits.
        @inline(__always) func next(_ bits: inout UInt64, _ used: inout UInt64) -> UInt64 {
            let code = UInt64(table[Int(bits & 0x7FF)])
            bits &>>= code
            used &+= code
            return code >> 8
        }

        // At least 57 of the bits are valid, which is enough for five codes. All symbols of a round are written with two stores, and the next round starts at the
        // last byte of them.
        while stop - at >= 16 {
            var one = (start + a >> 3).loadUnaligned(as: UInt64.self) &>> UInt64(a & 7)
            var two = (last - b >> 3).loadUnaligned(as: UInt64.self).byteSwapped &>> UInt64(b & 7)
            var three = (start + c >> 3).loadUnaligned(as: UInt64.self) &>> UInt64(c & 7)
            var usedOne: UInt64 = 0, usedTwo: UInt64 = 0, usedThree: UInt64 = 0
            var low = next(&one, &usedOne)
            low |= next(&two, &usedTwo) << 8
            low |= next(&three, &usedThree) << 16
            low |= next(&one, &usedOne) << 24
            low |= next(&two, &usedTwo) << 32
            low |= next(&three, &usedThree) << 40
            low |= next(&one, &usedOne) << 48
            low |= next(&two, &usedTwo) << 56
            var high = next(&three, &usedThree)
            high |= next(&one, &usedOne) << 8
            high |= next(&two, &usedTwo) << 16
            high |= next(&three, &usedThree) << 24
            high |= next(&one, &usedOne) << 32
            high |= next(&two, &usedTwo) << 40
            high |= next(&three, &usedThree) << 48
            UnsafeMutableRawPointer(at).storeBytes(of: low, as: UInt64.self)
            UnsafeMutableRawPointer(at + 8).storeBytes(of: high, as: UInt64.self)
            // The sum of five lengths is at most 55, so the symbols do not change it.
            a += Int(usedOne & 0xFF)
            b += Int(usedTwo & 0xFF)
            c += Int(usedThree & 0xFF)
            if a > firstLimit || b + c > otherLimit { return false }
            at += 15
        }

        // Again at most five codes of each stream.
        if at < stop {
            var one = (start + a >> 3).loadUnaligned(as: UInt64.self) &>> UInt64(a & 7)
            var two = (last - b >> 3).loadUnaligned(as: UInt64.self).byteSwapped &>> UInt64(b & 7)
            var three = (start + c >> 3).loadUnaligned(as: UInt64.self) &>> UInt64(c & 7)
            var usedOne: UInt64 = 0, usedTwo: UInt64 = 0, usedThree: UInt64 = 0
            while true {
                at[0] = UInt8(truncatingIfNeeded: next(&one, &usedOne))
                at += 1
                if at == stop { break }
                at[0] = UInt8(truncatingIfNeeded: next(&two, &usedTwo))
                at += 1
                if at == stop { break }
                at[0] = UInt8(truncatingIfNeeded: next(&three, &usedThree))
                at += 1
                if at == stop { break }
            }
            a += Int(usedOne & 0xFF)
            b += Int(usedTwo & 0xFF)
            c += Int(usedThree & 0xFF)
        }
        // All bytes have to be used, and every byte by one stream only.
        return (a + 7) >> 3 == middle && (b + 7) >> 3 + (c + 7) >> 3 == end
    }

    // MARK: - Distances and lengths

    /// Fills `distances` and `lengths`. Their codes tell how many more bits belong to a number. The bits come from both ends of a part in turn, the highest bit of a
    /// byte first. The long lengths are behind them, or in a part of their own with `longSize` bytes, when that is not negative.
    private func readNumbers(_ from: Int, _ end: Int, _ longSize: Int, _ codes: Part, _ scale: Int, _ lengthCodes: Part) -> Bool {
        var bits = TwoWayBits(source, from, end)
        var longCount = 0
        if longSize < 0 {
            guard let count = bits.readCount() else { return false }
            longCount = count
        } else {
            for i in 0..<lengthCodes.size where lengthCodes.data[i] == Self.long { longCount += 1 }
        }
        if longCount > Self.mostLongLengths { return false }

        let distances = distances
        let data = codes.data
        let count = codes.size
        var i = 0
        // Both ends are only compared for every second number, because two numbers cannot leave the free bytes around the part.
        if scale != 0 {
            while i < count {
                if bits.isOver { return false }
                let code = Int(data[i])
                if code >> 3 > 26 { return false }
                distances[i] = Self.scaledDistance(code, bits.front)
                bits.frontUsed += code >> 3
                i += 1
                if i == count { break }
                let other = Int(data[i])
                if other >> 3 > 26 { return false }
                distances[i] = Self.scaledDistance(other, bits.back)
                bits.backUsed += other >> 3
                i += 1
            }
        } else {
            while i < count {
                if bits.isOver { return false }
                let code = Int(data[i])
                distances[i] = Self.distance(code, bits.front)
                bits.frontUsed += Self.distanceBits(code)
                i += 1
                if i == count { break }
                let other = Int(data[i])
                distances[i] = Self.distance(other, bits.back)
                bits.backUsed += Self.distanceBits(other)
                i += 1
            }
        }
        if bits.isOver { return false }

        if longSize < 0 {
            if !readLongLengths(&bits, longCount) { return false }
        } else {
            if !bits.isAtEnd { return false }
            var others = TwoWayBits(source, end, end + longSize)
            if !readLongLengths(&others, longCount) { return false }
        }

        let lengths = lengths
        var next = 0
        for i in 0..<lengthCodes.size {
            let code = lengthCodes.data[i]
            if code != Self.long {
                lengths[i] = Int32(code) + 3
            } else {
                if next >= longCount { return false }
                lengths[i] = longLengths[next] + 258
                next += 1
            }
        }
        return next == longCount
    }

    @inline(__always) private static func distanceBits(_ code: Int) -> Int { code < 0xF0 ? code >> 4 + 4 : code - 0xF0 + 16 }

    /// The numbers have 32 bits. Larger ones than a block has are found when they are used.
    @inline(__always) private static func distance(_ code: Int, _ bits: UInt64) -> Int32 {
        if code < 0xF0 {
            let count = code >> 4 + 4
            return Int32(truncatingIfNeeded: 248 - code & 15 - (1 << count | Int(bits &>> UInt64(64 - count))) << 4)
        }
        let count = code - 0xF0 + 4
        return Int32(truncatingIfNeeded: -8_322_816 - (1 << count | Int(bits >> UInt64(64 - count))) << 12 - Int((bits << UInt64(count)) >> 52))
    }

    @inline(__always) private static func scaledDistance(_ code: Int, _ bits: UInt64) -> Int32 {
        let count = code >> 3
        return Int32(truncatingIfNeeded: 8 - ((8 + code & 7) << count | Int((bits &>> 1) &>> UInt64(63 - count))))
    }

    /// Reads the lengths from both ends of a part. Some of its bits can be used already. Both sides have to meet at the end.
    private func readLongLengths(_ bits: inout TwoWayBits, _ count: Int) -> Bool {
        for i in 0..<count {
            if bits.isOver { return false }
            let isFront = i & 1 == 0
            let next = isFront ? bits.front : bits.back
            let zeros = next.leadingZeroBitCount
            if zeros > 12 { return false }
            longLengths[i] = Int32(truncatingIfNeeded: (next << UInt64(zeros)) >> UInt64(57 - zeros)) - 64
            if isFront { bits.frontUsed += zeros * 2 + 7 } else { bits.backUsed += zeros * 2 + 7 }
        }
        return bits.isAtEnd
    }

    /// Reads bits from both ends of a part. The highest bit of a byte comes first. At least 57 bits are valid.
    private struct TwoWayBits {
        private let first: UnsafeRawPointer
        private let last: UnsafeRawPointer
        private let size: Int
        var frontUsed = 0
        var backUsed = 0

        init(_ data: UnsafePointer<UInt8>, _ from: Int, _ end: Int) {
            first = UnsafeRawPointer(data) + from
            last = UnsafeRawPointer(data) + end - 8
            size = end - from
        }

        var front: UInt64 { @inline(__always) get { (first + frontUsed >> 3).loadUnaligned(as: UInt64.self).byteSwapped &<< UInt64(frontUsed & 7) } }

        var back: UInt64 { @inline(__always) get { (last - backUsed >> 3).loadUnaligned(as: UInt64.self) &<< UInt64(backUsed & 7) } }

        /// The ends have crossed each other.
        var isOver: Bool { @inline(__always) get { frontUsed + backUsed > size * 8 } }

        /// Every byte was used by one side.
        var isAtEnd: Bool { (frontUsed + 7) >> 3 + (backUsed + 7) >> 3 == size }

        /// Reads the number in front of the distances from the end. Nil when it is too large.
        mutating func readCount() -> Int? {
            let zeros = back.leadingZeroBitCount
            if zeros > 18 { return nil }
            backUsed += zeros
            let number = Int(back >> UInt64(63 - zeros))
            backUsed += zeros + 1
            return number - 1
        }
    }

    // MARK: - Matches

    /// Runs the commands: each one takes some new bytes and then bytes that were there before. The last three distances are remembered. The rest of the literals is
    /// behind the last match. With `areDeltas` the new bytes are differences to the bytes at the last distance. Both calls have it as a constant, so the compiler
    /// makes two functions of this one.
    @inline(__always) private func runCommands(
        _ literals: Part, _ commands: Part, _ distanceCount: Int, _ lengthCount: Int,
        _ first: UnsafeMutableRawPointer, _ start: UnsafeMutableRawPointer, _ end: UnsafeMutableRawPointer, _ areDeltas: Bool
    ) -> Bool {
        var literal = UnsafeRawPointer(literals.data)
        let literalEnd = literal + literals.size
        var nextDistance = UnsafePointer(distances)
        let lastDistance = nextDistance + distanceCount
        var nextLength = UnsafePointer(lengths)
        let lastLength = nextLength + lengthCount
        var command = commands.data
        let lastCommand = command + commands.size
        var at = start
        var recent = -8
        var second = -8
        var third = -8
        while command != lastCommand {
            // Most commands are short: up to two new bytes and a match of up to 16. A group of them cannot leave the half, and the free bytes behind the literals
            // are enough for it, so only the distances have to be checked for each one.
            if end - at >= Self.group * 18 && lastCommand - command >= Self.group && recent <= -8 {
                let groupEnd = command + Self.group
                repeat {
                    let bits = Int(command.pointee)
                    let length = bits >> 2 & 15
                    if bits & 3 == 3 || length == 15 { break }
                    command += 1
                    if areDeltas { Self.add8(at, literal, recent) } else { Self.copy8(at, literal) }
                    at += bits & 3
                    literal += bits & 3
                    let distance = Self.select(bits >> 6, &recent, &second, &third, &nextDistance)
                    // One comparison for both: the match starts inside of the block and does not overlap within eight bytes.
                    let back = at - first
                    if UInt(bitPattern: back &+ distance) > UInt(bitPattern: back &- 8) {
                        if distance >= 0 || distance < -back { return false }
                        Self.copyMatch(at, distance, length + 2, length + 2)
                        at += length + 2
                        break
                    }
                    Self.copy8(at, at + distance)
                    Self.copy8(at + 8, at + distance + 8)
                    at += length + 2
                } while command != groupEnd
                if literal > literalEnd { return false }
                if command == groupEnd { continue }
            }

            let bits = Int(command.pointee)
            command += 1
            var count = bits & 3
            if count == 3 {
                if nextLength == lastLength { return false }
                count = Int(nextLength.pointee)
                nextLength += 1
            }
            if count > literalEnd - literal || count > end - at { return false }
            if areDeltas { Self.addRun(at, literal, recent, count, end - at) } else { Self.copyRun(at, literal, count, end - at) }
            at += count
            literal += count

            let distance = Self.select(bits >> 6, &recent, &second, &third, &nextDistance)
            if distance >= 0 || distance < first - at { return false }
            count = bits >> 2 & 15
            if count != 15 {
                count += 2
            } else {
                if nextLength == lastLength { return false }
                count = Int(nextLength.pointee) + 14
                nextLength += 1
            }
            if count > end - at { return false }
            Self.copyMatch(at, distance, count, end - at)
            at += count
        }

        let rest = end - at
        if nextDistance != lastDistance || nextLength != lastLength || rest != literalEnd - literal { return false }
        if areDeltas { Self.addRun(at, literal, recent, rest, rest) } else { at.copyMemory(from: literal, byteCount: rest) }
        return true
    }

    /// The distance of a command, which becomes the most recent one. Nobody can predict its kind, so all of them are loaded and one is selected. The list has free
    /// places at its end, so reading too far does no harm. The end of the commands notices it.
    @inline(__always) private static func select(_ kind: Int, _ recent: inout Int, _ second: inout Int, _ third: inout Int, _ next: inout UnsafePointer<Int32>) -> Int {
        let new = Int(next.pointee)
        let distance = kind == 0 ? recent : kind == 1 ? second : kind == 2 ? third : new
        next += kind == 3 ? 1 : 0
        third = kind >= 2 ? second : third
        second = kind >= 1 ? recent : second
        recent = distance
        return distance
    }

    @inline(__always) private static func copy8(_ to: UnsafeMutableRawPointer, _ from: UnsafeRawPointer) {
        to.storeBytes(of: from.loadUnaligned(as: UInt64.self), as: UInt64.self)
    }

    @inline(__always) private static func copy16(_ to: UnsafeMutableRawPointer, _ from: UnsafeRawPointer) {
        to.storeBytes(of: from.loadUnaligned(as: SIMD2<UInt64>.self), as: SIMD2<UInt64>.self)
    }

    /// Adds eight bytes to the ones at a distance.
    @inline(__always) private static func add8(_ to: UnsafeMutableRawPointer, _ from: UnsafeRawPointer, _ distance: Int) {
        let sum = from.loadUnaligned(as: SIMD8<UInt8>.self) &+ UnsafeRawPointer(to + distance).loadUnaligned(as: SIMD8<UInt8>.self)
        to.storeBytes(of: sum, as: SIMD8<UInt8>.self)
    }

    @inline(__always) private static func add16(_ to: UnsafeMutableRawPointer, _ from: UnsafeRawPointer, _ distance: Int) {
        let sum = from.loadUnaligned(as: SIMD16<UInt8>.self) &+ UnsafeRawPointer(to + distance).loadUnaligned(as: SIMD16<UInt8>.self)
        to.storeBytes(of: sum, as: SIMD16<UInt8>.self)
    }

    /// Copies new bytes. `room` is the number of bytes that can be written.
    @inline(__always) private static func copyRun(_ to: UnsafeMutableRawPointer, _ from: UnsafeRawPointer, _ count: Int, _ room: Int) {
        if room - count < 16 {
            to.copyMemory(from: from, byteCount: count)
            return
        }
        var done = 0
        repeat {
            copy16(to + done, from + done)
            done += 16
        } while done < count
    }

    /// Adds new bytes to the ones at the distance. The results can be the bytes at the distance of the next ones.
    private static func addRun(_ to: UnsafeMutableRawPointer, _ from: UnsafeRawPointer, _ distance: Int, _ count: Int, _ room: Int) {
        var done = 0
        if distance <= -16 {
            let end = room - count >= 16 ? count : count - 15
            while done < end {
                add16(to + done, from + done, distance)
                done += 16
            }
        } else if distance <= -8 {
            let end = room - count >= 8 ? count : count - 7
            while done < end {
                add8(to + done, from + done, distance)
                done += 8
            }
        }
        let bytes = to.assumingMemoryBound(to: UInt8.self)
        while done < count {
            bytes[done] = from.load(fromByteOffset: done, as: UInt8.self) &+ bytes[done + distance]
            done += 1
        }
    }

    /// Copies the bytes at the distance. The copied bytes can be the source of the next ones.
    private static func copyMatch(_ to: UnsafeMutableRawPointer, _ distance: Int, _ count: Int, _ room: Int) {
        var done = 0
        if distance <= -16 {
            let end = room - count >= 16 ? count : count - 15
            while done < end {
                copy16(to + done, to + distance + done)
                done += 16
            }
        } else if distance <= -8 {
            let end = room - count >= 8 ? count : count - 7
            while done < end {
                copy8(to + done, to + distance + done)
                done += 8
            }
        }
        let bytes = to.assumingMemoryBound(to: UInt8.self)
        while done < count {
            bytes[done] = bytes[done + distance]
            done += 1
        }
    }

    // MARK: - Unknown blocks

    /// Finds out how a packed half is stored when that is not known. The bytes do not tell whether the literals are differences.
    /// - Parameter size: Size of the half after decompression.
    /// - Returns: The flags of the half without ``startsNew``, or -1 when it is not certain.
    func findFlags(_ from: Int, _ end: Int, _ size: Int, _ isFirst: Bool) -> Int {
        let count = end - from
        if count == size { return Self.stored }
        // A single array starts with its type and both sizes.
        if count > 5 && byte(from) & 0xC0 == 0 {
            let sizes = (byte(from) & 15) << 32 | byte(from + 1) << 24 | byte(from + 2) << 16 | byte(from + 3) << 8 | byte(from + 4)
            if sizes == (size - 1) << 18 | (count - 5) { return 0 }
        }
        // The literals are the first array, behind the first bytes and the size of the last part. Only an array without codes begins with a small number.
        var at = from + (isFirst ? Self.seedSize : 0)
        if at + 2 < end { at += byte(at) & 0xA0 == 0xA0 ? 2 : 1 }
        return at < end && byte(at) < 4 ? Self.matches : -1
    }
}
