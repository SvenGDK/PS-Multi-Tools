import Foundation

/// Unpacks a BZ2 file. Files with several streams one after the other are fine, too.
final class Bzip2Input: ByteInput {
    private static let groupSize = 50
    /// Longest code of a symbol.
    private static let mostBits = 20
    /// The table for quick reading knows codes up to this length.
    private static let quickBits = 10

    private let packed: PackedBuffer
    private var bits: HighBits
    /// For each byte of the block its value in the lowest 8 bits and the place of the byte that follows it in the others.
    private let block = UnsafeMutablePointer<UInt32>.allocate(capacity: 900_000)
    private var blockSize = 0
    private var hasStarted = false
    private var hasEnded = false

    // The way through the block.
    private var left = 0
    private var place = 0
    private var last: UInt8 = 0
    /// How often the last byte came.
    private var run = 0
    /// How often it still has to be repeated.
    private var repeats = 0
    /// Number of bytes up to the next one whose lowest bit was turned, see ``turns``.
    private var untilTurn = Int.max
    private var turn = 0

    private var crc: UInt32 = 0
    private var expectedCrc: UInt32 = 0
    private var streamCrc: UInt32 = 0

    /// By code and by the next ``quickBits`` bits: the symbol in the higher bits and the length of its code in the lowest 5. 0 for longer codes.
    private let quick = UnsafeMutablePointer<UInt16>.allocate(capacity: 6 << Bzip2Input.quickBits)

    /// The values that the block has. The last used one moves to the front, so frequent ones have small numbers.
    private let recent = UnsafeMutablePointer<UInt8>.allocate(capacity: 256)

    /// Finds the symbols of long codes.
    private struct Code {
        /// By the length: the first bits behind the codes of this length, filled up to ``mostBits`` bits.
        var limits = [Int](repeating: 0, count: Bzip2Input.mostBits + 1)
        /// By the length: what has to be added to a code to get the place of its symbol in ``symbols``.
        var offsets = [Int](repeating: 0, count: Bzip2Input.mostBits + 1)
        var symbols: [UInt16] = []
    }

    init(_ input: ByteInput) throws {
        packed = try PackedBuffer(input, slack: 256)
        bits = HighBits(packed.start)
    }

    deinit {
        block.deallocate()
        quick.deallocate()
        recent.deallocate()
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
        while true {
            if left == 0 && repeats == 0 {
                if hasEnded { return -1 }
                try nextBlock()
                continue
            }
            let done = unpack(target.assumingMemoryBound(to: UInt8.self), count)
            crc = Self.update(crc, target, done)
            if left == 0 && repeats == 0 && ~crc != expectedCrc { throw DataFormatException("The checksum of a block is wrong.") }
            if done > 0 { return done }
        }
    }

    /// Goes through the block. Four equal bytes have the number of further ones behind them.
    private func unpack(_ target: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        let block = block
        var (left, place, last, run, repeats, untilTurn) = (left, place, last, run, repeats, untilTurn)
        var done = 0
        while done < count {
            if repeats > 0 {
                let part = min(repeats, count - done)
                (target + done).update(repeating: last, count: part)
                repeats -= part
                done += part
                continue
            }
            if left == 0 { break }
            let entry = block[place]
            place = Int(entry >> 8)
            left -= 1
            var byte = UInt8(truncatingIfNeeded: entry)
            untilTurn -= 1
            if untilTurn == 0 {
                byte ^= 1
                turn = (turn + 1) % Self.turns.count
                untilTurn = Self.turns[turn]
            }
            if run == 4 {
                run = 0
                repeats = Int(byte)
                continue
            }
            run = byte == last ? run + 1 : 1
            last = byte
            target[done] = byte
            done += 1
        }
        // The number behind the last four bytes can be zero.
        (self.left, self.place, self.last, self.run, self.repeats, self.untilTurn) = (left, place, last, run, repeats, untilTurn)
        return done
    }

