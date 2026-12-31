// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// The commands of a half and how their arrays are stored.
struct KrakenHalf {
    let commands: KrakenCommands

    /// True when the literals are stored as differences.
    let differences: Bool

    // The codes of the four arrays, nil for stored ones.
    let literalCode: KrakenArrayCode?
    let commandCode: KrakenArrayCode?
    let distanceCode: KrakenArrayCode?
    let lengthCode: KrakenArrayCode?

    let size: Int

    /// The size and the price of the time that decoding takes. The lowest score is the best.
    let score: Float
}

/// Turns the commands of a half into bytes. Most results are only compared, so their size is calculated first and only the best one is written.
final class KrakenHalfWriter {
    private typealias Bytes = UnsafeMutablePointer<UInt8>

    /// Literals are copied in groups of 16 bytes, so there is some room behind the last one.
    private static let edge = 16

    private let block: KrakenBlock
    private let codeLengths = KrakenCodeLengths()
    private let counts = KrakenCounts()
    private let differenceCounts = KrakenCounts()

    // The arrays of the commands that were collected last.
    private let literals = Bytes.allocate(capacity: KrakenFormat.halfSize + edge)
    private let differences = Bytes.allocate(capacity: KrakenFormat.halfSize + edge)
    private let commandBytes = Bytes.allocate(capacity: KrakenFormat.halfSize / 2)
    private let distanceBytes = Bytes.allocate(capacity: KrakenFormat.halfSize / 2)
    private let lengthBytes = Bytes.allocate(capacity: KrakenFormat.halfSize / 2)
    private var literalCount = 0
    private var distanceCount = 0
    private var lengthCount = 0

    // The bits behind the arrays.
    private var distanceBits = KrakenTwoWayBits()
    private var lengthBits = KrakenTwoWayBits()

    private var start = 0
    private var end = 0

    /// The first literal. The bytes in front of it are stored as they are.
    private(set) var firstLiteral = 0

    init(_ block: KrakenBlock) { self.block = block }

    deinit { for memory in [literals, differences, commandBytes, distanceBytes, lengthBytes] { memory.deallocate() } }

    /// Size of the half.
    var length: Int { end - start }

    func select(_ start: Int, _ end: Int) {
        self.start = start
        self.end = end
        firstLiteral = start == 0 ? KrakenFormat.bytesInFront : start
    }

    /// Finds the best way to store the arrays of the commands.
    /// - Parameter quick: See ``KrakenCodeLengths/createCode(_:_:)``.
    func compare(_ commands: KrakenCommands, _ quick: Bool) -> KrakenHalf {
        collect(commands)
        let (areDifferences, literalCode) = chooseLiterals(quick)
        let commandCode = findCode(commandBytes, commands.count, quick)
        let distanceCode = findCode(distanceBytes, distanceCount, quick)
        let lengthCode = findCode(lengthBytes, lengthCount, quick)
        let size = firstLiteral - start + sizeOfHeader + distanceBits.size + lengthBits.size + Self.sizeOf(literalCount, literalCode) +
            Self.sizeOf(commands.count, commandCode) + Self.sizeOf(distanceCount, distanceCode) + Self.sizeOf(lengthCount, lengthCode)

        // Only the time for the literals counts.
        var time = literalCode?.time ?? KrakenArrayCode.timeOfCopy(literalCount)
        if areDifferences { time += Float(literalCount) / 64 }
        let score = Float(size) + KrakenArrayCode.priceOfTime * max(time, 0.125 * Float(length) + 90)
        return KrakenHalf(commands: commands, differences: areDifferences, literalCode: literalCode, commandCode: commandCode, distanceCode: distanceCode,
                          lengthCode: lengthCode, size: size, score: score)
    }

    /// Size of the bytes that tell how large the last part is.
    private var sizeOfHeader: Int { lengthBits.size > 31 ? 2 : 1 }

