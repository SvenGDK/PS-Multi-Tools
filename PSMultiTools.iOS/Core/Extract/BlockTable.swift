// Reads naps_pkg_layout.dat, the table with the place of every block of the inner image of a PS5 package.
//
// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
//
// All values are little-endian:
//   header    16 bytes  number of starts - 1 (24 bits), 2 = Kraken (2), number of keys - 1 (2),
//                       number of patterns (4), number of units of 256 KB (24);
//                       number of 64 KB blocks of the packed image (24), number of records - 2 (24)
//   blocks     8 each   one empty entry for each 64 KB block of the packed image
//   patterns   8 each   orders of bytes, see ByteOrders
//   starts     6 each   place in the image without compression (5 bytes) and a mark: 0x40 for gaps and for the end.
//                       One for every file with content and every gap, then the empty area, the tables
//                       of the file system and the end of the image. Images without data have only the last two
//   index     10 each   for 8 units: number of the first record (3 bytes) and 7 distances to it.
//                       One entry more than needed when the number of units is a multiple of 8
//   records    9 each   on the next multiple of 8
//
// A record is a block or a full position:
//   block      place in the package modulo 256 KB (18 bits), 0 (2), place in the image without compression modulo
//              256 KB (18), packed size of the first 128 KB - 1 (17), kind of both halves (3 + 3), 0 (7),
//              number of the pattern (4) or 0
//   position   end of the block in front of it modulo 256 KB (18), 1 (1), place of the next block in
//              steps of 32 KB, always even (28), key (2), the same in steps of 128 KB, always even (24)
// The packed size of a block follows from the place of the next one. The table ends with a position and one more record.
import Foundation

/// The blocks of an inner image in the order of their place in the image without compression. A block has up to 256 KB.
final class BlockTable: Sendable {
    /// Name of the table in the outer image.
    static let fileName = "naps_pkg_layout.dat"

    private static let unitSize = KrakenDecoder.blockSize
    private static let unitMask = unitSize - 1
    private static let headerSize = 16
    private static let patternSize = 8
    private static let startSize = 6
    private static let unitsPerGroup = 8
    private static let groupSize = 10
    private static let recordSize = 9
    private static let unused = 0x40
    private static let positionBit = 1 << 18

    /// The kind of a half that is a single array.
    private static let independent = 1

    /// More files or blocks than any game has. A damaged number does not take all the memory this way.
    private static let mostParts = 1 << 22

    /// A large game has about a million of them.
    private struct Block {
        /// Place in the packed image.
        var place: Int
        /// Place in the image without compression.
        var start = 0
        let record: Int
        var packedSize: Int32
        var size: Int32 = 0
        let pattern: UInt8

        var placeInUnit: Int { record >> 20 & unitMask }
        var firstPackedSize: Int { record >> 38 & 0x1FFFF + 1 }
        var firstKind: Int { record >> 55 & 7 }
        var secondKind: Int { record >> 58 & 7 }
    }

    private let blocks: [Block]

    /// Place of the tables of the file system in the image without compression.
    let tablesStart: Int

    /// Size of the image without compression.
    let imageSize: Int

    /// True for a table of LibProsperoPkg up to version 2.6.0. These tables do not tell how the halves of a block are packed, and they have no blocks for packed
    /// files over 256 KB.
    let isOld: Bool

    private init(_ blocks: [Block], _ tablesStart: Int, _ imageSize: Int, _ isOld: Bool) {
        self.blocks = blocks
        self.tablesStart = tablesStart
        self.imageSize = imageSize
        self.isOld = isOld
    }

    /// Reads a table. Tables of older versions of LibProsperoPkg are understood, too.
    static func read(_ file: RandomSource) throws -> BlockTable { try Reader(file).read() }

    var count: Int { blocks.count }

    /// Place in the packed image.
    func place(_ number: Int) -> Int { blocks[number].place }

    /// The block is stored as it is when this is its ``size(_:)``.
    func packedSize(_ number: Int) -> Int { Int(blocks[number].packedSize) }

    /// Place in the image without compression.
    func start(_ number: Int) -> Int { blocks[number].start }

    func size(_ number: Int) -> Int { Int(blocks[number].size) }

    /// Packed size of the first 128 KB.
    func firstPackedSize(_ number: Int) -> Int { blocks[number].firstPackedSize }

    /// The order of the bytes, see ``ByteOrders``.
    func pattern(_ number: Int) -> Int { Int(blocks[number].pattern) }