    private func nextBlock() throws {
        if !hasStarted { try startStream(isFirst: true) }
        while !hasEnded {
            try prepare()
            let mark = bits.take(24) << 24 | bits.take(24)
            let crc = UInt32(bits.take(32))
            if mark == 0x3141_5926_5359 {
                expectedCrc = crc
                streamCrc = (streamCrc << 1 | streamCrc >> 31) ^ crc
                self.crc = ~0
                try readBlock()
                return
            }
            if mark != 0x1772_4538_5090 { throw Self.damage() }
            if crc != streamCrc { throw DataFormatException("The checksum of BZ2 is wrong.") }
            // The next stream begins with a full byte.
            bits.drop(bits.count & 7)
            try startStream(isFirst: false)
        }
    }

    /// "BZh" and the size of the blocks in units of 100,000 bytes. Something else behind the end is ignored, because some programs fill up their files.
    private func startStream(isFirst: Bool) throws {
        try prepare()
        if packed.isAtEnd && bits.used == packed.end || bits.take(24) != 0x425A68 {
            if isFirst { throw DataFormatException("The start of a BZ2 file is missing.") }
            hasEnded = true
            return
        }
        let size = bits.take(8) - 0x30
        if !(1...9).contains(size) { throw Self.damage() }
        hasStarted = true
        blockSize = size * 100_000
        streamCrc = 0
    }

    private static func damage() -> DataFormatException { DataFormatException("A block of BZ2 is damaged.") }

    private func readBlock() throws {
        turn = 0
        untilTurn = bits.take(1) == 1 ? Self.turns[0] - 1 : Int.max
        let start = bits.take(24)
        var valueCount = 0
        let groups = bits.take(16)
        for group in 0..<16 where (groups >> (15 - group)) & 1 == 1 {
            let part = bits.take(16)
            for i in 0..<16 where (part >> (15 - i)) & 1 == 1 {
                recent[valueCount] = UInt8(group * 16 + i)
                valueCount += 1
            }
        }
        let codeCount = bits.take(3)
        let selectorCount = bits.take(15)
        if valueCount == 0 || !(2...6).contains(codeCount) || selectorCount == 0 { throw Self.damage() }

        // Which code each group of 50 symbols has. The number tells the place in a list whose last used code moves to the front.
        var selectors = bytes(selectorCount)
        var order = Array(0..<UInt8(codeCount))
        for i in 0..<selectorCount {
            try prepare()
            var place = 0
            while bits.take(1) == 1 {
                place += 1
                if place == codeCount { throw Self.damage() }
            }
            let code = order.remove(at: place)
            order.insert(code, at: 0)
            selectors[i] = code
        }
        let codes = try (0..<codeCount).map { try readCode(quick + $0 << Self.quickBits, valueCount + 2) }
        let size = try readSymbols(selectors, codes, valueCount + 1)
        if start >= size { throw Self.damage() }
        link(size)
        left = size
        place = Int(block[start] >> 8)
        run = 0
        repeats = 0
    }

    /// Reads the lengths of the codes of all symbols and makes the tables.
    private func readCode(_ quick: UnsafeMutablePointer<UInt16>, _ symbolCount: Int) throws -> Code {
        var lengths = [Int](repeating: 0, count: symbolCount)
        var length = bits.take(5)
        for i in 0..<symbolCount {
            while true {
                try prepare()
                if !(1...Self.mostBits).contains(length) { throw Self.damage() }
                if bits.take(1) == 0 { break }
                length += bits.take(1) == 0 ? 1 : -1
            }
            lengths[i] = length
        }
        quick.update(repeating: 0, count: 1 << Self.quickBits)
        var code = Code()
        var next = 0
        for length in 1...Self.mostBits {
            code.offsets[length] = code.symbols.count - next
            for symbol in 0..<symbolCount where lengths[symbol] == length {
                if next >= 1 << length { throw Self.damage() }
                code.symbols.append(UInt16(symbol))
                if length <= Self.quickBits {
                    let free = Self.quickBits - length
                    (quick + next << free).update(repeating: UInt16(symbol << 5 | length), count: 1 << free)
                }
                next += 1
            }
            code.limits[length] = next << (Self.mostBits - length)
            next <<= 1
        }
        return code
    }

