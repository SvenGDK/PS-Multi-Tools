// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Numbers of a packed half with matches. A half has up to 128 KB, and this is how it looks when it is packed:
///
///     8 bytes      the first bytes as they are, only in the first half of a block
///     1-2 bytes    0x80 and the size of the last part. Sizes above 31 need a second byte.
///     array        literals: the bytes, or their differences to the bytes at the last distance
///     array        commands
///     array        distances, only the new ones
///     array        lengths that do not fit into a command
///     bits         the low bits of the distances
///     bits         lengths that do not fit into a byte of the array
///
/// An array is stored (3 bytes for the size, then the bytes) or coded, see ``KrakenCodeLengths``. Both bit parts are read from both ends: entries with an even
/// number from the front, the others from the back.
///
/// A command is one byte: 2 bits for the number of literals (3: the lengths have the rest), 4 bits for the length of the match less 2 (15: the lengths have the
/// rest) and 2 bits for the slot of the distance.
enum KrakenFormat {
    static let blockSize = 0x40000

    /// Size of the first half of a block. Smaller blocks have only one.
    static let halfSize = 0x20000

    /// The first half of a block starts with this many bytes as they are.
    static let bytesInFront = 8

    /// No match reaches the last bytes of a half.
    static let literalsAtEnd = 8

    /// No match starts in the last bytes of a half.
    static let noStartAtEnd = 16

    /// A command has room for fewer literals than this. The lengths take the rest.
    static let manyLiterals = 3

    /// A command has room for shorter matches than this. The lengths take the rest.
    static let longMatch = 17

    /// The largest value in the array of lengths. It stands for a value in the last part.
    static let longLength = 255

    /// The smallest distance the format can store. All last distances have it at the start of a half.
    static let smallestDistance = 8

    /// The slot of a distance that the command brings along. The other slots are the last three distances.
    static let newDistance = 3

    /// The byte of a command.
    @inline(__always) static func commandOf(_ literals: Int, _ length: Int, _ slot: Int) -> Int {
        min(literals, manyLiterals) | (min(length, longMatch) &- 2) &<< 2 | slot &<< 6
    }

    /// The byte of a distance. It has the number of low bits less 4 in its upper half.
    @inline(__always) static func codeOf(_ distance: Int) -> Int {
        let value = distance &+ 248
        return (55 &- value.leadingZeroBitCount) &<< 4 | value & 15
    }

    /// Number of low bits that belong to a byte of ``codeOf``.
    @inline(__always) static func lowBitsOf(_ code: Int) -> Int { code &>> 4 &+ 4 }

    @inline(__always) static func lowPartOf(_ distance: Int, _ lowBits: Int) -> Int { (distance &+ 248) &>> 4 & (1 &<< lowBits &- 1) }
}

/// Some literals and the match behind them in one number, because an object for each of them would need too much memory. A command starts where the one before it
/// ends.
enum KrakenCommand {
    private static let bits = 18
    private static let mask = 0x3FFFF

    /// One more byte for the match of a command.
    static let longer = 0x40000

    /// The bits of a command. The ones above them are free.
    static let allBits = 0xFF_FFFF_FFFF_FFFF

    @inline(__always) static func of(_ literals: Int, _ length: Int, _ distance: Int, _ slot: Int) -> Int {
        literals | length &<< bits | distance &<< (2 * bits) | slot &<< (3 * bits)
    }

    @inline(__always) static func literals(_ command: Int) -> Int { command & mask }

    @inline(__always) static func length(_ command: Int) -> Int { command &>> bits & mask }

    @inline(__always) static func distance(_ command: Int) -> Int { command &>> (2 * bits) & mask }

    @inline(__always) static func slot(_ command: Int) -> Int { command &>> (3 * bits) & 3 }
}

/// The commands of a half in their order.
final class KrakenCommands {
    /// A match has at least two bytes, so there are never more commands than this.
    private static let most = KrakenFormat.halfSize / 2

    private let values = UnsafeMutablePointer<Int>.allocate(capacity: most)

    private(set) var count = 0

    deinit { values.deallocate() }

    @inline(__always) subscript(index: Int) -> Int { values[index] }

    @inline(__always) func add(_ command: Int) {
        precondition(count < Self.most)
        values[count] = command
        count &+= 1
    }

    func clear() { count = 0 }

    /// Turns the order of the commands behind the first `start` ones around.
    func reverse(_ start: Int) {
        var part = UnsafeMutableBufferPointer(start: values + start, count: count - start)
        part.reverse()
    }
}

/// The last three distances, the newest one first.
struct KrakenLastDistances {
    private(set) var first = KrakenFormat.smallestDistance
    private(set) var second = KrakenFormat.smallestDistance
    private(set) var third = KrakenFormat.smallestDistance

    /// Puts the distance of a command to the front.
    @inline(__always) mutating func use(_ slot: Int, _ distance: Int) {
        if slot == 0 { return }
        if slot != 1 { third = second }
        second = first
        first = distance
    }
}
