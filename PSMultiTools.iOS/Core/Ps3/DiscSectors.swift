import Foundation

/// Where the files of a CD are inside of its image. Images of CDs often contain complete sectors with their checksums, for example 2352 bytes in BIN files.
struct SectorLayout: Equatable {
    static let data = 2048
    private static let readAtOnce = 1 << 20

    /// Bytes of one sector.
    let size: Int
    /// First of the 2048 bytes that belong to files.
    let start: Int

    /// Reads only the bytes that belong to files. Fails when the image ends before.
    func read(_ source: RandomSource, _ sector: Int, _ count: Int, _ target: inout [UInt8], _ offset: Int) throws {
        if size == Self.data { return try source.readFully(sector * Self.data, &target, offset: offset, count: count * Self.data) }
        let step = min(count, Self.readAtOnce / size)
        var raw = bytes(step * size)
        var done = 0
        while done < count {
            let part = min(step, count - done)
            // What stands behind the files in the last sector may be missing.
            try source.readFully((sector + done) * size, &raw, count: (part - 1) * size + start + Self.data)
            for i in 0..<part { target.put(offset + (done + i) * Self.data, raw, from: i * size + start, count: Self.data) }
            done += part
        }
    }

    /// Usual CD sectors of the PS1: 2352 bytes, with the files behind 16 bytes for the position and 8 bytes for the kind of the sector.
    static let usual = SectorLayout(size: 2352, start: 24)

    /// The most common ones first. 2448 has the subchannels behind each sector, 2336 has no position, 2340 and 2368 come from old programs.
    private static let known = [
        usual, SectorLayout(size: 2048, start: 0), SectorLayout(size: 2352, start: 16), SectorLayout(size: 2336, start: 8), SectorLayout(size: 2448, start: 24),
        SectorLayout(size: 2448, start: 16), SectorLayout(size: 2340, start: 12), SectorLayout(size: 2340, start: 4), SectorLayout(size: 2368, start: 24),
        SectorLayout(size: 2368, start: 16), SectorLayout(size: 2328, start: 0),
    ]
    private static let mark: [UInt8] = [1] + "CD001".utf8Bytes

    /// Looks for the description of the disc in sector 16. Discs without one, for example with music only, get the usual layout.
    static func of(_ source: RandomSource) throws -> SectorLayout { try known.first { try source.readUpTo(16 * $0.size + $0.start, mark.count) == mark } ?? usual }
}

/// The regions of a PS3 disc that are not encrypted: the file system, the files that are the same on all discs and the update. The first sector lists them.
struct PlainRegions {
    private static let most = (Ps3Iso.sectorSize - 8) / 8
    private let firsts: [Int]
    private let lasts: [Int]

    /// False when all sectors can be read as they are, because only the space between two plain regions is encrypted.
    var hasEncrypted: Bool { firsts.count > 1 }

    /// Nil when the first sector has no such list.
    static func read(_ source: RandomSource) throws -> PlainRegions? {
        let head = try source.readUpTo(0, Ps3Iso.sectorSize)
        guard head.count == Ps3Iso.sectorSize, (1...most).contains(head.u32be(0)) else { return nil }
        let count = head.u32be(0)
        let regions = PlainRegions(firsts: (0..<count).map { head.u32be(8 + 8 * $0) }, lasts: (0..<count).map { head.u32be(12 + 8 * $0) })
        for i in 0..<count where regions.lasts[i] < regions.firsts[i] || (i > 0 && regions.firsts[i] <= regions.lasts[i - 1]) { return nil }
        return regions
    }

    /// Number of sectors from this one on that are all encrypted or all plain, at most `most`.
    func runFrom(_ sector: Int, _ most: Int) -> (count: Int, isPlain: Bool) {
        for i in firsts.indices where sector <= lasts[i] {
            if sector >= firsts[i] { return (min(most, lasts[i] - sector + 1), true) }
            return (min(most, firsts[i] - sector), i == 0)
        }
        return (most, true)
    }
}

/// Decrypts the sectors of a PS3 disc. Each one is encrypted on its own with AES-CBC, and its number is the start value. For one thread at a time.
final class SectorDecrypter {
    private let cipher: AesEcb
    private let regions: PlainRegions

    init(key: [UInt8], regions: PlainRegions) {
        cipher = AesEcb(key: key, decrypt: true)
        self.regions = regions
    }

    /// Decrypts sectors into another place. Plain ones are copied.
    /// - Parameter count: A multiple of the sector size, except at the end of an image that was cut off. The last bytes that are no complete block stay as they are.
    func process(_ first: Int, _ source: UnsafeRawPointer, _ target: UnsafeMutableRawPointer, _ count: Int) {
        let size = Ps3Iso.sectorSize
        var done = 0
        while done < count {
            let sector = first + done / size
            let run = regions.runFrom(sector, (count - done + size - 1) / size)
            let length = min(run.count * size, count - done)
            if run.isPlain { (target + done).copyMemory(from: source + done, byteCount: length) } else { decrypt(sector, source + done, target + done, length) }
            done += length
        }
    }

