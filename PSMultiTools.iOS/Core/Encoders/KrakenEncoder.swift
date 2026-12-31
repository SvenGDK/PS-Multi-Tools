// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Packs a block of at most 256 KB. Each half of 128 KB is stored in the best one of three ways: as literals and matches, as a single coded array, or as it is. The
/// encoder makes the same decisions as the publishing tools at their highest level, so the packed bytes are the same.
///
/// One object belongs to one thread at a time. Its memory is used for every block again. It is 10 MB for most data, and up to 25 MB.
final class KrakenEncoder {
    /// Halves with at most this many bytes have no matches.
    private static let longestWithoutMatches = 128

    /// Shorter halves are stored when the block has several byte values.
    private static let shortestPacked = 32

    /// The shortest new matches of the quick results.
    private static let shortestMatches = [4, 3, 8]

    private let packed: UnsafeMutablePointer<UInt8>
    private let block = KrakenBlock()

    /// The block. The caller fills it before ``encode``. It has room for ``KrakenFormat/blockSize`` bytes.
    var data: UnsafeMutablePointer<UInt8> { block.data }

    /// Packed size of the block.
    private(set) var size = 0

    /// Packed size of the first half.
    private(set) var firstSize = 0

    /// How the halves are stored: four bits for each one, see the constants of ``KrakenDecoder``.
    private(set) var flags = 0

    /// Places in the packed block where a coded array has the size of its first stream. The size has two bytes.
    private(set) var streamSizes: [Int] = []

    private let writer: KrakenHalfWriter
    private var greedyParser: KrakenGreedyParser
    private let optimalParser: KrakenOptimalParser
    private let codeLengths = KrakenCodeLengths()
    private let counts = KrakenCounts()
    private var commands = KrakenCommands()
    private var bestCommands = KrakenCommands()
    private let optimalCommands = KrakenCommands()
    private let statistics = KrakenStatistics()

    // The commands of the first half are part of the statistics for the second one. This is only the case when the optimal parser found them.
    private let earlier = KrakenStatistics()
    private var hasEarlier = false
    private var earlierDifferences = false

    /// - Parameter packed: Gets the packed blocks. It has room for ``KrakenFormat/blockSize`` bytes and lives longer than the encoder.
    init(packed: UnsafeMutableBufferPointer<UInt8>) {
        precondition(packed.count >= KrakenFormat.blockSize)
        self.packed = packed.baseAddress!
        writer = KrakenHalfWriter(block)
        greedyParser = KrakenGreedyParser(block)
        optimalParser = KrakenOptimalParser(block)
    }

    /// Packs the first `count` bytes of ``data``. A half is stored when packing does not make it smaller. The caller decides whether the whole block is worth it.
    func encode(_ count: Int) {
        precondition(count > 0 && count <= KrakenFormat.blockSize)
        streamSizes.removeAll(keepingCapacity: true)
        hasEarlier = false
        // A block with one byte value only has nothing to compare, and it also has codes for short halves.
        let hasOneValue = isOneValue(0, count)
        if !hasOneValue { block.findMatches(count) }
        let shortest = hasOneValue ? KrakenArrayCode.smallestSize + 1 : Self.shortestPacked

        flags = encodeHalf(0, min(count, KrakenFormat.halfSize), 0, shortest)
        firstSize = size
        if count > KrakenFormat.halfSize { flags |= encodeHalf(KrakenFormat.halfSize, count, firstSize, shortest) << 4 }
    }

    private func isOneValue(_ start: Int, _ end: Int) -> Bool {
        let value = data[start]
        for i in (start + 1)..<end where data[i] != value { return false }
        return true
    }

    /// Packs one half of the block to the place `target`, and sets ``size`` to the end of it. Returns how the half is stored.
    /// - Parameter shortest: Halves with fewer bytes than this are always stored.
    private func encodeHalf(_ start: Int, _ end: Int, _ target: Int, _ shortest: Int) -> Int {
        let length = end - start
        if length < shortest { return store(start, end, target) }
        if isOneValue(start, end) {
            let code = KrakenArrayCode(count: length, onlyValue: Int(data[start]))
            code.write(data + start, packed + target)
            size = target + code.size
            return KrakenDecoder.startsNew
        }

        counts.count(data + start, length)
        let code = codeLengths.createCode(counts, false)
        let array = code.isWorthwhile(0.57 * Float(length) - 50) ? code : nil
        if length > Self.longestWithoutMatches {
            writer.select(start, end)
            if let half = findCommands(end), half.size < length,
               half.score < Float(length) + KrakenArrayCode.priceOfTime * KrakenArrayCode.timeOfCopy(length),
               half.score + 3.6 < array?.estimate ?? .infinity {
                size = writer.write(half, packed, target, &streamSizes)
                // The matches of a second half go back into the first one.
                return KrakenDecoder.matches | (start == 0 ? KrakenDecoder.startsNew : 0) | (half.differences ? KrakenDecoder.deltaLiterals : 0)
            }
        }

        guard let array else { return store(start, end, target) }
        array.write(data + start, packed + target)
        streamSizes.append(target + array.streamSizeAt)
        size = target + array.size
        return KrakenDecoder.startsNew
    }

    private func store(_ start: Int, _ end: Int, _ target: Int) -> Int {
        (packed + target).update(from: data + start, count: end - start)
        size = target + end - start
        return KrakenDecoder.startsNew | KrakenDecoder.stored
    }

    /// Finds the best literals and matches for a half. Nil when the first try is not smaller than the half.
    private func findCommands(_ end: Int) -> KrakenHalf? {
        let useEarlier = hasEarlier
        hasEarlier = false

        let start = writer.firstLiteral
        var quick: KrakenHalf?
        for shortest in Self.shortestMatches {
            greedyParser.parse(start, end, shortest, commands)
            let half = writer.compare(commands, true)
            if let quick {
                if half.score >= quick.score { continue }
            } else if half.size >= writer.length {
                return nil
            }
            // The commands of the best result stay as they are, so the next ones get the other list.
            quick = half
            commands = bestCommands
            bestCommands = half.commands
        }
        guard let best = quick else { return nil }

        statistics.count(best.commands, data, start, end)
        if useEarlier { statistics.mix(earlier, best.differences == earlierDifferences) } else { statistics.fade() }

        optimalParser.parse(start, end, statistics, best.differences, optimalCommands)
        if optimalCommands.count == 0 { return best }
        let optimal = writer.compare(optimalCommands, false)
        if optimal.score >= best.score { return best }
        earlier.count(optimalCommands, data, start, end)
        hasEarlier = true
        earlierDifferences = optimal.differences
        return optimal
    }
}
