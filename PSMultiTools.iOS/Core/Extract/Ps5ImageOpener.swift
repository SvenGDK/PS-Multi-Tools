// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
//
// The parts of a package and the way to its files:
//
//   first block     places of the other parts
//   outer image     has pfs_image.dat and its block table. It is encrypted, except in fake-signed packages.
//   pfs_image.dat   the inner image with the files of the application
//   container       param.json, pictures, trophies and other system files
//
// pfs_image.dat can have three forms. In the first one, which the publishing tools and LibProsperoPkg write, the packed files
// follow each other, and naps_pkg_layout.dat has their places. The others are a complete image as it is, or in a PFSC container.
import Foundation

/// The files of a PS5 package, ready to be read.
final class Ps5Files: Closeable {
    let tree: PfsImage

    /// Gives the content of a file of the ``tree``.
    let open: (PfsFile) throws -> RandomSource
    private let container: RandomSource?

    init(tree: PfsImage, open: @escaping (PfsFile) throws -> RandomSource, container: RandomSource?) {
        self.tree = tree
        self.open = open
        self.container = container
    }

    func close() { container?.close() }
}

/// Finds the image with the files of a package and opens it.
final class Ps5ImageOpener {
    private static let blockSize = OuterImage.blockSize
    private static let imageName = "pfs_image.dat"

    /// Number of the entry with the digests of the image.
    private static let digests = 0x40A

    /// Fake-signed packages have this text in place of the seed.
    private static let plainSeed = "PPRPLAIN-NOAUTH!".utf8Bytes

    private struct Layer {
        let image: RandomSource
        let tree: PfsImage

        /// The path of the file can have more folders in front of the name.
        func find(_ name: String) -> PfsFile? { tree.file(name) ?? tree.files.first { $0.name.equalsIgnoreCase(name) } }
    }

    /// The content of a file that is compressed on its own.
    private final class Unpacked: RandomSource {
        private let content: RandomSource
        private let part: ImageRange

        init(_ content: RandomSource, _ size: Int) {
            self.content = content
            part = ImageRange(image: content, start: 0, size: size)
        }

        var size: Int { part.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { try part.read(position, buffer, count) }

        func close() { content.close() }
    }

    private let source: RandomSource
    private let container: Ps5PackageContainer
    private let passcode: String
    private let operation: Operation
    private let works = Pool { KrakenWork() }

    /// The outer image as it is in the package, and its place there.
    private let stored: RandomSource
    private let start: Int
    private let superblock: Int

    /// Key number 1 of the package, when it was needed for the outer image.
    private var key: [UInt8]?

    init(source: RandomSource, container: Ps5PackageContainer, passcode: String, operation: Operation) throws {
        self.source = source
        self.container = container
        self.passcode = passcode
        self.operation = operation
        guard let place = container.image else { throw UserException(t("This package contains only metadata, no game files.")) }
        // When the place in the first block is wrong, the image is everything behind this block.
        start = place.offset > 0 && place.offset < source.size ? place.offset : Self.blockSize
        superblock = place.superblock
        let available = source.size - start
        if place.size > available {
            throw UserException(t(mark("LibProsperoPkg", "The package is incomplete. {0} bytes of its image are missing."), Texts.number(place.size &- available)))
        }
        stored = ImageRange(image: source, start: start, size: place.size > 0 ? place.size : available)
    }

    func open() throws -> Ps5Files { try openInner(openOuter()) }

    // MARK: - Outer image

