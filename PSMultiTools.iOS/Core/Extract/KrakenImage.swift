// Files and images in a PFSC container with Kraken blocks.
//
// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation

/// The decoder and memory for one block. They are large, so all files share them. One object belongs to one thread at a time.
final class KrakenWork {
    let decoder = KrakenDecoder()
    private(set) lazy var block = Memory(KrakenDecoder.blockSize)
}

/// Reads and decompresses blocks of up to 256 KB. Several threads can use it at the same time.
final class KrakenBlocks: @unchecked Sendable {
    private let source: RandomSource
    private let works: Pool<KrakenWork>

    init(source: RandomSource, works: Pool<KrakenWork>) {
        self.source = source
        self.works = works
    }

    /// Reads one block.
    /// - Parameters:
    ///   - firstSize: Packed size of the first half.
    ///   - flags: How the halves are stored, see ``KrakenDecoder``.
    ///   - size: Size of the block. The target has this many bytes.
    ///   - pattern: The order of the bytes, see ``ByteOrders``.
    ///   - decodedSize: Size with the zeros at the end that some containers have.
    func read(
        _ place: Int, _ packedSize: Int, _ firstSize: Int, _ flags: Int, _ target: UnsafeMutableRawPointer, _ size: Int, pattern: Int = 0, decodedSize: Int? = nil
    ) throws -> KrakenResult {
        let decodedSize = decodedSize ?? size
        if !Self.isInside(packedSize) || !Self.isInside(size) || !Self.isInside(decodedSize) || decodedSize < size { return .malformed }
        if pattern == 0 && decodedSize == size && packedSize == size {
            try source.readInside(place, target, size)
            return .success
        }
        return try works.use { work in
            try source.readInside(place, work.decoder.packed.baseAddress!, packedSize)
            return decode(work, packedSize, firstSize, flags, target, size, pattern, decodedSize)
        }
    }

    /// Reads a block of an old package, which does not tell how the halves are stored.
    /// - Parameter isTable: True for a part of the file system. It never has differences in place of its literals.
    /// - Returns: Nil when the bytes do not show for certain how they are stored.
    func readOld(
        _ place: Int, _ packedSize: Int, _ firstSize: Int, _ isTable: Bool, _ target: UnsafeMutableRawPointer, _ size: Int, _ pattern: Int
    ) throws -> KrakenResult? {
        if packedSize == size { return try read(place, packedSize, firstSize, 0, target, size, pattern: pattern) }
        let hasTwo = size > KrakenDecoder.halfSize
        let end = hasTwo ? firstSize : packedSize
        if !Self.isInside(packedSize) || !Self.isInside(size) || end < 0 || end > packedSize { return .malformed }
        return try works.use { work in
            try source.readInside(place, work.decoder.packed.baseAddress!, packedSize)
            var first = work.decoder.findFlags(0, end, min(size, KrakenDecoder.halfSize), true)
            var second = hasTwo ? work.decoder.findFlags(end, packedSize, size - KrakenDecoder.halfSize, false) : 0
            if isTable && first < 0 { first = KrakenDecoder.matches }
            if isTable && second < 0 { second = KrakenDecoder.matches }
            if first < 0 || second < 0 { return nil }
            return decode(work, packedSize, end, first | second << 4, target, size, pattern, size)
        }
    }

    private static func isInside(_ size: Int) -> Bool { size >= 0 && size <= KrakenDecoder.blockSize }

    private func decode(
        _ work: KrakenWork, _ packedSize: Int, _ firstSize: Int, _ flags: Int, _ target: UnsafeMutableRawPointer, _ size: Int, _ pattern: Int, _ decodedSize: Int
    ) -> KrakenResult {
        if pattern == 0 && decodedSize == size { return work.decoder.decode(packedSize, firstSize, flags, target, size) }
        let isStored = packedSize == size && decodedSize == size
        if !isStored {
            let result = work.decoder.decode(packedSize, firstSize, flags, work.block.start, decodedSize)
            if result != .success { return result }
        }
        ByteOrders.restore(isStored ? UnsafeRawPointer(work.decoder.packed.baseAddress!) : UnsafeRawPointer(work.block.start), size, pattern, target)
        return .success
    }
}

