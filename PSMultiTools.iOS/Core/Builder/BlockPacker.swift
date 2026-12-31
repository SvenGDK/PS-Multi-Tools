// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// A block after packing. One object is used for many blocks.
final class PackedBlock {
    /// The console reads a package in pages of this size.
    private static let pageSize = 4096
    private static let storedHalf: UInt8 = 9

    /// The packed bytes, or the block as it is.
    var bytes = [UInt8](repeating: 0, count: KrakenFormat.blockSize)
    private(set) var size = 0

    /// Packed size of the first half.
    private(set) var firstSize = 0

    /// How both halves are stored, four bits for each one: 1 without the half in front, 2 literals are differences, 4 matches, 8 stored.
    private(set) var kinds: UInt8 = 0

    private var streamSizes: [Int] = []

    /// Describes a block that is stored as it is. Its bytes are in `bytes` already.
    func store(_ size: Int) {
        self.size = size
        firstSize = min(size, KrakenFormat.halfSize)
        kinds = size > KrakenFormat.halfSize ? Self.storedHalf | Self.storedHalf << 4 : Self.storedHalf
        streamSizes.removeAll(keepingCapacity: true)
    }

    /// Takes the result of the encoder over.
    func take(_ encoder: KrakenEncoder, _ packed: UnsafeMutableBufferPointer<UInt8>) {
        size = encoder.size
        bytes.withUnsafeMutableBytes { $0.baseAddress!.copyMemory(from: packed.baseAddress!, byteCount: size) }
        firstSize = encoder.firstSize
        kinds = UInt8(Self.kindOf(encoder.flags & 15) | Self.kindOf(encoder.flags >> 4) << 4)
        streamSizes = encoder.streamSizes
    }

    /// The two bytes of a stream size may not be on different pages. The publishing tools leave a byte free in front of a block when that would happen.
    /// Returns the number of bytes to leave free for a block at `position` of the image, nearly always 0.
    func bytesInFront(_ position: Int) -> Int {
        var bytes = 0
        while streamSizes.contains(where: { (position + bytes + $0) % Self.pageSize == Self.pageSize - 1 }) { bytes += 1 }
        return bytes
    }

    /// The decoder has the same marks in another order.
    private static func kindOf(_ flags: Int) -> Int { (flags & 3) << 1 | (flags & KrakenDecoder.startsNew) >> 2 | flags & KrakenDecoder.stored }
}

/// Packs single blocks of at most 256 KB, and stores the ones that do not get smaller. The packed form is only used when it gives the same bytes again.
/// One object belongs to one thread at a time. It needs about 28 MB.
final class BlockPacker {
    /// Blocks of at most this many bytes are never packed.
    private static let smallestPacked = 256
    private static let notAnArray = KrakenDecoder.matches | KrakenDecoder.stored

    private let decoder = KrakenDecoder()
    private let encoder: KrakenEncoder
    private let again = UnsafeMutablePointer<UInt8>.allocate(capacity: KrakenFormat.blockSize)

    init() {
        encoder = KrakenEncoder(packed: decoder.packed)
        again.initialize(repeating: 0, count: KrakenFormat.blockSize)
    }

    deinit { again.deallocate() }

    /// The block. The caller fills it before ``pack(_:_:)``.
    var data: UnsafeMutablePointer<UInt8> { encoder.data }

    /// Packs the first `size` bytes of ``data``.
    func pack(_ size: Int, _ result: PackedBlock) {
        if size > Self.smallestPacked {
            encoder.encode(size)
            if isWorthwhile(size) && isRight(size) {
                result.take(encoder, decoder.packed)
                return
            }
        }
        result.bytes.withUnsafeMutableBytes { $0.baseAddress!.copyMemory(from: data, byteCount: size) }
        result.store(size)
    }

    /// A packed block has to be at most 15/16 of its size. The size that counts is the one of the codec stream, which has five more bytes for the block and
    /// three more for each half that is not a single coded array.
    private func isWorthwhile(_ size: Int) -> Bool {
        let extra = 5 + (encoder.flags & Self.notAnArray != 0 ? 3 : 0) + (encoder.flags >> 4 & Self.notAnArray != 0 ? 3 : 0)
        return encoder.size + extra <= (size * 15) >> 4
    }

    private func isRight(_ size: Int) -> Bool {
        decoder.decode(encoder.size, encoder.firstSize, encoder.flags, again, size) == .success && memcmp(again, data, size) == 0
    }
}
