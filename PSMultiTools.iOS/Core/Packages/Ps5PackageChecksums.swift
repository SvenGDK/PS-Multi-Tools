// The places of the checksums come from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Compares a package with its own checksums to find damaged downloads and copies. They are at these places:
///
/// - header of the container: 0x140 hash of entry 1, 0x160 hash of all entries together, 0x440 hash of the superblock, 0x460 hash of the first block,
///   0xFE0 hash of the header itself
/// - entry 1: a hash for every entry
/// - imagedigs.dat: a hash for every 64 KiB of the image before it was encrypted, stored backwards
/// - installation data: playgo-chunk.crc has a CRC-32C for every 64 KiB in front of the installation data
///
/// All hashes are SHA3-256. Packages of the store have no installation data and an encrypted image, so nothing in them tells whether the image is right.
final class Ps5PackageChecksums {
    private static let block = Ps5FirstBlock.size
    private static let blocksAtOnce = 64
    private static let hashListHash = 0x140
    private static let bodyHash = 0x160
    private static let superblockHash = 0x440
    private static let firstBlockHash = 0x460
    private static let headerHash = 0xFE0

    private let source: RandomSource
    private let container: Ps5Container
    private let containerHeader: Ps5ContainerHeader
    private let header: [UInt8]
    /// One checksum for every 64 KiB in front of the installation data, or nil when they are missing or damaged.
    private var checksums: [Int]?

    /// The container of the package has to be complete.
    init(source: RandomSource, container: Ps5Container) throws {
        guard let containerHeader = container.header, container.isComplete else { throw Ps5Container.incomplete() }
        self.source = source
        self.container = container
        self.containerHeader = containerHeader
        header = try source.readUpTo(container.offset, Self.headerHash + Sha3.size)
    }

    func check(_ operation: Operation) throws -> [CheckLine] {
        var lines = [try checkContainer(operation)]
        if container.type == .debug && container.length > container.end { lines.append(try checkInstallationData(operation)) }
        if let block = container.first {
            // The first block has the place of the image.
            let first = try checkFirstBlock()
            lines.append(first)
            if first.state == .right { lines.append(try checkImage(block, operation)) }
        }
        try operation.report(container.length, container.length)
        return lines
    }

    private func checkContainer(_ operation: Operation) throws -> CheckLine {
        let name = t(mark("LibProsperoPkg", "Entries of the container"))
        if !matches(Sha3.hash(header, offset: 0, count: min(header.count, Self.headerHash)), Self.headerHash) {
            return wrong(name, t(mark("LibProsperoPkg", "The header of the container is damaged.")))
        }
        if matches(try hashOf(container.offset + containerHeader.bodyOffset, containerHeader.bodySize, operation), Self.bodyHash) {
            return right(name, t(mark("LibProsperoPkg", "All {0} entries are right."), container.entries.count))
        }

        let list = container.entries.firstIndex { $0.id == EntryNames.digests }
        guard let list, let hashes = try read(container.entries[list]), matches(Sha3.hash(hashes), Self.hashListHash),
              hashes.count >= container.entries.count * Sha3.size else {
            return wrong(name, t(mark("LibProsperoPkg", "The list of the hashes is damaged.")))
        }
        var damaged: [String] = []
        for (i, entry) in container.entries.enumerated() where i != list {
            // Encrypted entries are filled up to whole blocks of 16 bytes, and their hash covers all of them. A damaged table can have places outside of the file.
            let place = container.offset + entry.dataOffset
            let isRight = try place + entry.storedSize <= source.size && hashes.hasAt(i * Sha3.size, hashOf(place, entry.storedSize, operation))
            if !isRight { damaged.append(entry.name ?? EntryNames.ofPs5(entry.id) ?? "0x" + hex(entry.id)) }
        }
        if damaged.isEmpty { return wrong(name, t(mark("LibProsperoPkg", "There is damaged data between the entries."))) }
        return wrong(name, t(mark("LibProsperoPkg", "Damaged: {0}."), Texts.listOf(damaged)))
    }

    /// An entry with hashes, or nil when a damaged table has a place outside of the file for it.
    private func read(_ entry: Ps5ContainerEntry) throws -> [UInt8]? {
        do {
            return try source.part(container.offset + entry.dataOffset, entry.storedSize)
        } catch is FormatException {
            return nil
        }
    }

    /// Some packages have another hash in the header, but the right checksum in the installation data.
    private func checkFirstBlock() throws -> CheckLine {
        let name = t(mark("LibProsperoPkg", "First block"))
        let block = try source.readUpTo(0, Self.block)
        let isRight = matches(Sha3.hash(block), Self.firstBlockHash) || checksums?.first == Crc32C.of(block)
        if isRight { return right(name, t(mark("LibProsperoPkg", "The first 64 KiB of the package are right."))) }
        return wrong(name, t(mark("LibProsperoPkg", "The first 64 KiB of the package are damaged.")))
    }

