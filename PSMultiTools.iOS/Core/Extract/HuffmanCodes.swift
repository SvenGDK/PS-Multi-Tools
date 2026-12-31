// The codes in the packed blocks of PS5 packages (Kraken).
//
// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
// Its decoder is a translation of "ooz" by Powzix, https://github.com/powzix/ooz. License: GPL-3.0
import Foundation

/// The codes of an array. Its first bits tell which symbols it has and how many bits their codes have. Codes have up to 11 bits, and shorter codes have
/// smaller numbers. One object belongs to one thread at a time.
final class HuffmanCodes {
    static let mostBits = 11
    static let tableSize = 1 << mostBits
    private static let damaged = -1

    /// Short codes cannot have many symbols, so there is less space for them.
    private static let first: [Int] = [0x0, 0x0, 0x2, 0x6, 0xE, 0x1E, 0x3E, 0x7E, 0xFE, 0x1FE, 0x2FE, 0x3FE]
    private static let reversed: [UInt16] = (0..<tableSize).map { number in (0..<mostBits).reduce(0) { $0 << 1 | UInt16(number >> $1 & 1) } }

    /// The code at the start of any 11 bits: its length in the low byte and its symbol in the high one.
    let table = UnsafeMutablePointer<UInt16>.allocate(capacity: HuffmanCodes.tableSize)

    /// Place of the first byte behind the lengths of the codes.
    private(set) var end = 0

    /// The symbol of an array that has only one.
    var onlySymbol: UInt8 { symbols[0] }

    /// The symbols in the order of their codes. `first` has the place for each length.
    private let symbols = UnsafeMutablePointer<UInt8>.allocate(capacity: HuffmanCodes.symbolSpace)

    /// Place for the next symbol of each length.
    private let next = UnsafeMutablePointer<Int>.allocate(capacity: HuffmanCodes.mostBits + 1)

    /// The lengths of the codes, and behind them the sizes of the gaps between the symbols.
    private let numbers = UnsafeMutablePointer<Int>.allocate(capacity: 512)
    private let rangeStarts = UnsafeMutablePointer<Int>.allocate(capacity: 128)
    private let rangeSizes = UnsafeMutablePointer<Int>.allocate(capacity: 128)

    private static let symbolSpace = first[mostBits] + 256

    init() {
        table.initialize(repeating: 0, count: Self.tableSize)
        symbols.initialize(repeating: 0, count: Self.symbolSpace)
        next.initialize(repeating: 0, count: Self.mostBits + 1)
        numbers.initialize(repeating: 0, count: 512)
        rangeStarts.initialize(repeating: 0, count: 128)
        rangeSizes.initialize(repeating: 0, count: 128)
    }

    deinit {
        table.deallocate()
        symbols.deallocate()
        next.deallocate()
        numbers.deallocate()
        rangeStarts.deallocate()
        rangeSizes.deallocate()
    }

    /// Reads the lengths of the codes from a part of the packed bytes. Returns the number of symbols, or a negative number when they are damaged.
    func read(_ packed: UnsafePointer<UInt8>, _ from: Int, _ end: Int) -> Int {
        var bits = Bits(packed, from, end)
        bits.refill()
        for i in 0...Self.mostBits { next[i] = Self.first[i] }
        symbols[0] = 0
        let count: Int
        if bits.take(1) == 0 {
            count = bits.take(1) != 0 ? readDifferences(&bits) : readList(&bits)
        } else {
            count = bits.take(1) == 0 ? readRuns(&bits) : Self.damaged
        }
        self.end = bits.end
        return count
    }

    /// Fills ``table``. Returns false when the codes do not cover all bits.
    func fillTable() -> Bool {
        let table = table
        return Self.reversed.withUnsafeBufferPointer { reversed in
            var number = 0
            for length in 1...Self.mostBits {
                let first = Self.first[length]
                let count = next[length] - first
                let width = Self.tableSize >> length
                if number + count * width > Self.tableSize { return false }
                let step = 1 << length
                for i in first..<first + count {
                    // The streams have the first bit of a code in the lowest bit, so the places are the numbers with their bits in reverse.
                    let entry = UInt16(symbols[i]) << 8 | UInt16(length)
                    var place = Int(reversed[number])
                    while place < Self.tableSize {
                        table[place] = entry
                        place += step
                    }
                    number += width
                }
            }
            return number == Self.tableSize
        }
    }

    /// Groups of symbols, with the difference of each length to the average of the ones in front of it.
    private func readDifferences(_ bits: inout Bits) -> Int {
        var symbol = 0
        var count = 0
        var average = 32
        let extraBits = bits.take(2)
        bits.refill()
        var isInside = bits.take(1) != 0
        while true {
            if !isInside {
                if bits.zeros > 7 { return Self.damaged }
                symbol += bits.take(2 * (bits.zeros + 1)) - 1
                if symbol >= 256 { break }
            }
            isInside = false
            bits.refill()
            if bits.zeros > 7 { return Self.damaged }
            let group = bits.take(2 * (bits.zeros + 1)) - 1
            if symbol + group > 256 { return Self.damaged }
            bits.refill()
            count += group
            for _ in 0..<group {
                let zeros = bits.zeros
                if zeros > 20 >> extraBits { return Self.damaged }
                let number = bits.take(zeros + extraBits + 1) + (zeros - 1) << extraBits
                let length = Self.signed(number) + (average + 2) >> 2
                if length < 1 || length > Self.mostBits { return Self.damaged }
                average = length + (3 * average + 2) >> 2
                bits.refill()
                add(symbol, length)
                symbol += 1
            }
            if symbol == 256 { break }
        }
        return symbol == 256 && count >= 2 ? count : Self.damaged
    }