    /// Decrypts all blocks at once and combines each with the encrypted block before it. This is CBC, but without a new start of the cipher for every sector.
    private func decrypt(_ first: Int, _ source: UnsafeRawPointer, _ target: UnsafeMutableRawPointer, _ count: Int) {
        let whole = count & ~15
        cipher.process(source, whole, target)
        if whole < count { (target + whole).copyMemory(from: source + whole, byteCount: count - whole) }
        var number = first
        var start = 0
        while start < whole {
            let length = min(Ps3Iso.sectorSize, whole - start)
            // Sectors that contain only zeros were never written, so they are not encrypted.
            if isEmpty(source + start, length) { memset(target + start, 0, length) } else { combine(number, source + start, target + start, length) }
            number += 1
            start += length
        }
    }

    private func combine(_ number: Int, _ source: UnsafeRawPointer, _ target: UnsafeMutableRawPointer, _ count: Int) {
        // The start value has the number of the sector in its last four bytes.
        let start = target + 12
        start.storeBytes(of: start.loadUnaligned(as: UInt32.self) ^ UInt32(truncatingIfNeeded: number).bigEndian, as: UInt32.self)
        var at = 16
        while at + 32 <= count {
            let place = target + at
            place.storeBytes(of: place.loadUnaligned(as: SIMD4<UInt64>.self) ^ (source + at - 16).loadUnaligned(as: SIMD4<UInt64>.self), as: SIMD4<UInt64>.self)
            at += 32
        }
        while at < count {
            let place = target + at
            place.storeBytes(of: place.loadUnaligned(as: UInt64.self) ^ (source + at - 16).loadUnaligned(as: UInt64.self), as: UInt64.self)
            at += 8
        }
    }

    /// The count is a multiple of 8. Nearly every sector ends the loop at its first number.
    private func isEmpty(_ data: UnsafeRawPointer, _ count: Int) -> Bool {
        var at = 0
        while at < count {
            if data.loadUnaligned(fromByteOffset: at, as: UInt64.self) != 0 { return false }
            at += 8
        }
        return true
    }
}

/// An encrypted PS3 disc image that is decrypted while it is read. For several threads.
final class EncryptedDisc: RandomSource, @unchecked Sendable {
    /// Most bytes that are decrypted at once.
    private static let pieceSize = 1 << 20

    private let source: RandomSource
    private let regions: PlainRegions
    private let decrypter: SectorDecrypter
    private let lock = Lock()
    private var encrypted: [UInt8] = []
    private var plain: [UInt8] = []

    init(source: RandomSource, key: [UInt8], regions: PlainRegions) {
        self.source = source
        self.regions = regions
        decrypter = SectorDecrypter(key: key, regions: regions)
    }

    /// Returns the image as it is when it is not encrypted.
    static func open(_ source: RandomSource, _ key: [UInt8]) throws -> RandomSource {
        guard source.size >= 17 * Ps3Iso.sectorSize, let regions = try PlainRegions.read(source), regions.hasEncrypted else { return source }
        // Decrypted images keep the list of regions. A program that can be read shows that there is nothing to do.
        return try isReadable(source) ? source : EncryptedDisc(source: source, key: key, regions: regions)
    }

    private static func isReadable(_ source: RandomSource) throws -> Bool {
        do {
            return try Ps3Iso.open("", source.slice(0, source.size)).isEncrypted == false
        } catch is UserException {
            return false
        }
    }

    var size: Int { source.size }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        let size = size
        if position >= size { return -1 }
        let first = position / Ps3Iso.sectorSize
        let inside = position % Ps3Iso.sectorSize
        let wanted = min(count, size - position)
        let run = regions.runFrom(first, (inside + wanted + Ps3Iso.sectorSize - 1) / Ps3Iso.sectorSize)
        let part = min(wanted, run.count * Ps3Iso.sectorSize - inside)
        if run.isPlain { return try source.read(position, buffer, part) }
        return try lock.run { try readEncrypted(first, inside, buffer, min(part, Self.pieceSize - inside)) }
    }

    private func readEncrypted(_ first: Int, _ inside: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        let start = first * Ps3Iso.sectorSize
        // The end of an image that was cut off is not a complete sector.
        let length = min((inside + count + Ps3Iso.sectorSize - 1) / Ps3Iso.sectorSize * Ps3Iso.sectorSize, source.size - start)
        if encrypted.count < length { encrypted = bytes(length) }
        try source.readFully(start, &encrypted, count: length)
        if inside == 0 && count == length {
            encrypted.withUnsafeBytes { decrypter.process(first, $0.baseAddress!, buffer, length) }
            return count
        }
        if plain.count < length { plain = bytes(length) }
        plain.withUnsafeMutableBytes { plain in
            encrypted.withUnsafeBytes { decrypter.process(first, $0.baseAddress!, plain.baseAddress!, length) }
            buffer.copyMemory(from: plain.baseAddress! + inside, byteCount: count)
        }
        return count
    }

    func close() { source.close() }
}
