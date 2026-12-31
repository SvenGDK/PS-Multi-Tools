// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Makes the files naps_meta_*.dat of the installation data. All numbers are little-endian.
///
/// naps_meta_300.dat, 301, 302 and 308 have the same content: a row of 24 bytes for the files and one for the tables of the inner image. Images without data
/// have only the second one.
///
///     0x00  mark: 0 for the files, 1001 for everything that belongs to the tables (8)
///     0x08  place in the packed image (8)
///     0x10  size in the packed image, rounded up to 64 KB (8)
///
/// naps_meta_18.dat describes every file and every block of the inner image. The complete file is one unit of AES-128-XTS with a fixed key. It is a list of
/// records with a header of 16 bytes: name (4 letters, stored backwards), version (1 byte), three zero bytes, size of the content (8 bytes).
///
///     phdr 1   1, 0x30, number of packed blocks of 64 KB, 256 KB, 1, 64 KB
///     file 2   for each file: size (8), number of its first block, count of blocks, mark, 1 for modules
///     ibcl 1   for each block one byte: 1 for modules, 0xF for everything else. Behind the first 2,048 blocks it also depends on the blocks 2,048 places in
///              front of it
///     i2ob 1   for each block: place (8), packed size, size, packed sizes of both halves, number of the packed block of 64 KB, 0, 1, how both halves are stored
///     i2op 1   for each block: place (8), number of the packed block of 64 KB (8)
///     ihsh 1   for each block: checksum (8), SHA3-256 of the plain data (32), mark (8)
///     rhsh 1   for each block: checksum of its first 64 KB (8)
///     fstr 1   the paths of all files, each with a zero at its end
///     twek 1   0, number of packed blocks of 64 KB, 0, 0, 0
///     obdg 1   for each packed block of 64 KB: SHA3-256
///     pgpl, pgil, pgpi, pgpu 1   the content of naps_meta_300.dat
///     zero 1   zeros up to a multiple of 16, only when they are needed
struct NapsData {
    /// Marks everything that belongs to the tables of the inner image.
    private static let tablesMark = 1001

    /// The name of these tables in the list of files.
    private static let tablesName = "*PFSmetadata"

    // The classes of blocks: modules and everything else.
    private static let moduleClass: UInt8 = 0x01
    private static let otherClass: UInt8 = 0x0F

    /// The publishing tools keep the classes of so many blocks and do not clear them for the next ones.
    private static let classPlaces = 2048

    // Sizes of the rows.
    private static let areaSize = 24
    private static let fileSize = 24
    private static let placeSize = 40
    private static let positionSize = 16
    private static let digestSize = 48
    private static let checksumSize = 8

    private static let rowsAtOnce = 1024

    let layout: ImageLayout
    let image: ImageResult

    /// The content of naps_meta_300.dat, 301, 302 and 308.
    func createSizes() -> [UInt8] {
        let tablesSize = layout.blocks[layout.firstTable...].reduce(0) { $0 + $1.packedSize }
        var sizes = bytes(2 * Self.areaSize)
        sizes.putI64le(0x10, image.tablesOffset)
        sizes.putI64le(Self.areaSize, Self.tablesMark)
        sizes.putI64le(Self.areaSize + 0x08, image.tablesOffset)
        sizes.putI64le(Self.areaSize + 0x10, (tablesSize + FileSystem.blockSize - 1) / FileSystem.blockSize * FileSystem.blockSize)
        return image.tablesOffset > 0 ? sizes : sizes.part(Self.areaSize, Self.areaSize)
    }

    /// Writes naps_meta_18.dat. For a large package it has many megabytes, so it is never in memory.
    /// - Parameter sizes: Result of ``createSizes()``.
    func writeRecords(_ target: ByteOutput, _ sizes: [UInt8]) throws {
        let output = EncryptedOutput(target)
        try output.record("phdr", 1, numbers(1, 0x30, image.packedBlocks, ImageLayout.unitSize, 1, FileSystem.blockSize))
        try writeFiles(output)
        try writeBlocks(output)
        try output.record("fstr", 1, layout.data.reduce(Self.tablesName.utf8.count + 1) { $0 + $1.path.utf8.count + 1 })
        for file in layout.data { try output.write(FileSystem.bytesOf(file.path) + [0]) }
        try output.write(FileSystem.bytesOf(Self.tablesName) + [0])
        try output.record("twek", 1, numbers(0, image.packedBlocks, 0, 0, 0))
        try output.record("obdg", 1, image.packedBlocks * Sha3.size)
        try rows(output, Sha3.size, image.packedBlocks) { i, data, at in image.digests.copyTo(i, &data, at) }
        for name in ["pgpl", "pgil", "pgpi", "pgpu"] { try output.record(name, 1, sizes) }
        let rest = output.size % 16
        if rest > 0 { try output.record("zero", 1, bytes(16 - rest)) }
        try output.finish()
    }

    private func writeFiles(_ output: EncryptedOutput) throws {
        try output.record("file", 2, (layout.data.count + 1) * Self.fileSize)
        var first = 0
        // The tables are the last row.
        try rows(output, Self.fileSize, layout.data.count + 1) { i, data, at in
            let file = layout.data.at(i)
            let count = file.map { ($0.size + ImageLayout.unitSize - 1) / ImageLayout.unitSize } ?? layout.blocks.count - layout.firstTable
            data.putI64le(at, file?.size ?? layout.tables.size)
            data.putI32le(at + 0x08, file == nil ? layout.firstTable : first)
            data.putI32le(at + 0x0C, count)
            data.putI32le(at + 0x10, file == nil ? Self.tablesMark : 0)
            data.putI32le(at + 0x14, file?.isModule == true ? 1 : 0)
            first += count
        }
    }