    /// Reads the packed symbols and turns them into bytes. Returns how many there were.
    private func readSymbols(_ selectors: [UInt8], _ codes: [Code], _ endSymbol: Int) throws -> Int {
        let blockSize = blockSize
        let block = block
        let recent = recent
        var size = 0
        var runLength = 0
        var runUnit = 1
        for selector in selectors {
            try prepare()
            let quick = quick + Int(selector) << Self.quickBits
            // The compiler can only keep a local copy in registers.
            var bits = bits
            for _ in 0..<Self.groupSize {
                if bits.count < Self.mostBits { bits.fill() }
                let entry = Int(quick[bits.peek(Self.quickBits)])
                let symbol: Int
                if entry != 0 {
                    symbol = entry >> 5
                    bits.drop(entry & 31)
                } else {
                    symbol = try Self.longSymbol(&bits, codes[Int(selector)])
                }
                if symbol < 2 {
                    // The length of a run, in a number system with the digits 1 and 2.
                    runLength += runUnit << symbol
                    runUnit <<= 1
                    if runLength > blockSize { throw Self.damage() }
                    continue
                }
                if runLength > 0 {
                    if size + runLength > blockSize { throw Self.damage() }
                    (block + size).update(repeating: UInt32(recent[0]), count: runLength)
                    size += runLength
                    runLength = 0
                    runUnit = 1
                }
                if symbol == endSymbol {
                    self.bits = bits
                    return size
                }
                if size == blockSize { throw Self.damage() }
                var place = symbol - 1
                let value = recent[place]
                while place > 0 {
                    recent[place] = recent[place - 1]
                    place -= 1
                }
                recent[0] = value
                block[size] = UInt32(value)
                size += 1
            }
            self.bits = bits
        }
        // The mark for the end of the block is missing.
        throw Self.damage()
    }

    private static func longSymbol(_ bits: inout HighBits, _ code: Code) throws -> Int {
        let start = bits.peek(mostBits)
        for length in quickBits + 1...mostBits where start < code.limits[length] {
            bits.drop(length)
            return Int(code.symbols[start >> (mostBits - length) + code.offsets[length]])
        }
        throw damage()
    }

    /// The block has the last column of all sorted rotations of the data. From there the byte behind each byte can be found.
    private func link(_ size: Int) {
        let block = block
        var starts = [Int](repeating: 0, count: 257)
        starts.withUnsafeMutableBufferPointer { starts in
            for i in 0..<size { starts[Int(block[i] & 0xFF) + 1] += 1 }
            for i in 1...256 { starts[i] += starts[i - 1] }
            for i in 0..<size {
                let value = Int(block[i] & 0xFF)
                block[starts[value]] |= UInt32(i) << 8
                starts[value] += 1
            }
        }
    }

