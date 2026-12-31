import Foundation

/// LZ4 blocks without frame, as used in ZSO files and in version 2 of CSO.
enum Lz4Block {
    /// Decompresses a block. Stops when the target is full, because padding may follow the block. Returns the number of bytes written.
    static func decompress(_ source: [UInt8], _ sourceOffset: Int, _ sourceCount: Int, _ target: inout [UInt8], _ targetOffset: Int, _ targetCount: Int) throws -> Int {
        precondition(sourceOffset >= 0 && sourceCount >= 0 && sourceOffset + sourceCount <= source.count)
        precondition(targetOffset >= 0 && targetCount >= 0 && targetOffset + targetCount <= target.count)
        if sourceCount == 0 || targetCount == 0 { return 0 }
        return try source.withUnsafeBufferPointer { source in
            try target.withUnsafeMutableBufferPointer { target in
                try decompress(source.baseAddress! + sourceOffset, sourceCount, target.baseAddress! + targetOffset, targetCount)
            }
        }
    }

    static func decompress(_ source: UnsafePointer<UInt8>, _ sourceCount: Int, _ target: UnsafeMutablePointer<UInt8>, _ targetCount: Int) throws -> Int {
        var from = 0
        var to = 0
        while from < sourceCount && to < targetCount {
            let token = Int(source[from])
            from += 1
            var literals = token >> 4
            if literals == 15 { literals += try readLength(source, &from, sourceCount) }
            if literals > sourceCount - from { throw damaged() }
            let copied = min(literals, targetCount - to)
            memcpy(target + to, source + from, copied)
            from += literals
            to += copied
            if from >= sourceCount || to == targetCount { break }

            if from + 2 > sourceCount { throw damaged() }
            let distance = Int(source[from]) | Int(source[from + 1]) << 8
            from += 2
            if distance == 0 || distance > to { throw damaged() }
            var length = token & 15
            if length == 15 { length += try readLength(source, &from, sourceCount) }
            length = min(length + Lz4Encoder.minMatch, targetCount - to)
            // The copied part may overlap itself, that repeats a short pattern.
            var done = 0
            while done < length {
                let part = min(distance + done, length - done)
                memcpy(target + to + done, target + to - distance, part)
                done += part
            }
            to += length
        }
        return to
    }

    /// The rest of a length that does not fit into its token.
    private static func readLength(_ source: UnsafePointer<UInt8>, _ from: inout Int, _ end: Int) throws -> Int {
        var length = 0
        while true {
            if from >= end { throw damaged() }
            let more = Int(source[from])
            from += 1
            length += more
            if more != 255 { return length }
        }
    }

    /// Compresses a block of up to 256 KB. Returns the size of the compressed block, or 0 when it does not fit into the target.
    /// - Parameter level: 1 (fast) to 9 (small).
    static func compress(_ source: [UInt8], _ target: inout [UInt8], level: Int = 9) -> Int {
        let space = target.count
        return Lz4Encoder(maxBlock: source.count, level: level).compress(source, 0, source.count, &target, 0, space)
    }

    private static func damaged() -> FormatException { FormatException(t("The compressed block is damaged.")) }
}

/// Compresses many blocks with the same tables. Not for use from several threads.
final class Lz4Encoder {
    static let minMatch = 4
    private static let hashBits = 14
    private static let maxDistance = 65535

    // Rules of the format: the last five bytes are literals and the last match starts at least twelve bytes before the end.
    private static let lastLiterals = 5
    private static let lastMatch = 12

    private let maxBlock: Int
    private let depth: Int
    /// The last position for each hash value, and for each position the one before it with the same hash value.
    private let heads = UnsafeMutablePointer<Int32>.allocate(capacity: 1 << hashBits)
    private let chain: UnsafeMutablePointer<Int32>

    init(maxBlock: Int, level: Int) {
        self.maxBlock = max(1, maxBlock)
        depth = 1 << min(max(level, 1), 12)
        chain = UnsafeMutablePointer<Int32>.allocate(capacity: self.maxBlock)
    }

    deinit {
        heads.deallocate()
        chain.deallocate()
    }

    /// Size of the compressed block, or 0 when it does not fit into the space of the target.
    func compress(_ source: [UInt8], _ sourceOffset: Int, _ count: Int, _ target: inout [UInt8], _ targetOffset: Int, _ space: Int) -> Int {
        precondition(count <= maxBlock, "The block is larger than announced.")
        precondition(sourceOffset >= 0 && count >= 0 && sourceOffset + count <= source.count)
        precondition(targetOffset >= 0 && space >= 0 && targetOffset + space <= target.count)
        return source.withUnsafeBytes { source in
            target.withUnsafeMutableBytes { target in
                guard let start = target.baseAddress else { return 0 }
                var writer = Writer(target: start + targetOffset, space: space)
                // An empty list has no address, and then nothing is read.
                return compress((source.baseAddress ?? UnsafeRawPointer(start)) + sourceOffset, count, &writer) ? writer.size : 0
            }
        }
    }