/// Orders for the bytes of a block. Similar bytes are next to each other then, which makes the packed block smaller. The data is seen as vectors of 8 or 16 bytes
/// with a few parts. The first part of all vectors comes first, then the second part of all vectors, and so on. Every 64 KB have an order of their own, and the
/// bytes at the end that are no complete vector stay where they are.
enum ByteOrders {
    private static let unit = 0x10000

    /// The sizes of the parts for each pattern.
    private static let parts: [[Int]] = [
        [], [4, 4], [2, 2, 4], [1, 1, 6], [1, 1, 1, 1, 1, 1, 1, 1], [8, 2, 2, 4], [1, 1, 6, 2, 2, 4], [1, 1, 6, 1, 1, 6],
        [4, 4, 4, 4], [8, 8], [8, 4, 4], [2, 6], [2, 6, 2, 6],
    ]

    static func isKnown(_ pattern: Int) -> Bool { parts.indices.contains(pattern) }

    /// The sizes of the parts of a vector, nothing for the usual order.
    static func partsOf(_ pattern: Int) -> [Int] { parts[pattern] }

    /// Brings `size` bytes back into their order. Input and output are different memory.
    static func restore(_ input: UnsafeRawPointer, _ size: Int, _ pattern: Int, _ output: UnsafeMutableRawPointer) {
        let parts = parts[pattern]
        let step = parts.reduce(0, +)
        if step == 0 {
            output.copyMemory(from: input, byteCount: size)
            return
        }
        for start in stride(from: 0, to: size, by: unit) {
            let count = min(unit, size - start)
            let vectors = count / step
            var from = input + start
            var inside = 0
            for part in parts {
                copy(part, vectors, from, output + start + inside, step)
                from += part * vectors
                inside += part
            }
            let done = vectors * step
            (output + start + done).copyMemory(from: input + start + done, byteCount: count - done)
        }
    }

    /// Spreads values of one size over the vectors.
    private static func copy(_ part: Int, _ vectors: Int, _ input: UnsafeRawPointer, _ output: UnsafeMutableRawPointer, _ step: Int) {
        switch part {
        case 1: for i in 0..<vectors { (output + i * step).storeBytes(of: (input + i).load(as: UInt8.self), as: UInt8.self) }
        case 2: for i in 0..<vectors { (output + i * step).storeBytes(of: (input + i * 2).loadUnaligned(as: UInt16.self), as: UInt16.self) }
        case 4: for i in 0..<vectors { (output + i * step).storeBytes(of: (input + i * 4).loadUnaligned(as: UInt32.self), as: UInt32.self) }
        case 6:
            for i in 0..<vectors {
                (output + i * step).storeBytes(of: (input + i * 6).loadUnaligned(as: UInt32.self), as: UInt32.self)
                (output + i * step + 4).storeBytes(of: (input + i * 6 + 4).loadUnaligned(as: UInt16.self), as: UInt16.self)
            }
        default: for i in 0..<vectors { (output + i * step).storeBytes(of: (input + i * 8).loadUnaligned(as: UInt64.self), as: UInt64.self) }
        }
    }
}

/// The content of a container of version 2 or 3. Several threads can read at the same time.
final class KrakenImage: RandomSource {
    /// The parts of files that several threads read start and end inside of blocks. A place without a block takes no memory.
    private static let cachedBlocks = 64
    private static let headerSize = 0x48
    private static let entrySize = 16

    /// The header and one entry.
    static let smallest = headerSize + entrySize

    // Containers of version 2 have pieces of 128 KB, and their first block starts behind this place.
    private static let pieceSize = KrakenDecoder.halfSize
    private static let oldHeaderSize = 0x400

    private static let blockSection = 3
    private static let dataSection = 7
    private static let placeMask = 0xFFF_FFFF_FFFF