    private func writeBlocks(_ output: EncryptedOutput) throws {
        let blocks = layout.blocks
        // Behind the first 2,048 blocks a module only counts as one when all blocks at the same place in front of it were modules.
        var classes = [UInt8](repeating: Self.otherClass, count: blocks.count)
        for (i, block) in blocks.enumerated() where block.isModule && (i < Self.classPlaces || classes[i - Self.classPlaces] == Self.moduleClass) {
            classes[i] = Self.moduleClass
        }
        try output.record("ibcl", 1, classes)

        try output.record("i2ob", 1, blocks.count * Self.placeSize)
        try rows(output, Self.placeSize, blocks.count) { i, data, at in
            let block = blocks[i]
            let kinds = Int(block.kinds)
            data.putI64le(at, block.offset)
            data.putI32le(at + 0x08, block.packedSize)
            data.putI32le(at + 0x0C, block.size)
            data.putI32le(at + 0x10, block.firstPackedSize)
            data.putI32le(at + 0x14, block.packedSize - block.firstPackedSize)
            data.putI32le(at + 0x18, block.offset / FileSystem.blockSize)
            data.putI32le(at + 0x20, 1)
            data.putI32le(at + 0x24, (block.isMoved ? 0x8000_0000 : 0x4000_0000) | (kinds & 15) << 16 | (kinds >> 4) << 20)
        }
        try output.record("i2op", 1, blocks.count * Self.positionSize)
        try rows(output, Self.positionSize, blocks.count) { i, data, at in
            data.putI64le(at, blocks[i].offset)
            data.putI64le(at + 0x08, blocks[i].offset / FileSystem.blockSize)
        }
        try output.record("ihsh", 1, blocks.count * Self.digestSize)
        try rows(output, Self.digestSize, blocks.count) { i, data, at in
            data.putI64le(at, blocks[i].checksum)
            image.blockDigests.copyTo(i, &data, at + 0x08)
            data.putI64le(at + 0x28, i >= layout.firstTable ? Self.tablesMark : 0)
        }
        try output.record("rhsh", 1, blocks.count * Self.checksumSize)
        try rows(output, Self.checksumSize, blocks.count) { i, data, at in data.putI64le(at, blocks[i].shortChecksum) }
    }

    /// Writes rows of the same size, many of them at once.
    private func rows(_ output: EncryptedOutput, _ size: Int, _ count: Int, _ write: (_ index: Int, _ data: inout [UInt8], _ at: Int) -> Void) throws {
        for first in stride(from: 0, to: count, by: Self.rowsAtOnce) {
            let part = min(Self.rowsAtOnce, count - first)
            var data = bytes(size * part)
            for i in 0..<part { write(first + i, &data, i * size) }
            try output.write(data)
        }
    }

    private func numbers(_ values: Int...) -> [UInt8] {
        var data = bytes(values.count * 4)
        for (i, value) in values.enumerated() { data.putI32le(i * 4, value) }
        return data
    }

    /// Encrypts everything as one unit of AES-XTS, however large it is.
    private final class EncryptedOutput: ByteOutput {
        private static let dataKey = parseHex("022DCAF6D111E58F25936EF5469345AB")!
        private static let tweakKey = parseHex("ADAC163760DA514698C245AB4C9C426C")!
        private static let startValue = parseHex("3CBA107D000000000000000000000000")!
        private static let partSize = 1 << 16

        private let target: ByteOutput
        private let cipher = AesEcb(key: dataKey, decrypt: false)
        private var data = bytes(partSize)
        private var mask = [UInt64](repeating: 0, count: partSize / 8)
        private var used = 0
        private var low: UInt64
        private var high: UInt64

        /// Number of bytes until now.
        private(set) var size = 0

        init(_ target: ByteOutput) {
            self.target = target
            let first = AesEcb(key: Self.tweakKey, decrypt: false).process(Self.startValue)
            low = UInt64(UInt(bitPattern: first.i64le(0)))
            high = UInt64(UInt(bitPattern: first.i64le(8)))
        }

        /// Writes the header of a record.
        func record(_ name: String, _ version: Int, _ size: Int) throws {
            var header = bytes(16)
            header.put(0, Array(name.utf8.reversed()))
            header[4] = UInt8(version)
            header.putI64le(8, size)
            try write(header)
        }

        func record(_ name: String, _ version: Int, _ content: [UInt8]) throws {
            try record(name, version, content.count)
            try write(content)
        }

        override func write(_ source: UnsafeRawPointer, _ count: Int) throws {
            var done = 0
            while done < count {
                let part = min(count - done, data.count - used)
                data.withUnsafeMutableBytes { ($0.baseAddress! + used).copyMemory(from: source + done, byteCount: part) }
                used += part
                done += part
                if used == data.count { try send() }
            }
            size += count
        }

        /// Encrypts the rest, which is a multiple of 16 bytes.
        func finish() throws { try send() }

        private func send() throws {
            for i in stride(from: 0, to: used / 8, by: 2) {
                mask[i] = low.littleEndian
                mask[i + 1] = high.littleEndian
                let carry: UInt64 = high >> 63 == 1 ? 0x87 : 0
                high = high << 1 | low >> 63
                low = low << 1 ^ carry
            }
            mix()
            cipher.process(&data, offset: 0, count: used)
            mix()
            try target.write(data, 0, used)
            used = 0
        }

        private func mix() {
            data.withUnsafeMutableBytes { data in
                let words = data.bindMemory(to: UInt64.self)
                for i in 0..<used / 8 { words[i] ^= mask[i] }
            }
        }
    }
}