    private func openOuter() throws -> Layer {
        // An image with its superblock behind the files starts with a file, which can look like a superblock.
        let superblock = findSuperblock()
        let seed = superblock > 0 ? try orNil { try PfsSuperblock.read(stored, superblock, PfsSuperblock.ps5).seed } : nil
        if seed == Self.plainSeed {
            operation.log(t(mark("LibProsperoPkg", "Opening the image. It is not encrypted (fake-signed package).")))
            if let layer = try openFilesFirst(superblock, nil) { return layer }
            throw DamagedImageException(t(mark("LibProsperoPkg", "The file system of the package is damaged.")))
        }
        let first = seed == nil ? try orNil { try PfsSuperblock.read(stored, 0, PfsSuperblock.ps5) } : nil
        if let first, !first.isEncrypted {
            operation.log(t(mark("LibProsperoPkg", "Opening the image. It is not encrypted.")))
            return Layer(image: stored, tree: try PfsImage.read(stored, first, operation))
        }

        operation.log(t(mark("LibProsperoPkg", "Opening the image. It is encrypted.")))
        let contentId = container.contentId
        if contentId.isEmpty { throw UserException(t(mark("LibProsperoPkg", "The package has no content ID. It is needed together with the passcode."))) }
        let length = contentId.utf16.count
        if length != PackageKeys.contentIdLength { throw UserException(t("The content ID {0} has {1} instead of 36 characters.", contentId.withVisibleSigns, length)) }
        // Older packages use SHA-256 and make the keys of the image in a simpler way.
        for hash in [PackageKeys.sha3, PackageKeys.sha256] {
            let candidate = PackageKeys.fromPasscode(contentId, passcode, PackageKeys.image, hash)
            for isNew in [true, false] {
                try operation.throwIfCancelled()
                let layer: Layer? = if let seed {
                    try openFilesFirst(superblock, PackageKeys.ofImage(candidate, seed, isNew))
                } else if let first {
                    try openSuperblockFirst(first, candidate, isNew)
                } else {
                    nil
                }
                if let layer {
                    key = candidate
                    return layer
                }
            }
        }
        throw UserException(t(mark("LibProsperoPkg", "The passcode or the key is wrong.")))
    }

    /// The place in the image, or 0 when the image starts with its superblock. The publishing tools write it behind the files.
    private func findSuperblock() -> Int {
        let inside = superblock &- start
        return inside > 0 && inside < stored.size && inside % Self.blockSize == 0 && stored.size % Self.blockSize == 0 ? inside : 0
    }

    private func openFilesFirst(_ superblock: Int, _ keys: OuterImage.Keys?) throws -> Layer? {
        try orNil {
            let image = OuterImage(source: stored, size: stored.size, superblock: superblock / Self.blockSize, keys: keys, digests: try findDigests(superblock))
            let tree = try PfsImage.read(image, PfsSuperblock.read(image, superblock, PfsSuperblock.ps5), operation, place: superblock, layout: .firstBlock)
            let layer = Layer(image: image, tree: tree)
            if let file = layer.find(Self.imageName) {
                let first = file.start / Self.blockSize
                let end = (file.start &+ file.size &+ (Self.blockSize - 1)) / Self.blockSize
                if first < end { image.innerBlocks = first..<end }
            }
            return tree.files.isEmpty ? nil : layer
        }
    }

    /// A wrong key gives noise instead of nodes, so the file system cannot be opened with it.
    private func openSuperblockFirst(_ superblock: PfsSuperblock, _ key: [UInt8], _ isNew: Bool) throws -> Layer? {
        try orNil {
            let image = decrypt(stored, superblock, key, isNew)
            let tree = try PfsImage.read(image, superblock, operation)
            return tree.files.isEmpty ? nil : Layer(image: image, tree: tree)
        }
    }

    private func decrypt(_ image: RandomSource, _ superblock: PfsSuperblock, _ key: [UInt8], _ isNew: Bool) -> RandomSource {
        let keys = PackageKeys.ofImage(key, superblock.seed, isNew)
        return EncryptedImage(source: image, dataKey: keys.dataKey, tweakKey: keys.tweakKey, firstEncrypted: superblock.blockSize / EncryptedImage.sectorSize)
    }

