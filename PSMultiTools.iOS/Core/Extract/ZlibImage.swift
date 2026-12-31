// Images in a PFSC container with zlib blocks.
//
// Based on LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation
import zlib

/// An image that is stored in blocks, each of them as it is, as zlib data, or left out because it is empty. Several threads can read at the same time.
final class ZlibImage: RandomSource {
    /// The first four bytes, "PFSC".
    static let magic = 0x4353_4650
    private static let headerSize = 0x30
    private static let zlibHeader = 2
    private static let atOnce = 1 << 19

    /// More blocks than the largest package has, so a damaged number does not take all the memory.
    private static let mostBlocks = 1 << 24

    /// The memory for one thread.
    private final class Work {
        let packed: Memory
        private(set) lazy var block = Memory(blockSize)
        private let blockSize: Int
        private var stream = z_stream()

        /// The part of the container that is in `packed`.
        var from = 0
        var to = 0

        init(_ blockSize: Int, _ containerSize: Int) {
            self.blockSize = blockSize
            packed = Memory(min(containerSize, max(ZlibImage.atOnce, blockSize)))
            inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        }

        deinit { inflateEnd(&stream) }

        /// Unpacks a block and returns how many bytes it has. More than the size of a block are left out.
        func inflate(_ place: Int, _ count: Int, _ target: UnsafeMutableRawPointer) throws -> Int {
            inflateReset(&stream)
            stream.next_in = (packed.start + place).assumingMemoryBound(to: UInt8.self)
            stream.avail_in = uInt(count)
            stream.next_out = target.assumingMemoryBound(to: UInt8.self)
            stream.avail_out = uInt(blockSize)
            // The checksum behind the data is not written by all package tools, so it is not used.
            let result = zlib.inflate(&stream, Z_FINISH)
            if result != Z_STREAM_END && result != Z_OK && result != Z_BUF_ERROR { throw DataFormatException("zlib \(result)") }
            return blockSize - Int(stream.avail_out)
        }
    }

    let size: Int
    private let container: RandomSource
    private let containerSize: Int
    private let blockSize: Int

    /// The place of each block in the container, and the end of the last one.
    private let places: [Int]
    private let isPs4: Bool
    private let works: Pool<Work>

    private init(_ container: RandomSource, _ blockSize: Int, _ places: [Int], _ size: Int, _ isPs4: Bool) {
        self.container = container
        self.blockSize = blockSize
        self.places = places
        self.size = size
        self.isPs4 = isPs4
        let containerSize = container.size
        self.containerSize = containerSize
        works = Pool { Work(blockSize, containerSize) }
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position < 0 { throw EOFException() }
        if position >= size { return -1 }
        let wanted = min(count, size - position)
        if wanted <= 0 { return 0 }
        let last = (position + wanted - 1) / blockSize
        try works.use { work in
            var done = 0
            while done < wanted {
                let index = (position + done) / blockSize
                let inside = (position + done) % blockSize
                if storedSize(index) == blockSize {
                    done += try readStored(work, index, inside, buffer + done, wanted - done)
                } else {
                    let part = min(blockSize - inside, wanted - done)
                    try readBlock(work, index, last, inside, buffer + done, part)
                    done += part
                }
            }
        }
        return wanted
    }

    /// Damaged places can be anything, so the result can also be negative.
    private func storedSize(_ index: Int) -> Int { places[index + 1] &- places[index] }

    /// True when the packed block is in memory.
    private func has(_ work: Work, _ index: Int) -> Bool { work.from <= places[index] && places[index] <= places[index + 1] && places[index + 1] <= work.to }

    /// Blocks that do not get smaller are stored as they are, often many of them in a row.
    private func readStored(_ work: Work, _ index: Int, _ inside: Int, _ buffer: UnsafeMutableRawPointer, _ wanted: Int) throws -> Int {
        if has(work, index) {
            let part = min(blockSize - inside, wanted)
            buffer.copyMemory(from: work.packed.start + places[index] - work.from + inside, byteCount: part)
            return part
        }
        var available = blockSize - inside
        var next = index + 1
        while available < wanted && storedSize(next) == blockSize {
            available += blockSize
            next += 1
        }
        let part = min(available, wanted)
        do {
            try container.readInside(places[index] &+ inside, buffer, part)
        } catch let error as EOFException {
            throw damaged(index, error)
        }
        return part
    }