    /// The three highest bits of an entry are its flags.
    private static let oldPlaceMask = Int.max >> 2

    /// 1 TB of data. More is a sign of a damaged number.
    private static let mostBlocks = 1 << 22

    private struct Block {
        /// Place in the content. The next block or the end of the content tells the size.
        let start: Int
        let place: Int
        let packedSize: Int
        let firstSize: Int
        let flags: Int
        let pattern: Int
        /// Size with the zeros at the end that a container of version 2 can have.
        let decodedSize: Int
    }

    let size: Int
    private let source: RandomSource
    private let table: [Block]
    private let blocks: KrakenBlocks
    private let cache = BlockCache(places: KrakenImage.cachedBlocks, blockSize: KrakenDecoder.blockSize)

    private init(_ container: RandomSource, _ works: Pool<KrakenWork>, _ size: Int, _ table: [Block]) {
        self.size = size
        self.table = table
        source = container
        blocks = KrakenBlocks(source: container, works: works)
    }

    private func sizeOf(_ number: Int) -> Int { (number + 1 < table.count ? table[number + 1].start : size) - table[number].start }

    /// The number of the block with a byte. Not all blocks have the same size. Empty blocks have the same start as the next one, so it is the last one that starts
    /// at the byte or in front of it.
    private func find(_ position: Int) -> Int {
        var low = 0
        var high = table.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if table[middle].start <= position { low = middle } else { high = middle - 1 }
        }
        return low
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position < 0 { throw EOFException() }
        if position >= size { return -1 }
        let wanted = min(count, size - position)
        var done = 0
        var number = find(position)
        while done < wanted {
            let block = table[number]
            let blockSize = sizeOf(number)
            let inside = position + done - block.start
            let part = min(blockSize - inside, wanted - done)
            if blockSize > 0 {
                if part == blockSize {
                    try readBlock(number, buffer + done)
                } else if block.packedSize == blockSize && block.decodedSize == blockSize && block.pattern == 0 {
                    try source.readInside(block.place + inside, buffer + done, part)
                } else {
                    try cache.copy(number, inside, buffer + done, part) { try readBlock($0, $1) }
                }
            }
            done += part
            number += 1
        }
        return wanted
    }

    private func readBlock(_ number: Int, _ target: UnsafeMutableRawPointer) throws {
        let block = table[number]
        let result = try blocks.read(
            block.place, block.packedSize, block.firstSize, block.flags, target, sizeOf(number), pattern: block.pattern, decodedSize: block.decodedSize
        )
        if result != .success { throw DamagedImageException(t(mark("LibProsperoPkg", "Block {0} is damaged ({1})."), number, result.rawValue)) }
    }

    /// True when the first bytes are the ones of a container of version 2 or 3.
    static func isContainer(_ head: [UInt8]) -> Bool { head.count >= 6 && head.i32le(0) == ZlibImage.magic && (head.u16le(4) == 2 || head.u16le(4) == 3) }

    static func open(_ container: RandomSource, _ works: Pool<KrakenWork>) throws -> KrakenImage {
        let head = try container.readUpTo(0, oldHeaderSize)
        if container.size < smallest || !isContainer(head) {
            throw DamagedImageException(t(mark("LibProsperoPkg", "This is not a PFS compression container of version 2 or 3.")))
        }
        let size = head.i64le(0x18)
        if size < 0 { throw damagedHeader() }
        return KrakenImage(container, works, size, head.u16le(4) == 2 ? try readOldTable(container, head, size) : try readTable(container, head, size))
    }

    private static func readTable(_ container: RandomSource, _ head: [UInt8], _ size: Int) throws -> [Block] {
        var table = 0
        var tableSize = 0
        var data = -1
        let sections = try container.readUpTo(headerSize, head.u16le(6) * entrySize)
        for at in stride(from: 0, through: sections.count - entrySize, by: entrySize) {
            let place = sections.u32le(at + 2) | sections.u16le(at + 6) << 32
            switch sections.u8(at) {
            case blockSection:
                table = place
                tableSize = sections.u32le(at + 10) | sections.u16le(at + 14) << 32
            case dataSection: data = place
            default: break
            }
        }
        if data >= 0 && (data < smallest || data > container.size) { throw damagedHeader() }
        // The tables are in front of the data.
        if data < 0 || tableSize < entrySize || table > data || tableSize > data - table {
            throw DamagedImageException(t(mark("LibProsperoPkg", "The compression container has no block table.")))
        }
        if head.u32le(8) > KrakenDecoder.blockSize {
            throw DamagedImageException(t(mark("LibProsperoPkg", "The blocks of the compression container are too large.")))
        }
        let count = tableSize / entrySize - 1
        if count > mostBlocks { throw damagedHeader() }

        let entries = try container.readNumbers(table, (count + 1) * 2)
        var blocks: [Block] = []
        blocks.reserveCapacity(count)
        var end = 0
        for i in 0..<count {
            let first = entries[i * 2]
            let second = entries[i * 2 + 1]
            let place = first & placeMask
            let packedSize = entries[i * 2 + 2] & placeMask - place
            let blockSize = entries[i * 2 + 3] & placeMask - second & placeMask
            let pattern = first >> 44 & 15
            let isFine = second & placeMask == end && packedSize >= 0 && packedSize <= KrakenDecoder.blockSize && blockSize >= 0 && blockSize <= KrakenDecoder.blockSize
            if !isFine || place + packedSize > container.size - data || !ByteOrders.isKnown(pattern) { throw damagedBlock(i) }
            let firstSize = second >> 44 & 0x1FFFF + 1
            blocks.append(Block(
                start: end, place: data + place, packedSize: packedSize, firstSize: firstSize, flags: first >> 48 & 0xFF, pattern: pattern, decodedSize: blockSize
            ))
            end += blockSize
        }
        if end != size { throw DamagedImageException(t(mark("LibProsperoPkg", "The blocks of the compression container do not have all of its data."))) }
        return blocks
    }

    private static func readOldTable(_ container: RandomSource, _ head: [UInt8], _ size: Int) throws -> [Block] {
        if head.count < oldHeaderSize { throw damagedHeader() }
        let count = size == 0 ? 0 : (size - 1) / pieceSize + 1
        let table = head.i64le(0x30)
        let data = head.i64le(0x40)
        let isKnown = head.u32le(0x0C) == pieceSize && head.u32le(0x14) == count && count <= mostBlocks * 2
        if !isKnown || data < smallest || data > container.size || table < 0 || table > data || (count + 1) * 8 > data - table { throw damagedHeader() }

        let entries = try container.readNumbers(table, count + 1)
        return try (0..<(count + 1) / 2).map { i in
            let pieces = min(2, count - i * 2)
            let start = entries[i * 2] & oldPlaceMask
            let middle = entries[i * 2 + 1] & oldPlaceMask
            let end = entries[i * 2 + pieces] & oldPlaceMask
            if middle < start || end < middle || end - start > KrakenDecoder.blockSize || end > container.size { throw damagedBlock(i) }
            // A piece that is not packed has its full size.
            var flags = flagsOf(entries[i * 2]) | (middle - start == pieceSize ? KrakenDecoder.stored : 0)
            if pieces == 2 { flags |= (flagsOf(entries[i * 2 + 1]) | (end - middle == pieceSize ? KrakenDecoder.stored : 0)) << 4 }
            let place = i * KrakenDecoder.blockSize
            return Block(start: place, place: start, packedSize: end - start, firstSize: middle - start, flags: flags, pattern: 0, decodedSize: pieces * pieceSize)
        }
    }

    private static func flagsOf(_ entry: Int) -> Int { entry >> 61 & 7 }

    private static func damagedHeader() -> DamagedImageException { DamagedImageException(t(mark("LibProsperoPkg", "The header of the compression container is damaged."))) }

    private static func damagedBlock(_ number: Int) -> DamagedImageException {
        DamagedImageException(t(mark("LibProsperoPkg", "Block {0} in the table of the compression container is damaged."), number))
    }
}
