import Foundation

/// SHA3-256 values one after the other. They are kept in parts, so a growing list does not have to be copied.
final class DigestList {
    private static let perPart = 4096
    private var parts: [[UInt8]] = []

    private(set) var count = 0

    func add(_ source: [UInt8], offset: Int = 0) {
        if count % Self.perPart == 0 { parts.append(bytes(Self.perPart * Sha3.size)) }
        parts[parts.count - 1].put(count % Self.perPart * Sha3.size, source, from: offset, count: Sha3.size)
        count += 1
    }

    func copyTo(_ index: Int, _ target: inout [UInt8], _ offset: Int) {
        target.put(offset, parts[index / Self.perPart], from: index % Self.perPart * Sha3.size, count: Sha3.size)
    }

    subscript(_ index: Int) -> [UInt8] { parts[index / Self.perPart].part(index % Self.perPart * Sha3.size, Sha3.size) }

    func hasAt(_ index: Int, _ digest: [UInt8]) -> Bool { parts[index / Self.perPart].hasAt(index % Self.perPart * Sha3.size, digest) }
}

/// The hashes of all blocks of the plain image, and a way to find blocks with the same data. Only one thread adds blocks and gets their numbers, but the others can
/// ask whether a block is known.
final class KnownBlocks: @unchecked Sendable {
    /// The hash of every block, also of the ones that nobody can find.
    let digests = DigestList()

    private static let free: Int32 = -1
    private let lock = Lock()

    /// Numbers of blocks. A block has the first free place behind the one that its hash gives. At most half of the places are taken.
    private var places: [Int32]

    /// - Parameter blocks: The largest number of blocks that can be found.
    init(blocks: Int) {
        var count = 16
        while count < 2 * blocks { count *= 2 }
        places = [Int32](repeating: Self.free, count: count)
    }

    func contains(_ digest: [UInt8]) -> Bool { lock.run { places[placeOf(digest)] != Self.free } }

    /// Adds the next block. Returns the number of an earlier block with the same data, or nil when it is the first one or cannot share its place.
    func add(_ digest: [UInt8], _ canBeShared: Bool) -> Int? {
        lock.run {
            let number = digests.count
            digests.add(digest)
            if !canBeShared { return nil }
            let place = placeOf(digest)
            if places[place] != Self.free { return Int(places[place]) }
            places[place] = Int32(number)
            return nil
        }
    }

    /// The place that has the hash or that is free for it.
    private func placeOf(_ digest: [UInt8]) -> Int {
        var place = digest.i64le(16) & (places.count - 1)
        while places[place] != Self.free && !digests.hasAt(Int(places[place]), digest) { place = (place + 1) & (places.count - 1) }
        return place
    }
}

/// Takes the bytes of the image and writes them to the package. The hash (SHA3-256) and the checksum (CRC-32C) of every 64 KB are calculated by other
/// threads at the same time.
final class ImageOutput {
    private static let blockSize = FileSystem.blockSize
    private static let partSize = 16 * blockSize

    /// A piece of the image. Its memory is used for many pieces.
    private final class Part {
        var data = bytes(partSize)
        var used = 0
        var hashes: Future<Hashes>?
    }

    private struct Hashes {
        var digests: [UInt8] = []
        var checksums: [UInt32] = []
    }

    /// The hash of every 64 KB. They are complete after ``finish()``.
    let digests = DigestList()

    /// The checksum of every 64 KB. They are complete after ``finish()``.
    private(set) var checksums: [UInt32] = []

    /// End of the data.
    private(set) var position = 0

    private let target: RandomTarget
    private let start: Int
    private let workers: Workers
    private var free: [Part] = []
    private var waiting: [Part] = []
    private var part = Part()

    /// - Parameter start: Place of the image in `target`.
    init(target: RandomTarget, start: Int, workers: Workers) {
        self.target = target
        self.start = start
        self.workers = workers
    }

    func append(_ source: [UInt8], offset: Int = 0, count: Int? = nil) throws {
        let count = count ?? source.count - offset
        var done = 0
        while done < count {
            let size = min(count - done, Self.partSize - part.used)
            part.data.put(part.used, source, from: offset + done, count: size)
            part.used += size
            done += size
            position += size
            if part.used == Self.partSize { try send() }
        }
    }

    func appendZeros(_ count: Int) throws { if count > 0 { try append(bytes(count)) } }

    /// Fills the rest of the last 64 KB with zeros.
    func fillBlock() throws { try appendZeros(-position & (Self.blockSize - 1)) }

    /// Fills the last 64 KB, writes everything and waits for the hashes.
    func finish() throws {
        try fillBlock()
        if part.used > 0 { try send() }
        while !waiting.isEmpty { try takeHashes() }
    }

    private func send() throws {
        let part = part
        part.hashes = autoreleasepool { workers.start { Self.hash(part) } }
        try target.write(start + position - part.used, part.data, offset: 0, count: part.used)
        waiting.append(part)
        if waiting.count > workers.threads { try takeHashes() }
        self.part = free.popLast() ?? Part()
        self.part.used = 0
    }

    private func takeHashes() throws {
        let part = waiting.removeFirst()
        let hashes = try part.hashes!.await()
        for i in hashes.checksums.indices { digests.add(hashes.digests, offset: i * Sha3.size) }
        checksums += hashes.checksums
        part.hashes = nil
        free.append(part)
    }

    private static func hash(_ part: Part) -> Hashes {
        var hashes = Hashes()
        for block in stride(from: 0, to: part.used, by: blockSize) {
            hashes.digests += Sha3.hash(part.data, offset: block, count: blockSize)
            hashes.checksums.append(UInt32(truncatingIfNeeded: Crc32C.of(part.data, offset: block, count: blockSize)))
        }
        return hashes
    }

    /// Stops when the packed inner image gets too large for the format.
    static func checkSize(_ bytes: Int) throws {
        if bytes <= OuterTables.mostBlocks * blockSize { return }
        throw UserException(t(mark("LibProsperoPkg", "The files are too large for a package. The limit is {0} GiB."), (OuterTables.mostBlocks * blockSize) >> 30))
    }
}