    private func readBlock(_ work: Work, _ index: Int, _ last: Int, _ inside: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws {
        // Blocks with more bytes than the block size are marked as empty this way.
        if storedSize(index) > blockSize {
            memset(buffer, 0, count)
            return
        }
        if storedSize(index) < (isLastOfPs4(index) ? 0 : Self.zlibHeader) { throw damaged(index, nil) }
        do {
            try load(work, index, last)
            if count == blockSize {
                try inflate(work, index, buffer)
            } else {
                try inflate(work, index, work.block.start)
                buffer.copyMemory(from: work.block.start + inside, byteCount: count)
            }
        } catch where error is EOFException || error is DataFormatException {
            throw damaged(index, error)
        }
    }

    /// The last block of a PS4 image can end with the image.
    private func isLastOfPs4(_ index: Int) -> Bool { isPs4 && index == places.count - 2 }

    /// Reads the packed data of a block. The blocks up to `last` are needed next, so they are read, too.
    private func load(_ work: Work, _ index: Int, _ last: Int) throws {
        if has(work, index) { return }
        let start = places[index]
        var next = index + 1
        while next <= last && storedSize(next) >= 0 && storedSize(next) <= blockSize && places[next + 1] &- start <= Self.atOnce { next += 1 }
        work.to = work.from
        let count = places[next] &- start
        if start < 0 || count < 0 || count > containerSize - start || count > work.packed.count { throw EOFException() }
        try container.readFully(start, work.packed.start, count)
        work.from = start
        work.to = places[next]
    }

    private func inflate(_ work: Work, _ index: Int, _ target: UnsafeMutableRawPointer) throws {
        let count = storedSize(index)
        let header = min(Self.zlibHeader, count)
        let done = try work.inflate(places[index] - work.from + header, count - header, target)
        if done == blockSize { return }
        if !isLastOfPs4(index) { throw DataFormatException("The block is too short.") }
        memset(target + done, 0, blockSize - done)
    }

    private func damaged(_ index: Int, _ cause: Error?) -> UserException {
        isPs4 ? UserException(t("The package is damaged: a block of the image cannot be unpacked."), cause: cause)
            : DamagedImageException(t(mark("LibProsperoPkg", "The block {0} of the PFSC container is damaged."), index), cause: cause)
    }

    func close() { works.clear() }

    /// Opens the image with the files of a PS4 package.
    static func openPs4(_ container: RandomSource) throws -> ZlibImage {
        func damaged() -> UserException { UserException(t("The package is damaged: the image with the files has an unknown format.")) }
        let head = try container.readUpTo(0, headerSize)
        if head.count < headerSize || head.i32le(0) != magic { throw damaged() }
        let blockSize = head.i32le(0x0C)
        let size = head.i64le(0x28)
        let table = head.i64le(0x18)
        if !isBlockSize(blockSize) || size <= 0 || table < headerSize || table > container.size { throw damaged() }
        guard let places = try readPlaces(container, table, blockSize, size, container.size) else { throw damaged() }
        if places[0] < 0 || (1..<places.count).contains(where: { places[$0] < places[$0 - 1] }) { throw damaged() }
        return ZlibImage(container, blockSize, places, size, true)
    }

    /// Opens a container of a PS5 package.
    static func openPs5(_ container: RandomSource) throws -> ZlibImage {
        func damaged() -> DamagedImageException { DamagedImageException(t(mark("LibProsperoPkg", "The header of the compression container is damaged."))) }
        let head = try container.readUpTo(0, headerSize)
        if head.count < headerSize || head.i32le(0) != magic || head.i32le(4) != 0 { throw damaged() }
        let blockSize = head.i32le(0x0C)
        let size = head.i64le(0x28)
        let table = head.i64le(0x18)
        let data = head.i64le(0x20)
        if !isBlockSize(blockSize) || blockSize != head.i64le(0x10) || size < 0 || table < 0 || data < 0 || data > container.size { throw damaged() }
        // The list of the places is between the header and the first block.
        guard let places = try readPlaces(container, table, blockSize, size, data) else { throw damaged() }
        return ZlibImage(container, blockSize, places, size, false)
    }

    private static func isBlockSize(_ size: Int) -> Bool { size >= 0x1000 && size <= 1 << 24 }

    private static func readPlaces(_ container: RandomSource, _ table: Int, _ blockSize: Int, _ size: Int, _ end: Int) throws -> [Int]? {
        if size > mostBlocks * blockSize { return nil }
        let count = (size + blockSize - 1) / blockSize
        if count + 1 > (end - table) / 8 { return nil }
        return try container.readNumbers(table, count + 1)
    }
}