    /// The archive has a checksum for each of its files.
    private func checkInstallationData(_ operation: Operation) throws -> CheckLine {
        let name = t(mark("LibProsperoPkg", "Installation data"))
        do {
            let archive = try ZipReader(source: source.slice(container.end, container.length - container.end))
            var buffer = bytes(1 << 18)
            for item in archive.items {
                let crc = Crc32()
                let content = item.name.substringAfterLast("/") == "playgo-chunk.crc" ? try archive.read(item) : nil
                if let content { crc.update(content) } else {
                    try use(archive.open(item)) { input in
                        var left = item.size
                        while left > 0 {
                            try operation.throwIfCancelled()
                            let count = try input.read(&buffer, offset: 0, count: min(left, buffer.count))
                            if count < 0 { throw Ps5Container.incomplete() }
                            crc.update(buffer, offset: 0, count: count)
                            left -= count
                        }
                    }
                }
                if crc.value != item.crc { return wrong(name, t(mark("LibProsperoPkg", "{0} is damaged."), item.name)) }
                if let content { checksums = try Ps5ChunkChecksums.parse(content) }
            }
            return right(name, t(mark("LibProsperoPkg", "All {0} files are right."), archive.items.count))
        } catch let error where error is UserException || error is IOException {
            return wrong(name, t(mark("LibProsperoPkg", "The data behind the container is damaged or not complete.")))
        }
    }

    /// A block is right when one of the lists has its checksum.
    private func checkImage(_ block: Ps5FirstBlock, _ operation: Operation) throws -> CheckLine {
        let name = t(mark("LibProsperoPkg", "Data of the image"))
        let end = container.offset / Self.block
        let first = min(max(0, block.imageOffset / Self.block), end)
        let count = end - first
        var digests = try readDigests(count)
        var crcs = checksums.flatMap { $0.count >= end ? $0 : nil }

        // Other tools can write lists that do not fit. The one of the superblock tells, because the header has its hash, too.
        let superblock = block.superblockOffset / Self.block - first
        if superblock >= 0 && superblock < count {
            let known = try source.part((first + superblock) * Self.block, Self.block)
            if matches(Sha3.hash(known), Self.superblockHash) {
                if let list = crcs, Crc32C.of(known) != list[first + superblock] { crcs = nil }
                if let list = digests, !known.withUnsafeBytes({ Self.hasDigest($0, list, superblock) }) { digests = nil }
            }
        }
        if crcs == nil && digests == nil {
            let text = block.isOfficial ? t(mark("LibProsperoPkg", "The image is encrypted for the store. Only a console can check it."))
                : t(mark("LibProsperoPkg", "The package has no checksums for its image."))
            return CheckLine(state: .unknown, name: name, text: text)
        }

        var data = bytes(Self.blocksAtOnce * Self.block)
        var damaged = 0
        var firstDamaged = 0
        for start in stride(from: 0, to: count, by: Self.blocksAtOnce) {
            let size = min(Self.blocksAtOnce, count - start)
            try source.readFully((first + start) * Self.block, &data, offset: 0, count: size * Self.block)
            let isRight = Ps5ChunkChecksums.compareAll(size) { i in
                data.withUnsafeBytes { data in
                    let part = UnsafeRawBufferPointer(rebasing: data[(i * Self.block)..<((i + 1) * Self.block)])
                    if let crcs, Crc32C.of(part) == crcs[first + start + i] { return true }
                    return digests.map { Self.hasDigest(part, $0, start + i) } ?? false
                }
            }
            for i in 0..<size where !isRight[i] {
                if damaged == 0 { firstDamaged = (first + start + i) * Self.block }
                damaged += 1
            }
            try operation.report((first + start + size) * Self.block, container.length)
        }
        if damaged == 0 { return right(name, t(mark("LibProsperoPkg", "All {0} blocks are right."), Texts.number(count))) }
        return wrong(name, t(mark("LibProsperoPkg", "{0} of {1} blocks are damaged. The first one is at 0x{2}."),
                             Texts.number(damaged), Texts.number(count), hex(firstDamaged)))
    }

    /// The hashes of all blocks, or nil when they cannot be compared because the image is encrypted.
    private func readDigests(_ blocks: Int) throws -> [UInt8]? {
        guard container.hasPlainImage, let list = container.find(EntryNames.imageDigests), !list.isEncrypted, list.dataSize == blocks * Sha3.size else { return nil }
        return try read(list)
    }

    /// The digests of the image are stored with their last byte first.
    private static func hasDigest(_ data: UnsafeRawBufferPointer, _ digests: [UInt8], _ number: Int) -> Bool {
        let digest = Sha3.hash(data)
        return (0..<Sha3.size).allSatisfy { digests[number * Sha3.size + $0] == digest[Sha3.size - 1 - $0] }
    }

    /// Hash of a part of any size.
    private func hashOf(_ position: Int, _ count: Int, _ operation: Operation) throws -> [UInt8] {
        let hash = Sha3()
        var buffer = bytes(min(count, 1 << 20))
        var done = 0
        while done < count {
            try operation.throwIfCancelled()
            let part = min(buffer.count, count - done)
            try source.readFully(position + done, &buffer, offset: 0, count: part)
            hash.update(buffer, offset: 0, count: part)
            done += part
        }
        return hash.digest()
    }

    /// Compares a hash with one in the header of the container.
    private func matches(_ hash: [UInt8], _ place: Int) -> Bool { header.hasAt(place, hash) }

    private func right(_ name: String, _ text: String) -> CheckLine { CheckLine(state: .right, name: name, text: text) }

    private func wrong(_ name: String, _ text: String) -> CheckLine { CheckLine(state: .wrong, name: name, text: text) }
}