    private static func sizeOf(_ count: Int, _ code: KrakenArrayCode?) -> Int { code?.size ?? count + KrakenCodeLengths.storedHeader }

    /// Finds the code for an array. Nil when the array is better stored.
    private func findCode(_ array: UnsafePointer<UInt8>, _ size: Int, _ quick: Bool) -> KrakenArrayCode? {
        if size <= KrakenCodeLengths.longestStored { return nil }
        counts.count(array, size)
        let code = codeLengths.createCode(counts, quick)
        return code.isWorthwhile(Float.greatestFiniteMagnitude) ? code : nil
    }

    /// Decides whether the literals are stored as they are or as differences. Differences are only used when their array is coded.
    private func chooseLiterals(_ quick: Bool) -> (Bool, KrakenArrayCode?) {
        let count = literalCount
        if count <= KrakenCodeLengths.longestStoredLiterals { return (false, nil) }

        // An array that takes longer than this is stored.
        let longestTime = 0.57 * Float(length) - 15

        // Decoding differences needs a little more time.
        let extra = KrakenArrayCode.priceOfTime * Float(count) / 64
        let most = Float(count + KrakenCodeLengths.storedHeader)

        counts.count(literals, count)
        differenceCounts.count(differences, count)
        let code: KrakenArrayCode
        if quick {
            let size = Float(counts.estimateBits()) * 0.125
            let differenceSize = Float(differenceCounts.estimateBits()) * 0.125
            if differenceSize + extra < size {
                let other = codeLengths.createCode(differenceCounts, true)
                if other.isWorthwhile(longestTime) && other.score + (extra - 5) <= most { return (true, other) }
            }
            code = codeLengths.createCode(counts, true)
        } else {
            code = codeLengths.createCode(counts, false)
            let other = codeLengths.createCode(differenceCounts, false)
            let score = other.score + (extra - 5)
            if other.isWorthwhile(longestTime) && score <= most && (code.time > longestTime || code.estimate >= score) { return (true, other) }
        }
        return (false, code.isWorthwhile(longestTime) ? code : nil)
    }

    /// Writes the packed half and returns the end of it in `target`.
    /// - Parameter streamSizes: Gets the places of the stream sizes in `target`.
    func write(_ half: KrakenHalf, _ target: UnsafeMutablePointer<UInt8>, _ targetStart: Int, _ streamSizes: inout [Int]) -> Int {
        collect(half.commands)
        (target + targetStart).update(from: block.data + start, count: firstLiteral - start)
        var at = targetStart + firstLiteral - start

        let more = lengthBits.size
        if sizeOfHeader == 1 {
            target[at] = UInt8(0x80 | more)
        } else {
            target[at] = UInt8(0xA0 | more & 31)
            at += 1
            target[at] = UInt8(more >> 5 - 1)
        }
        at += 1

        at = Self.writeArray(half.differences ? differences : literals, literalCount, half.literalCode, target, at, &streamSizes)
        at = Self.writeArray(commandBytes, half.commands.count, half.commandCode, target, at, &streamSizes)
        at = Self.writeArray(distanceBytes, distanceCount, half.distanceCode, target, at, &streamSizes)
        at = Self.writeArray(lengthBytes, lengthCount, half.lengthCode, target, at, &streamSizes)

        var distanceWriter = KrakenTwoWayWriter(target + at, distanceBits.size)
        at += distanceBits.size
        var lengthWriter = KrakenTwoWayWriter(target + at, more)
        for i in 0..<half.commands.count {
            let command = half.commands[i]
            Self.writeLength(KrakenCommand.literals(command) - KrakenFormat.manyLiterals, &lengthWriter)
            if KrakenCommand.slot(command) == KrakenFormat.newDistance {
                let distance = KrakenCommand.distance(command)
                let lowBits = KrakenFormat.lowBitsOf(KrakenFormat.codeOf(distance))
                distanceWriter.write(KrakenFormat.lowPartOf(distance, lowBits), lowBits)
            }
            Self.writeLength(KrakenCommand.length(command) - KrakenFormat.longMatch, &lengthWriter)
        }
        distanceWriter.finish()
        lengthWriter.finish()
        return at + more
    }

