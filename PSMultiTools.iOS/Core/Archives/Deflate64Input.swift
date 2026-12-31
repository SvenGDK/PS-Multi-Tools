import Foundation

/// Unpacks Deflate64 data. It is Deflate with a history of 64 KB and longer matches. Windows packs files over 2 GB this way.
final class Deflate64Input: ByteInput {
    /// The tables for quick reading know codes up to this length.
    private static let quickBits = 10
    private static let mostBits = 15

    /// Length and extra bits for the symbols from 257 on.
    private static let lengths: [(base: Int, bits: Int)] = [
        (3, 0), (4, 0), (5, 0), (6, 0), (7, 0), (8, 0), (9, 0), (10, 0), (11, 1), (13, 1), (15, 1), (17, 1), (19, 2), (23, 2), (27, 2), (31, 2),
        (35, 3), (43, 3), (51, 3), (59, 3), (67, 4), (83, 4), (99, 4), (115, 4), (131, 5), (163, 5), (195, 5), (227, 5), (3, 16),
    ]

    /// In which order the lengths of the codes for the other codes come.
    private static let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    /// A code of Deflate. Its bits come with the highest one first.
    private struct Code {
        /// By the next ``quickBits`` bits: the symbol in the higher bits and the length of its code in the lowest 4. 0 for longer codes.
        private var quick = [UInt16](repeating: 0, count: 1 << Deflate64Input.quickBits)
        private var counts = [Int](repeating: 0, count: Deflate64Input.mostBits + 1)
        private var symbols: [UInt16] = []

        init(_ lengths: ArraySlice<UInt8>) throws {
            for length in lengths { counts[Int(length)] += 1 }
            counts[0] = 0
            var next = 0
            for length in 1...Deflate64Input.mostBits {
                if next + counts[length] > 1 << length { throw DataFormatException("A code of Deflate64 is damaged.") }
                for (symbol, own) in lengths.enumerated() where Int(own) == length {
                    symbols.append(UInt16(symbol))
                    if length <= Deflate64Input.quickBits {
                        let first = (0..<length).reduce(0) { $0 | ((next >> $1) & 1) << (length - 1 - $1) }
                        for place in stride(from: first, to: quick.count, by: 1 << length) { quick[place] = UInt16(symbol << 4 | length) }
                    }
                    next += 1
                }
                next <<= 1
            }
        }

        /// Takes one symbol. There have to be at least 15 bits.
        @inline(__always) func read(_ bits: inout LowBits) throws -> Int {
            let entry = Int(quick[bits.peek(Deflate64Input.quickBits)])
            if entry != 0 {
                bits.drop(entry & 15)
                return entry >> 4
            }
            return try readLong(&bits)
        }

        private func readLong(_ bits: inout LowBits) throws -> Int {
            var code = 0
            var first = 0
            var place = 0
            let next = bits.peek(Deflate64Input.mostBits)
            for length in 1...Deflate64Input.mostBits {
                code |= (next >> (length - 1)) & 1
                let count = counts[length]
                if code - first < count {
                    bits.drop(length)
                    return Int(symbols[place + code - first])
                }
                place += count
                first = (first + count) << 1
                code <<= 1
            }
            throw DataFormatException("A code of Deflate64 is damaged.")
        }
    }

    private enum Block {
        case none
        case plain(left: Int)
        case packed(symbols: Code, distances: Code)
    }

    private let packed: PackedBuffer
    private let window: UnpackWindow
    private var bits: LowBits
    private var block = Block.none
    private var isLast = false
    /// The rest of a match that did not fit into the last call.
    private var pending = 0
    private var distance = 0

    init(_ input: ByteInput) throws {
        packed = try PackedBuffer(input, slack: 64)
        window = try UnpackWindow(1 << 16)
        bits = LowBits(packed.start)
    }

    override func close() { packed.close() }

    /// Makes sure that the next bits can be read, as many as the slack of the buffer allows.
    @inline(__always) private func prepare() throws { if bits.next > packed.last { try refill() } }

    private func refill() throws {
        if !packed.isAtEnd { bits.next = try packed.refill(bits.next) }
        if packed.isAtEnd && bits.used > packed.end { throw EOFException() }
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        while window.available == 0 {
            switch block {
            case .none:
                if isLast { return -1 }
                try startBlock()
            case .plain(let left): try copyPlain(left, count)
            case .packed(let symbols, let distances): try unpack(symbols, distances, count)
            }
        }
        return window.take(target, count)
    }

    private static func damage() -> DataFormatException { DataFormatException("A block of Deflate64 is damaged.") }

    private func startBlock() throws {
        try prepare()
        isLast = bits.take(1) == 1
        switch bits.take(2) {
        case 0:
            bits.drop(bits.count & 7)
            let size = bits.take(16)
            if size ^ bits.take(16) != 0xFFFF { throw Self.damage() }
            block = size == 0 ? .none : .plain(left: size)
        case 1:
            let lengths = [UInt8](repeating: 8, count: 144) + [UInt8](repeating: 9, count: 112) + [UInt8](repeating: 7, count: 24) + [UInt8](repeating: 8, count: 8)
            block = try .packed(symbols: Code(lengths[...]), distances: Code([UInt8](repeating: 5, count: 32)[...]))
        case 2: block = try readCodes()
        default: throw Self.damage()
        }
    }