    /// How both halves are packed, see ``KrakenDecoder``.
    func flags(_ number: Int) -> Int { Self.flagsOf(blocks[number].firstKind) | Self.flagsOf(blocks[number].secondKind) << 4 }

    /// The first bit of a kind tells that the half starts new. The others are the ones of the decoder.
    private static func flagsOf(_ kind: Int) -> Int { kind >> 1 | (kind & 1) << 2 }

    /// Number of the block that has a byte or starts behind it, ``count`` when there is none.
    func find(_ position: Int) -> Int {
        var low = 0
        var high = blocks.count
        while low < high {
            let middle = (low + high) / 2
            if blocks[middle].start + Int(blocks[middle].size) <= position { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// True when blocks that follow each other have exactly these bytes, and nothing else.
    func hasPart(_ start: Int, _ size: Int) -> Bool {
        if size == 0 { return true }
        if start < 0 || size < 0 || size > imageSize - start { return false }
        var number = find(start)
        var position = start
        while position < start + size && number < count && blocks[number].start == position && isReadable(blocks[number]) {
            position += Int(blocks[number].size)
            number += 1
        }
        return position == start + size
    }

    /// Some old tables have the packed size of the complete block in place of the one of its first half, so the place of the second half is not known.
    private func isReadable(_ block: Block) -> Bool {
        !isOld || block.packedSize == block.size || block.size <= KrakenDecoder.halfSize || block.firstPackedSize < block.packedSize
    }

    /// The bytes of a table from the patterns on, with its starts and records.
    private struct Reader {
        private let patterns: Int
        private let records: Int
        private let startsAt: Int

        /// The records start at a multiple of 8, which the header and the empty entries do not change.
        private let recordsAt: Int

        /// Up to version 2.6.0 the library wrote six more bytes in front of the records and did not round up.
        private let oldRecordsAt: Int
        private let data: [UInt8]
        private let places: [Int]

        init(_ file: RandomSource) throws {
            if file.size < headerSize { throw damaged(t(mark("LibProsperoPkg", "it is too short"))) }
            let head = try file.readAt(0, headerSize)
            let first = head.i64le(0)
            let second = head.i64le(8)
            let starts = first & 0xFFFFFF + 1
            let units = first >> 32 & 0xFFFFFF
            patterns = first >> 28 & 15
            records = second >> 24 & 0xFFFFFF + 2

            // The empty entries in front of the patterns are not needed. All other places count from there.
            let patternsAt = headerSize + (second & 0xFFFFFF) * 8
            startsAt = patterns * patternSize
            let indexEnd = startsAt + starts * startSize + (units / unitsPerGroup + 1) * groupSize
            recordsAt = (indexEnd + 7) & ~7
            oldRecordsAt = indexEnd + startSize
            if starts < 2 || starts > mostParts || records > mostParts || patternsAt + recordsAt > file.size {
                throw damaged(t(mark("LibProsperoPkg", "its header does not fit to its size")))
            }
            data = try file.readAt(patternsAt, min(file.size - patternsAt, max(recordsAt, oldRecordsAt) + records * recordSize))
            var places: [Int] = []
            places.reserveCapacity(starts)
            for at in stride(from: startsAt, to: startsAt + starts * startSize, by: startSize) {
                let place = data.u32le(at) | data.u8(at + 4) << 32
                if let last = places.last, place < last { throw damaged(t(mark("LibProsperoPkg", "the starts of its files are not in order"))) }
                places.append(place)
            }
            self.places = places
        }

        func read() throws -> BlockTable {
            let exact = readRecords(recordsAt).flatMap(placeBlocks)
            guard let blocks = exact ?? readRecords(oldRecordsAt).flatMap(placeOldBlocks) else {
                throw damaged(t(mark("LibProsperoPkg", "its records do not fit to its files")))
            }
            for block in blocks where block.pattern != 0 && !isKnown(Int(block.pattern)) {
                throw damaged(t(mark("LibProsperoPkg", "it has blocks with the unknown pattern {0}"), Int(block.pattern)))
            }
            return BlockTable(blocks, places[places.count - 2], places[places.count - 1], exact == nil)
        }

        /// True when a pattern is in the table and is the one that is known by this number.
        private func isKnown(_ pattern: Int) -> Bool {
            if pattern > patterns || !ByteOrders.isKnown(pattern) { return false }
            let parts = ByteOrders.partsOf(pattern)
            return (0..<patternSize).allSatisfy { data.u8((pattern - 1) * patternSize + $0) == parts.at($0) ?? 0 }
        }

        /// The records of all blocks, or nil when there is no list of records at this place.
        private func readRecords(_ at: Int) -> [Block]? {
            // The list starts with the position 0 and ends with a record that has only one bit besides two places.
            if at + records * recordSize > data.count || data.i64le(at) & 0x7FFF_FFFF_FFFF != positionBit { return nil }
            if data.i64le(at + (records - 1) * recordSize) >> 18 & 3 != 2 { return nil }

            var blocks: [Block] = []
            blocks.reserveCapacity(records)
            var place = 0
            for i in 0..<records - 1 {
                let bits = data.i64le(at + i * recordSize)
                let next = data.i64le(at + (i + 1) * recordSize)
                if bits & positionBit != 0 {
                    // The position is a multiple of 64 KB. The place inside of it is in the next record.
                    place = (bits >> 19 & 0xFFF_FFFE) << 15 | next & 0xFFFF
                    continue
                }
                let difference = (next &- bits) & unitMask
                let packedSize = difference == 0 ? unitSize : difference
                blocks.append(Block(place: place, record: bits, packedSize: Int32(packedSize), pattern: UInt8(data.u8(at + i * recordSize + 8) >> 4)))
                place += packedSize
            }
            return blocks
        }

        /// Cuts every part of the image into blocks. Returns nil when the records do not fit to them.
        private func placeBlocks(_ records: [Block]) -> [Block]? {
            var blocks = records
            var number = 0
            for i in 0..<places.count - 1 {
                // Gaps have no blocks.
                if data.u8(startsAt + i * startSize + 5) == unused { continue }
                var at = places[i]
                while at < places[i + 1] {
                    if number == blocks.count { return nil }
                    let size = min(unitSize, places[i + 1] - at)
                    if blocks[number].placeInUnit != at & unitMask || blocks[number].packedSize > size { return nil }
                    blocks[number].start = at
                    blocks[number].size = Int32(size)
                    number += 1
                    at += unitSize
                }
            }
            return number == blocks.count ? blocks : nil
        }

        /// The blocks of an old table. Modules have a record for every 256 KB, all other files have only one. The blocks of larger files are only known when the
        /// next record shows that nothing in them is packed. They are left out otherwise.
        private func placeOldBlocks(_ records: [Block]) -> [Block]? {
            let tables = places[places.count - 2]
            let end = places[places.count - 1]
            let tableBlocks = (end - tables + unitSize - 1) / unitSize
            if tableBlocks <= 0 || records.count < tableBlocks { return nil }

            var blocks: [Block] = []
            var next = 0
            for i in stride(from: 0, to: places.count - 3, by: 1) {
                let at = places[i]
                let size = places[i + 1] - at
                if size == 0 {
                    // Empty files have a record here, too.
                    next += 1
                    continue
                }
                if next + 1 >= records.count { return nil }
                let record = records[next]
                let isSplit = size > unitSize && record.packedSize == unitSize && record.firstKind == independent && record.secondKind == independent
                let count = isSplit ? (size + unitSize - 1) / unitSize : 1
                if next + count >= records.count { return nil }

                if size <= unitSize {
                    var block = record
                    block.packedSize = min(record.packedSize, Int32(size))
                    block.start = at
                    block.size = Int32(size)
                    blocks.append(block)
                } else if isSplit || records[next + 1].place - record.place >= size {
                    if blocks.count + size / unitSize > mostParts { return nil }
                    for done in stride(from: 0, to: size, by: unitSize) {
                        let part = Int32(min(unitSize, size - done))
                        blocks.append(Block(place: record.place + done, start: at + done, record: 0, packedSize: part, size: part, pattern: 0))
                    }
                }
                next += count
            }

            // The tables are the last blocks. Between them and the files are only blocks of the empty area.
            for i in 0..<tableBlocks {
                var block = records[records.count - tableBlocks + i]
                block.start = tables + i * unitSize
                block.size = Int32(min(unitSize, end - block.start))
                blocks.append(block)
            }
            return blocks
        }
    }

    private static func damaged(_ reason: String) -> DamagedImageException {
        DamagedImageException(t(mark("LibProsperoPkg", "The block table ({0}) cannot be read: {1}."), fileName, reason))
    }
}