    /// A length that does not fit into a byte of its array has this many more bits.
    private static func bitsOfLength(_ length: Int) -> Int { KrakenBitWriter.bitsOfNumber(length - KrakenFormat.longLength + 64, 7) }

    private static func writeLength(_ length: Int, _ writer: inout KrakenTwoWayWriter) {
        if length >= KrakenFormat.longLength { writer.write(length - KrakenFormat.longLength + 64, bitsOfLength(length)) }
    }

    private static func writeArray(
        _ array: UnsafePointer<UInt8>, _ size: Int, _ code: KrakenArrayCode?, _ target: UnsafeMutablePointer<UInt8>, _ start: Int, _ streamSizes: inout [Int]
    ) -> Int {
        if let code {
            if code.streamSizeAt > 0 { streamSizes.append(start + code.streamSizeAt) }
            code.write(array, target + start)
            return start + code.size
        }
        target[start] = UInt8(truncatingIfNeeded: size >> 16)
        target[start + 1] = UInt8(truncatingIfNeeded: size >> 8)
        target[start + 2] = UInt8(truncatingIfNeeded: size)
        (target + start + KrakenCodeLengths.storedHeader).update(from: array, count: size)
        return start + KrakenCodeLengths.storedHeader + size
    }

    /// Makes the arrays of the commands.
    private func collect(_ commands: KrakenCommands) {
        literalCount = 0
        distanceCount = 0
        lengthCount = 0
        distanceBits = KrakenTwoWayBits()
        lengthBits = KrakenTwoWayBits()

        var at = firstLiteral
        var distance = KrakenFormat.smallestDistance
        for i in 0..<commands.count {
            let command = commands[i]
            let count = KrakenCommand.literals(command)
            let length = KrakenCommand.length(command)
            let slot = KrakenCommand.slot(command)
            addLiterals(at, count, distance)
            commandBytes[i] = UInt8(truncatingIfNeeded: KrakenFormat.commandOf(count, length, slot))
            addLength(count &- KrakenFormat.manyLiterals)
            distance = KrakenCommand.distance(command)
            if slot == KrakenFormat.newDistance {
                let code = KrakenFormat.codeOf(distance)
                distanceBytes[distanceCount] = UInt8(truncatingIfNeeded: code)
                distanceCount &+= 1
                distanceBits.add(KrakenFormat.lowBitsOf(code))
            }
            addLength(length &- KrakenFormat.longMatch)
            at &+= count &+ length
        }
        addLiterals(at, end - at, distance)
    }

    @inline(__always)
    private func addLiterals(_ start: Int, _ count: Int, _ distance: Int) {
        let data = UnsafeRawPointer(block.data + start)
        let literals = UnsafeMutableRawPointer(literals + literalCount)
        let differences = UnsafeMutableRawPointer(differences + literalCount)
        var i = 0
        while i < count {
            let bytes = data.loadUnaligned(fromByteOffset: i, as: SIMD16<UInt8>.self)
            literals.storeBytes(of: bytes, toByteOffset: i, as: SIMD16<UInt8>.self)
            differences.storeBytes(of: bytes &- data.loadUnaligned(fromByteOffset: i &- distance, as: SIMD16<UInt8>.self), toByteOffset: i, as: SIMD16<UInt8>.self)
            i &+= 16
        }
        literalCount &+= count
    }

    @inline(__always)
    private func addLength(_ length: Int) {
        if length < 0 { return }
        lengthBytes[lengthCount] = UInt8(truncatingIfNeeded: min(length, KrakenFormat.longLength))
        lengthCount &+= 1
        if length >= KrakenFormat.longLength { lengthBits.add(Self.bitsOfLength(length)) }
    }
}