    private func readCodes() throws -> Block {
        let symbolCount = bits.take(5) + 257
        let distanceCount = bits.take(5) + 1
        let lengthCount = bits.take(4) + 4
        var own = bytes(19)
        for place in Self.order.prefix(lengthCount) { own[place] = UInt8(bits.take(3)) }
        let code = try Code(own[...])
        var lengths: [UInt8] = []
        while lengths.count < symbolCount + distanceCount {
            try prepare()
            if bits.count < Self.mostBits { bits.fill() }
            let symbol = try code.read(&bits)
            var value: UInt8 = 0
            var count = 1
            switch symbol {
            case 16:
                guard let last = lengths.last else { throw Self.damage() }
                value = last
                count = 3 + bits.take(2)
            case 17: count = 3 + bits.take(3)
            case 18: count = 11 + bits.take(7)
            default: value = UInt8(symbol)
            }
            lengths += repeatElement(value, count: count)
        }
        if lengths.count > symbolCount + distanceCount { throw Self.damage() }
        return try .packed(symbols: Code(lengths[..<symbolCount]), distances: Code(lengths[symbolCount...]))
    }

    private func copyPlain(_ size: Int, _ count: Int) throws {
        let most = min(size, count, window.room)
        var done = 0
        while done < most {
            try prepare()
            // The next bytes can be in the bit buffer already.
            if bits.count > 0 {
                window.bytes[window.place] = UInt8(bits.take(8))
                window.place += 1
                done += 1
                continue
            }
            let part = min(most - done, packed.end - bits.next)
            if part == 0 { throw EOFException() }
            (window.bytes + window.place).update(from: bits.next, count: part)
            bits = LowBits(bits.next + part)
            window.place += part
            done += part
        }
        block = size == done ? .none : .plain(left: size - done)
    }

    private func unpack(_ symbols: Code, _ distances: Code, _ count: Int) throws {
        let ring = window.bytes
        let size = window.size
        let end = window.place + min(count, window.room)
        var place = window.place
        // The compiler can only keep a local copy in registers.
        var bits = bits
        defer {
            window.place = place
            self.bits = bits
        }
        if pending > 0 {
            let part = min(pending, end - place)
            UnpackWindow.copy(ring, size, place, distance, part)
            place += part
            pending -= part
        }
        while place < end {
            if bits.next > packed.last {
                self.bits = bits
                try refill()
                bits = self.bits
            }
            bits.fill()
            let symbol = try symbols.read(&bits)
            if symbol < 256 {
                ring[place] = UInt8(symbol)
                place += 1
                continue
            }
            if symbol == 256 {
                block = .none
                break
            }
            guard let (base, extra) = Self.lengths.at(symbol - 257) else { throw Self.damage() }
            let length = base + bits.take(extra)
            bits.fill()
            let slot = try distances.read(&bits)
            distance = slot < 4 ? slot : (2 | slot & 1) << (slot / 2 - 1) + bits.take(slot / 2 - 1)
            if distance >= max(place, window.known) { throw Self.damage() }
            let part = min(length, end - place)
            UnpackWindow.copy(ring, size, place, distance, part)
            place += part
            pending = length - part
        }
    }
}

/// Reads bits from memory without looking at its end, see ``PackedBuffer``. The lowest bit of a byte comes first.
private struct LowBits {
    var next: UnsafePointer<UInt8>
    private var bits: UInt64 = 0
    /// Number of bits in ``bits`` that belong to the data before ``next``.
    private(set) var count = 0

    init(_ next: UnsafePointer<UInt8>) { self.next = next }

    /// End of the bytes that were used at least in part.
    var used: UnsafePointer<UInt8> { next - count >> 3 }

    /// Has at least 56 bits after that. Reads up to eight bytes.
    @inline(__always) mutating func fill() {
        bits |= UInt64(littleEndian: UnsafeRawPointer(next).loadUnaligned(as: UInt64.self)) &<< UInt64(count)
        next += (63 - count) >> 3
        count |= 56
    }

    /// The next bits as number, without taking them. There have to be that many.
    @inline(__always) func peek(_ wanted: Int) -> Int { Int(truncatingIfNeeded: bits & (1 &<< UInt64(wanted) &- 1)) }

    @inline(__always) mutating func drop(_ wanted: Int) {
        bits = bits &>> UInt64(wanted)
        count -= wanted
    }

    /// Takes a number of 0 to 32 bits.
    @inline(__always) mutating func take(_ wanted: Int) -> Int {
        if count < wanted { fill() }
        let value = peek(wanted)
        drop(wanted)
        return value
    }
}