    /// The digests of all blocks. They are only used when the one of the superblock is right, because packages of other tools can have different ones.
    private func findDigests(_ superblock: Int) throws -> RandomSource? {
        let size = stored.size / Self.blockSize * Sha3.size
        guard !container.isNeighbour, let entry = container.find(Self.digests), !entry.isEncrypted, entry.size == size else { return nil }
        let digests = ImageRange(image: source, start: entry.offset, size: entry.size)
        return try orNil {
            let digest = Sha3.hash(try stored.readAt(superblock, Self.blockSize))
            let expected = try digests.readAt(superblock / Self.blockSize * Sha3.size, Sha3.size)
            return digest == expected.reversed() ? digests : nil
        }
    }

    // MARK: - Inner image

    private func openInner(_ outer: Layer) throws -> Ps5Files {
        guard let file = outer.find(Self.imageName) else { return Ps5Files(tree: outer.tree, open: { try self.openFile($0, outer.image) }, container: nil) }
        let stored = file.open(outer.image)
        do {
            if let table = outer.find(BlockTable.fileName) {
                operation.log(t(mark("LibProsperoPkg", "Reading the files with {0}."), BlockTable.fileName))
                let inner = try InnerImage(image: stored, table: BlockTable.read(table.open(outer.image)), works: works, operation: operation)
                return Ps5Files(tree: inner.tree, open: { try inner.open($0) }, container: nil)
            }

            // The first versions of LibProsperoPkg did not mark a Kraken container in its node, so the content counts.
            let head = try stored.readUpTo(0, 16)
            let isPacked = head.count == 16 && head.i32le(0) == ZlibImage.magic
            operation.log(
                isPacked ? t(mark("LibProsperoPkg", "Opening the inner image (in a PFSC container).")) : t(mark("LibProsperoPkg", "Opening the inner image (not packed)."))
            )
            var packed = stored
            if isPacked {
                // Both containers have the same magic. The version is 0 for zlib and 2 or 3 for Kraken.
                packed = KrakenImage.isContainer(head)
                    ? try KrakenImage.open(file.open(outer.image, size: file.plainSize > 0 ? file.plainSize : file.size), works)
                    : try ZlibImage.openPs5(stored)
            }

            // This image has a superblock of its own. It tells whether the image is encrypted, too.
            let superblock = try PfsSuperblock.read(packed, 0, PfsSuperblock.ps5)
            var image = packed
            if superblock.isEncrypted {
                guard let key else { throw DamagedImageException(t(mark("LibProsperoPkg", "The package is encrypted. Its passcode or its image key is needed."))) }
                image = decrypt(packed, superblock, key, false)
            }
            let content = image
            return Ps5Files(tree: try PfsImage.read(image, superblock, operation), open: { try self.openFile($0, content) }, container: packed)
        } catch where isDamage(error) {
            let reason = error is DamagedImageException || error is EOFException ? describe(error) : t(mark("LibProsperoPkg", "The file system of the package is damaged."))
            throw DamagedImageException(t(mark("LibProsperoPkg", "The inner image of the package cannot be opened. {0}"), reason), cause: error)
        }
    }

    /// The content of a file. Some files are compressed on their own. Files of the outer image can have the mark without being compressed.
    private func openFile(_ file: PfsFile, _ image: RandomSource) throws -> RandomSource {
        let stored = file.open(image)
        if !file.isCompressed || file.size < KrakenImage.smallest { return stored }
        let head = try stored.readUpTo(0, 6)
        if head.count < 6 || head.i32le(0) != ZlibImage.magic { return stored }
        return Unpacked(KrakenImage.isContainer(head) ? try KrakenImage.open(stored, works) : try ZlibImage.openPs5(stored), file.plainSize)
    }

    /// Runs a block that tries something. The result is nil when the data is damaged or the key is wrong.
    private func orNil<T>(_ block: () throws -> T?) throws -> T? {
        do {
            return try block()
        } catch where isDamage(error) {
            return nil
        }
    }
}
