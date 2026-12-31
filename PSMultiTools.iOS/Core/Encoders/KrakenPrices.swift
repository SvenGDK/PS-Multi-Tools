// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Estimates how many bits a literal, a distance or a command needs. The estimates come from the counts of the values so far. All prices are whole numbers in 1/32
/// bit, so every device gets the same result.
final class KrakenPrices {
    private static let values = KrakenStatistics.values
    private static let bit = 32

    // Every command and distance costs a bit more than its bits. That keeps the number of commands low.
    private static let commandExtra = 18
    private static let lengthExtra = 12
    private static let distanceExtra = 36

    /// Matches with fewer bytes than this have their prices in the table.
    static let longestInTable = 128

    /// Room behind the table, so that several prices can be read at once.
    static let edge = 8

    /// True when the literals are stored as differences.
    var differences = false

    private let literals = UnsafeMutablePointer<Int32>.allocate(capacity: values)
    private let commands = UnsafeMutablePointer<Int32>.allocate(capacity: values)
    private let lengths = UnsafeMutablePointer<Int32>.allocate(capacity: values)
    private let distances = UnsafeMutablePointer<Int32>.allocate(capacity: values)

    /// The prices of all commands with short matches. A row has the lengths from 2 on, and ``rowOf(_:_:)`` tells which one belongs to a command.
    let table = UnsafeMutablePointer<Int32>.allocate(capacity: 16 * longestInTable + edge)

    init() { table.initialize(repeating: 0, count: 16 * Self.longestInTable + Self.edge) }

    deinit { for memory in [literals, commands, lengths, distances, table] { memory.deallocate() } }

    /// Makes new prices from the counts.
    func update(_ statistics: KrakenStatistics) {
        let counts = statistics.counts
        update(literals, counts + (differences ? KrakenStatistics.differences : KrakenStatistics.literals), 0)
        update(commands, counts + KrakenStatistics.commands, Self.commandExtra)
        update(lengths, counts + KrakenStatistics.lengths, Self.lengthExtra)
        update(distances, counts + KrakenStatistics.distances, Self.distanceExtra)

        let inCommand = KrakenFormat.longMatch - 2
        for row in 0..<16 {
            let first = row & 3 | (row >> 2) << 6
            let prices = table + row * Self.longestInTable
            for length in 0..<inCommand { prices[length] = commands[first | length << 2] }
            let price = commands[first | inCommand << 2]
            for rest in 0..<(Self.longestInTable - inCommand) { prices[inCommand + rest] = price &+ lengths[rest] }
        }
    }

    /// The price of a value is the number of bits its probability asks for. All values get the same price when they are nearly equally frequent.
    private func update(_ prices: UnsafeMutablePointer<Int32>, _ counts: UnsafePointer<Int32>, _ extra: Int) {
        var total = 0
        for i in 0..<Self.values { total += Int(counts[i]) }
        total = total * 4 + Self.values

        let logs = Self.logs
        let whole = Self.logOfReciprocal(total, logs)
        var sum = 0
        for i in 0..<Self.values {
            let count = Int(counts[i]) &* 4 &+ 1
            let price = (Self.logOfReciprocal(count, logs) &- whole) &>> 8
            sum &+= price &* count
            prices[i] = Int32(truncatingIfNeeded: price &+ extra)
        }
        if sum > (8 * Self.bit - 1) * total { prices.update(repeating: Int32(8 * Self.bit + extra), count: Self.values) }
    }

    /// The price of the literal at `position`.
    @inline(__always) func ofLiteral(_ data: UnsafePointer<UInt8>, _ position: Int, _ distance: Int) -> Int {
        Int(literals[Int(differences ? data[position] &- data[position &- distance] : data[position])])
    }

    /// The price of several literals.
    @inline(__always) func ofLiterals(_ data: UnsafePointer<UInt8>, _ start: Int, _ count: Int, _ distance: Int) -> Int {
        var sum = 0
        var i = start
        while i < start &+ count {
            sum &+= ofLiteral(data, i, distance)
            i &+= 1
        }
        return sum
    }

    /// What the number of literals in front of a match costs besides the command.
    @inline(__always) func ofLiteralCount(_ count: Int) -> Int { count < KrakenFormat.manyLiterals ? 0 : ofLength(count &- KrakenFormat.manyLiterals) }

    /// The price of a new distance.
    @inline(__always) func ofDistance(_ distance: Int) -> Int {
        let code = KrakenFormat.codeOf(distance)
        return Int(distances[code]) &+ KrakenFormat.lowBitsOf(code) &* Self.bit
    }

    /// The price of a command. A new distance is not part of it.
    @inline(__always) func ofCommand(_ literals: Int, _ length: Int, _ slot: Int) -> Int {
        let price = Int(commands[KrakenFormat.commandOf(literals, length, slot)])
        return length < KrakenFormat.longMatch ? price : price &+ ofLength(length &- KrakenFormat.longMatch)
    }

    @inline(__always) private func ofLength(_ value: Int) -> Int {
        if value < KrakenFormat.longLength { return Int(lengths[value]) }
        let bits = 2 &* (63 &- ((value &- KrakenFormat.longLength) &>> 6 &+ 1).leadingZeroBitCount) &+ 7
        return Int(lengths[KrakenFormat.longLength]) &+ bits &* Self.bit
    }

    /// The place in the table of the first price for commands with this number of literals and this slot. It belongs to a match of 2 bytes.
    @inline(__always) static func rowOf(_ literals: Int, _ slot: Int) -> Int { (slot &<< 2 | min(literals, KrakenFormat.manyLiterals)) &* longestInTable }

    /// The binary logarithm of 2^32 / `value` in steps of 1/8192.
    @inline(__always) private static func logOfReciprocal(_ value: Int, _ logs: UnsafePointer<Int32>) -> Int {
        let value = UInt32(truncatingIfNeeded: value)
        let zeros = value.leadingZeroBitCount
        let fraction = (value &<< UInt32(truncatingIfNeeded: zeros)) &<< 1
        let i = Int(fraction &>> 26)
        let part = Int(fraction &>> 10 & 0xFFFF)
        let low = Int(logs[i])
        return (zeros &+ 1) &<< 13 &- low &- ((Int(logs[i &+ 1]) &- low) &* part &+ 0x8000) &>> 16
    }

    /// The binary logarithms of 1, 1 1/64, 1 2/64 ... 2 in steps of 1/8192.
    private static let logs = permanentTable([
        0x0000, 0x00B7, 0x016C, 0x021D, 0x02CC, 0x0379, 0x0423, 0x04CB, 0x0570, 0x0613, 0x06B4, 0x0752, 0x07EF, 0x088A, 0x0922, 0x09B9,
        0x0A4D, 0x0AE0, 0x0B71, 0x0C00, 0x0C8E, 0x0D1A, 0x0DA4, 0x0E2D, 0x0EB4, 0x0F39, 0x0FBD, 0x1040, 0x10C1, 0x1141, 0x11BF, 0x123C,
        0x12B8, 0x1332, 0x13AC, 0x1424, 0x149A, 0x1510, 0x1585, 0x15F8, 0x166A, 0x16DB, 0x174B, 0x17BA, 0x1828, 0x1895, 0x1901, 0x196C,
        0x19D6, 0x1A3F, 0x1AA7, 0x1B0E, 0x1B75, 0x1BDA, 0x1C3F, 0x1CA2, 0x1D05, 0x1D67, 0x1DC9, 0x1E29, 0x1E89, 0x1EE8, 0x1F46, 0x1FA3,
        0x2000,
    ] as [Int32]).baseAddress!
}