    private func compress(_ source: UnsafeRawPointer, _ size: Int, _ writer: inout Writer) -> Bool {
        heads.update(repeating: -1, count: 1 << Self.hashBits)
        var inserted = 0
        var anchor = 0
        var position = 0
        while position < size - Self.lastMatch {
            var (length, from) = findMatch(source, size, position, &inserted)
            if length < Self.minMatch {
                position += 1
                continue
            }
            // A longer match one byte later is usually the better choice.
            while position + 1 < size - Self.lastMatch {
                let (better, other) = findMatch(source, size, position + 1, &inserted)
                if better <= length { break }
                position += 1
                length = better
                from = other
            }
            if !writer.write(source + anchor, position - anchor, position - from, length) { return false }
            position += length
            anchor = position
        }
        return writer.write(source + anchor, size - anchor, 0, 0)
    }

    /// The longest match for a position: its length and where it starts.
    private func findMatch(_ source: UnsafeRawPointer, _ size: Int, _ position: Int, _ inserted: inout Int) -> (length: Int, from: Int) {
        let heads = heads
        let chain = chain
        while inserted <= position {
            let next = UInt32(littleEndian: source.loadUnaligned(fromByteOffset: inserted, as: UInt32.self))
            let slot = Int((next &* 2_654_435_761) >> UInt32(32 - Self.hashBits))
            chain[inserted] = heads[slot]
            heads[slot] = Int32(truncatingIfNeeded: inserted)
            inserted += 1
        }

        var best = 0
        var match = -1
        var tries = depth
        let limit = size - Self.lastLiterals - position
        let here = (source + position).assumingMemoryBound(to: UInt8.self)
        var candidate = Int(chain[position])
        while candidate >= 0 && position - candidate <= Self.maxDistance && tries > 0 {
            tries -= 1
            let there = (source + candidate).assumingMemoryBound(to: UInt8.self)
            if best == 0 || (best < limit && there[best] == here[best]) {
                let length = Self.equalBytes(there, here, limit)
                if length > best {
                    best = length
                    match = candidate
                }
            }
            candidate = Int(chain[candidate])
        }
        return (best, match)
    }

    /// How many bytes are the same at two places, up to a limit.
    @inline(__always) private static func equalBytes(_ a: UnsafePointer<UInt8>, _ b: UnsafePointer<UInt8>, _ limit: Int) -> Int {
        var length = 0
        while length + 8 <= limit {
            let difference = UnsafeRawPointer(a + length).loadUnaligned(as: UInt64.self) ^ UnsafeRawPointer(b + length).loadUnaligned(as: UInt64.self)
            if difference != 0 { return length + UInt64(littleEndian: difference).trailingZeroBitCount / 8 }
            length += 8
        }
        while length < limit && a[length] == b[length] { length += 1 }
        return length
    }

    /// Puts literals and matches into the target.
    private struct Writer {
        let target: UnsafeMutableRawPointer
        let space: Int
        var size = 0

        /// Writes literals and a match. A length of 0 writes the end of the block. False when the target is full.
        mutating func write(_ literalStart: UnsafeRawPointer, _ literals: Int, _ distance: Int, _ length: Int) -> Bool {
            let extra = length - Lz4Encoder.minMatch
            if size + 1 + extraBytes(literals) + literals + (length > 0 ? 2 + extraBytes(extra) : 0) > space { return false }
            put(min(literals, 15) << 4 | (length > 0 ? min(extra, 15) : 0))
            writeLength(literals)
            memcpy(target + size, literalStart, literals)
            size += literals
            if length == 0 { return true }
            put(distance)
            put(distance >> 8)
            writeLength(extra)
            return true
        }

        private mutating func put(_ value: Int) {
            target.storeBytes(of: UInt8(truncatingIfNeeded: value), toByteOffset: size, as: UInt8.self)
            size += 1
        }

        private func extraBytes(_ length: Int) -> Int { length < 15 ? 0 : (length - 15) / 255 + 1 }

        private mutating func writeLength(_ length: Int) {
            if length < 15 { return }
            var left = length - 15
            while left >= 255 {
                put(255)
                left -= 255
            }
            put(left)
        }
    }
}
