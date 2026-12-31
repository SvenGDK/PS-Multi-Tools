// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation

/// The outer image of a PS5 package without its encryption. Its superblock is behind the files. The sector of a block is its number, and all blocks except the
/// ones of the packed inner image have an additional bit in it. The image of a fake-signed package is not encrypted. Several threads can read at the same time.
final class OuterImage: RandomSource {
    static let blockSize = 0x10000

    /// This bit is in the sector numbers of all blocks outside of the packed inner image.
    private static let outside = 0x8000_0000_0000
    private static let blocksAtOnce = 8

    /// Packed blocks do not start at the start of a block here, so two of them often share one. All threads together need about 100 blocks at the same time.
    private static let cachedBlocks = 128

    /// The keys for the data and for the tweak.
    typealias Keys = (dataKey: [UInt8], tweakKey: [UInt8])

    private final class Work {
        let cipher: SectorCipher?
        let expected = Memory(OuterImage.blocksAtOnce * Sha3.size)

        init(_ keys: Keys?) { cipher = keys.map { SectorCipher(dataKey: $0.dataKey, tweakKey: $0.tweakKey) } }
    }

    private let source: RandomSource
    /// Size of the image, whole blocks.
    let size: Int
    private let superblock: Int
    private let isEncrypted: Bool
    private let digests: RandomSource?
    private let works: Pool<Work>
    private let cache = BlockCache(places: OuterImage.cachedBlocks, blockSize: OuterImage.blockSize)

    /// - Parameters:
    ///   - source: The image as it is in the package.
    ///   - superblock: Number of the superblock. It is never encrypted.
    ///   - keys: Nil for an image without encryption.
    ///   - digests: A digest with 32 bytes for each block, nil when the package has none.
    init(source: RandomSource, size: Int, superblock: Int, keys: Keys?, digests: RandomSource?) {
        self.source = source
        self.size = size
        self.superblock = superblock
        isEncrypted = keys != nil
        self.digests = digests
        works = Pool { Work(keys) }
    }

    /// The blocks of the packed inner image. The file system tells where they are, and it can be read before they are known. They have to be set before several
    /// threads read.
    var innerBlocks = 0..<0 {
        didSet { cache.clear() }
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position < 0 || position >= size { throw DamagedImageException(t(mark("LibProsperoPkg", "Block {0} is outside of the image."), position / Self.blockSize)) }
        let wanted = min(count, size - position)
        if !isEncrypted && digests == nil {
            try source.readInside(position, buffer, wanted)
            return wanted
        }
        var done = 0
        while done < wanted {
            let number = (position + done) / Self.blockSize
            let inside = (position + done) % Self.blockSize
            let part: Int
            if inside == 0 && wanted - done >= Self.blockSize {
                let blocks = min((wanted - done) / Self.blockSize, Self.blocksAtOnce)
                part = blocks * Self.blockSize
                try readBlocks(number, blocks, buffer + done)
            } else {
                part = min(Self.blockSize - inside, wanted - done)
                try cache.copy(number, inside, buffer + done, part) { try readBlocks($0, 1, $1) }
            }
            done += part
        }
        return wanted
    }

    private func readBlocks(_ first: Int, _ count: Int, _ target: UnsafeMutableRawPointer) throws {
        try source.readInside(first * Self.blockSize, target, count * Self.blockSize)
        try works.use { work in
            if let cipher = work.cipher {
                for i in 0..<count where first + i != superblock {
                    let block = target + i * Self.blockSize
                    cipher.decrypt(innerBlocks.contains(first + i) ? first + i : first + i | Self.outside, Self.blockSize, block, Self.blockSize, block)
                }
            }
            guard let digests else { return }
            try digests.readInside(first * Sha3.size, work.expected.start, count * Sha3.size)
            for i in 0..<count {
                let digest = Sha3.hash(UnsafeRawBufferPointer(start: target + i * Self.blockSize, count: Self.blockSize))
                if !Self.isDigest(digest, work.expected.start + i * Sha3.size) {
                    throw DamagedImageException(t(mark("LibProsperoPkg", "Block {0} of the image is damaged."), first + i))
                }
            }
        }
    }

    /// The digests are stored with their last byte first.
    static func isDigest(_ digest: [UInt8], _ stored: UnsafeRawPointer) -> Bool {
        digest.indices.allSatisfy { digest[$0] == stored.load(fromByteOffset: Sha3.size - 1 - $0, as: UInt8.self) }
    }
}