    /// Every symbol with the length of its code.
    private func readList(_ bits: inout Bits) -> Int {
        let count = bits.take(8)
        if count == 0 { return Self.damaged }
        if count == 1 {
            symbols[0] = UInt8(bits.take(8))
            return 1
        }
        let lengthBits = bits.take(3)
        if lengthBits > 4 { return Self.damaged }
        for _ in 0..<count {
            bits.refill()
            let symbol = bits.take(8)
            let length = bits.take(lengthBits) + 1
            if length > Self.mostBits { return Self.damaged }
            add(symbol, length)
        }
        return count
    }

    /// The lengths of all codes, then the gaps between the symbols. The numbers are stored as runs of zeros, and some of them have more bits behind the runs.
    private func readRuns(_ bits: inout Bits) -> Int {
        let extraBits = bits.take(2)
        let count = bits.take(8) + 1
        let gaps = readGapCount(&bits, count)
        for i in 0..<count + gaps {
            bits.refill()
            guard let run = bits.takeRun() else { return Self.damaged }
            numbers[i] = run
        }
        if extraBits > 0 {
            for i in 0..<count {
                bits.refill()
                numbers[i] = numbers[i] << extraBits | bits.take(extraBits)
            }
        }
        if bits.isOver { return Self.damaged }

        var average = 30
        for i in 0..<count {
            let difference = Self.signed(numbers[i])
            let length = difference + average >> 2 + 1
            if length < 1 || length > Self.mostBits { return Self.damaged }
            numbers[i] = length
            average += difference
        }

        let ranges = readRanges(&bits, count, gaps)
        if ranges < 1 { return Self.damaged }
        var number = 0
        for i in 0..<ranges {
            for symbol in rangeStarts[i]..<rangeStarts[i] + rangeSizes[i] {
                add(symbol, numbers[number])
                number += 1
            }
        }
        return count
    }

    /// How many numbers the gaps between the symbols have. The more gaps are possible, the more bits the number has.
    private func readGapCount(_ bits: inout Bits, _ count: Int) -> Int {
        if count == 256 { return 0 }
        let most = 2 * min(count, 257 - count)
        let size = Int.bitWidth - (most - 1).leadingZeroBitCount
        let number = bits.look(size)
        let short = 1 << size - most
        if number >> 1 < short {
            _ = bits.take(size - 1)
            return number >> 1
        }
        _ = bits.take(size)
        return number - short
    }

    /// The symbols follow each other in ranges with gaps between them. Returns the number of ranges.
    private func readRanges(_ bits: inout Bits, _ count: Int, _ gaps: Int) -> Int {
        var at = count
        var symbol = 0
        if gaps & 1 != 0 {
            bits.refill()
            let size = numbers[at]
            at += 1
            if size >= 8 { return Self.damaged }
            symbol = bits.take(size + 1) + 2 << size - 1
        }
        var used = 0
        for i in 0..<gaps / 2 {
            bits.refill()
            let size = numbers[at]
            let gapSize = numbers[at + 1]
            at += 2
            if size >= 9 || gapSize >= 8 { return Self.damaged }
            rangeStarts[i] = symbol
            rangeSizes[i] = bits.take(size) + 1 << size
            used += rangeSizes[i]
            symbol += rangeSizes[i] + bits.take(gapSize + 1) + 2 << gapSize - 1
        }
        if symbol >= 256 || used >= count || symbol + count - used > 256 { return Self.damaged }
        rangeStarts[gaps / 2] = symbol
        rangeSizes[gaps / 2] = count - used
        return gaps / 2 + 1
    }

    /// An array has at most 256 symbols, so the place is always inside of the list.
    private func add(_ symbol: Int, _ length: Int) {
        symbols[next[length]] = UInt8(truncatingIfNeeded: symbol)
        next[length] += 1
    }

    /// The lowest bit is the sign of a number.
    private static func signed(_ number: Int) -> Int { -(number & 1) ^ number >> 1 }

    /// Reads numbers from a part of the packed bytes. The highest bit of a byte comes first, and behind the last byte are zeros.
    private struct Bits {
        private let data: UnsafePointer<UInt8>
        private let bound: Int
        private var position: Int
        /// The next bits are the highest ones.
        private var bits: UInt32 = 0
        /// How many more bits have space. At least 24 of them are valid when it is not positive.
        private var missing = 24

        init(_ data: UnsafePointer<UInt8>, _ from: Int, _ end: Int) {
            self.data = data
            position = from
            bound = end
        }

        /// Place of the first byte that was not used.
        var end: Int { position - (24 - missing) >> 3 }

        var isOver: Bool { end > bound }

        /// Zeros in front of the next one.
        var zeros: Int { bits.leadingZeroBitCount }

        mutating func refill() {
            while missing > 0 {
                if position < bound { bits |= UInt32(data[position]) << UInt32(missing) }
                position += 1
                missing -= 8
            }
        }

        /// The next bits without using them.
        func look(_ count: Int) -> Int { Int((bits >> 1) >> UInt32(31 - count)) }

        /// Reads up to 24 bits after a call of `refill`.
        mutating func take(_ count: Int) -> Int {
            let result = look(count)
            bits <<= UInt32(count)
            missing += count
            return result
        }

        /// Counts the zeros up to the next one and uses them with it. Nil at the end of the data.
        mutating func takeRun() -> Int? {
            var run = 0
            while bits == 0 {
                if position >= bound { return nil }
                run += 24 - missing
                missing = 24
                refill()
            }
            let last = zeros
            _ = take(last + 1)
            return run + last
        }
    }
}