    /// The first versions of the program turned the lowest bit of some bytes, because data with many repetitions was slow to sort. These are the distances between them.
    private static let turns: [Int] = [
        619, 720, 127, 481, 931, 816, 813, 233, 566, 247, 985, 724, 205, 454, 863, 491, 741, 242, 949, 214, 733, 859, 335, 708, 621, 574, 73, 654, 730, 472,
        419, 436, 278, 496, 867, 210, 399, 680, 480, 51, 878, 465, 811, 169, 869, 675, 611, 697, 867, 561, 862, 687, 507, 283, 482, 129, 807, 591, 733, 623,
        150, 238, 59, 379, 684, 877, 625, 169, 643, 105, 170, 607, 520, 932, 727, 476, 693, 425, 174, 647, 73, 122, 335, 530, 442, 853, 695, 249, 445, 515, 909,
        545, 703, 919, 874, 474, 882, 500, 594, 612, 641, 801, 220, 162, 819, 984, 589, 513, 495, 799, 161, 604, 958, 533, 221, 400, 386, 867, 600, 782, 382,
        596, 414, 171, 516, 375, 682, 485, 911, 276, 98, 553, 163, 354, 666, 933, 424, 341, 533, 870, 227, 730, 475, 186, 263, 647, 537, 686, 600, 224, 469, 68,
        770, 919, 190, 373, 294, 822, 808, 206, 184, 943, 795, 384, 383, 461, 404, 758, 839, 887, 715, 67, 618, 276, 204, 918, 873, 777, 604, 560, 951, 160,
        578, 722, 79, 804, 96, 409, 713, 940, 652, 934, 970, 447, 318, 353, 859, 672, 112, 785, 645, 863, 803, 350, 139, 93, 354, 99, 820, 908, 609, 772, 154,
        274, 580, 184, 79, 626, 630, 742, 653, 282, 762, 623, 680, 81, 927, 626, 789, 125, 411, 521, 938, 300, 821, 78, 343, 175, 128, 250, 170, 774, 972, 275,
        999, 639, 495, 78, 352, 126, 857, 956, 358, 619, 580, 124, 737, 594, 701, 612, 669, 112, 134, 694, 363, 992, 809, 743, 168, 974, 944, 375, 748, 52, 600,
        747, 642, 182, 862, 81, 344, 805, 988, 739, 511, 655, 814, 334, 249, 515, 897, 955, 664, 981, 649, 113, 974, 459, 893, 228, 433, 837, 553, 268, 926,
        240, 102, 654, 459, 51, 686, 754, 806, 760, 493, 403, 415, 394, 687, 700, 946, 670, 656, 610, 738, 392, 760, 799, 887, 653, 978, 321, 576, 617, 626,
        502, 894, 679, 243, 440, 680, 879, 194, 572, 640, 724, 926, 56, 204, 700, 707, 151, 457, 449, 797, 195, 791, 558, 945, 679, 297, 59, 87, 824, 713, 663,
        412, 693, 342, 606, 134, 108, 571, 364, 631, 212, 174, 643, 304, 329, 343, 97, 430, 751, 497, 314, 983, 374, 822, 928, 140, 206, 73, 263, 980, 736, 876,
        478, 430, 305, 170, 514, 364, 692, 829, 82, 855, 953, 676, 246, 369, 970, 294, 750, 807, 827, 150, 790, 288, 923, 804, 378, 215, 828, 592, 281, 565,
        555, 710, 82, 896, 831, 547, 261, 524, 462, 293, 465, 502, 56, 661, 821, 976, 991, 658, 869, 905, 758, 745, 193, 768, 550, 608, 933, 378, 286, 215, 979,
        792, 961, 61, 688, 793, 644, 986, 403, 106, 366, 905, 644, 372, 567, 466, 434, 645, 210, 389, 550, 919, 135, 780, 773, 635, 389, 707, 100, 626, 958,
        165, 504, 920, 176, 193, 713, 857, 265, 203, 50, 668, 108, 645, 990, 626, 197, 510, 357, 358, 850, 858, 364, 936, 638,
    ]

    /// CRC-32 with the highest bit first.
    private static let crcTable: [UInt32] = (0..<256).map { value in (0..<8).reduce(UInt32(value) << 24) { crc, _ in crc >> 31 == 1 ? crc << 1 ^ 0x04C1_1DB7 : crc << 1 } }

    private static func update(_ crc: UInt32, _ data: UnsafeMutableRawPointer, _ count: Int) -> UInt32 {
        let data = data.assumingMemoryBound(to: UInt8.self)
        return crcTable.withUnsafeBufferPointer { table in
            var crc = crc
            for i in 0..<count { crc = crc &<< 8 ^ table[Int(crc >> 24 ^ UInt32(data[i]))] }
            return crc
        }
    }
}

/// Reads bits from memory without looking at its end, see ``PackedBuffer``. The highest bit of a byte comes first.
private struct HighBits {
    var next: UnsafePointer<UInt8>
    private var bits: UInt64 = 0
    /// Number of bits in ``bits`` that belong to the data before ``next``.
    private(set) var count = 0

    init(_ next: UnsafePointer<UInt8>) { self.next = next }

    /// End of the bytes that were used at least in part.
    var used: UnsafePointer<UInt8> { next - count >> 3 }

    /// Has at least 56 bits after that. Reads up to eight bytes.
    @inline(__always) mutating func fill() {
        bits |= UInt64(bigEndian: UnsafeRawPointer(next).loadUnaligned(as: UInt64.self)) &>> UInt64(count)
        next += (63 - count) >> 3
        count |= 56
    }

    /// The next 1 to 32 bits as number, without taking them. There have to be that many.
    @inline(__always) func peek(_ wanted: Int) -> Int { Int(bits &>> UInt64(64 - wanted)) }

    @inline(__always) mutating func drop(_ wanted: Int) {
        bits = bits &<< UInt64(wanted)
        count -= wanted
    }

    /// Takes a number of 1 to 32 bits.
    @inline(__always) mutating func take(_ wanted: Int) -> Int {
        if count < wanted { fill() }
        let value = peek(wanted)
        drop(wanted)
        return value
    }
}
