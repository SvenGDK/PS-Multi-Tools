// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Counts how often each byte occurs in the arrays of a half. The optimal parser starts with the counts of the best quick result, and adds its own commands on the
/// way.
final class KrakenStatistics {
    static let values = 256

    /// Literals as they are.
    static let literals = 0

    /// Literals as differences to the bytes at the last distance.
    static let differences = 256
    static let commands = 512
    static let lengths = 768

    /// The bytes of the new distances.
    static let distances = 1024

    private static let size = 1280

    /// The counts of the five kinds in a row, see the constants.
    let counts = UnsafeMutablePointer<Int32>.allocate(capacity: size)

    deinit { counts.deallocate() }

    /// Counts all commands of a half and the literals behind the last one. Arrays that are too short for coding stay without counts.
    func count(_ commands: KrakenCommands, _ data: UnsafePointer<UInt8>, _ start: Int, _ end: Int) {
        counts.update(repeating: 0, count: Self.size)
        var last = KrakenLastDistances()
        let behind = add(commands, 0, data, start, 1, &last)
        addLiterals(data, behind, end, 1, last.first)

        for kind in stride(from: 0, to: Self.size, by: Self.values) {
            var sum = 0
            for i in kind..<(kind + Self.values) { sum += Int(counts[i]) }
            if sum <= KrakenCodeLengths.longestStored { (counts + kind).update(repeating: 0, count: Self.values) }
        }
    }

    /// Adds the commands from the one with the number `first` on. Returns the position behind them.
    /// - Parameters:
    ///   - start: Position of the first literal.
    ///   - weight: How much a value counts.
    ///   - last: The last distances in front of the commands. Afterwards the ones behind them.
    @discardableResult
    func add(_ commands: KrakenCommands, _ first: Int, _ data: UnsafePointer<UInt8>, _ start: Int, _ weight: Int32, _ last: inout KrakenLastDistances) -> Int {
        var position = start
        for i in first..<commands.count {
            let command = commands[i]
            let literals = KrakenCommand.literals(command)
            let length = KrakenCommand.length(command)
            let distance = KrakenCommand.distance(command)
            let slot = KrakenCommand.slot(command)
            addLiterals(data, position, position &+ literals, weight, last.first)
            counts[Self.commands &+ KrakenFormat.commandOf(literals, length, slot)] &+= weight
            addLength(literals &- KrakenFormat.manyLiterals, weight)
            addLength(length &- KrakenFormat.longMatch, weight)
            if slot == KrakenFormat.newDistance { counts[Self.distances &+ KrakenFormat.codeOf(distance)] &+= weight }
            last.use(slot, distance)
            position &+= literals &+ length
        }
        return position
    }

    @inline(__always)
    private func addLength(_ length: Int, _ weight: Int32) { if length >= 0 { counts[Self.lengths &+ min(length, KrakenFormat.longLength)] &+= weight } }

    @inline(__always)
    private func addLiterals(_ data: UnsafePointer<UInt8>, _ start: Int, _ end: Int, _ weight: Int32, _ distance: Int) {
        let differences = counts + Self.differences
        var i = start
        while i < end {
            counts[Int(data[i])] &+= weight
            differences[Int(data[i] &- data[i &- distance])] &+= weight
            i &+= 1
        }
    }

    /// Lowers all counts, so the commands that follow soon count more.
    func fade() { for i in 0..<Self.size { counts[i] = counts[i] >> 4 + 1 } }

    /// Mixes the counts with the ones of the half in front of this one, and lowers them.
    /// - Parameter sameLiterals: True when both halves store their literals the same way. Otherwise the literals are not mixed.
    func mix(_ earlier: KrakenStatistics, _ sameLiterals: Bool) {
        let first = sameLiterals ? 0 : Self.commands
        for i in 0..<first { counts[i] = counts[i] >> 4 + 1 }
        for i in first..<Self.size { counts[i] = (counts[i] + earlier.counts[i]) >> 5 + 1 }
    }
}
