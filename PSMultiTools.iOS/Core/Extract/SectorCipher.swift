import Foundation

/// Decrypts many sectors at once (AES-XTS-128). The cipher of the system has a cost for every call, so the values of all sectors go through it together. One
/// object belongs to one thread at a time.
final class SectorCipher {
    /// Sectors have 4 KB or 64 KB, so a run always has whole ones.
    static let run = 1 << 16
    static let smallestSector = 0x1000

    private let blocks: AesEcb
    private let starts: AesEcb
    private let startValues = Memory(SectorCipher.run / SectorCipher.smallestSector * 16)
    private let mask = Memory(SectorCipher.run)

    init(dataKey: [UInt8], tweakKey: [UInt8]) {
        blocks = AesEcb(key: dataKey, decrypt: true)
        starts = AesEcb(key: tweakKey, decrypt: false)
    }

    /// Decrypts whole sectors. Input and output can be the same memory.
    func decrypt(_ firstSector: Int, _ sectorSize: Int, _ input: UnsafeRawPointer, _ count: Int, _ output: UnsafeMutableRawPointer) {
        precondition(sectorSize >= Self.smallestSector && Self.run % sectorSize == 0 && count % sectorSize == 0)
        var done = 0
        while done < count {
            let part = min(count - done, Self.run)
            fillMask(firstSector + done / sectorSize, sectorSize, part)
            mix(input + done, output + done, part)
            blocks.process(output + done, part, output + done)
            mix(output + done, output + done, part)
            done += part
        }
    }

    /// The first value of a sector is its encrypted number. Every next one is the double of the one in front of it.
    private func fillMask(_ firstSector: Int, _ sectorSize: Int, _ count: Int) {
        let sectors = count / sectorSize
        let values = startValues.start.assumingMemoryBound(to: UInt64.self)
        for i in 0..<sectors {
            values[i * 2] = UInt64(bitPattern: Int64(firstSector + i)).littleEndian
            values[i * 2 + 1] = 0
        }
        starts.process(startValues.start, sectors * 16, startValues.start)
        var next = mask.start.assumingMemoryBound(to: UInt64.self)
        for sector in 0..<sectors {
            var low = UInt64(littleEndian: values[sector * 2])
            var high = UInt64(littleEndian: values[sector * 2 + 1])
            let end = next + sectorSize / 8
            while next != end {
                next[0] = low.littleEndian
                next[1] = high.littleEndian
                let carry = UInt64(bitPattern: Int64(bitPattern: high) >> 63) & 0x87
                high = high << 1 | low >> 63
                low = low << 1 ^ carry
                next += 2
            }
        }
    }

    private func mix(_ input: UnsafeRawPointer, _ output: UnsafeMutableRawPointer, _ count: Int) {
        let mask = UnsafeRawPointer(mask.start)
        var i = 0
        while i < count {
            let value = (input + i).loadUnaligned(as: SIMD8<UInt64>.self) ^ (mask + i).load(as: SIMD8<UInt64>.self)
            (output + i).storeBytes(of: value, as: SIMD8<UInt64>.self)
            i += 64
        }
    }
}

/// An image whose sectors of 4 KB are encrypted one by one. The sectors in front of `firstEncrypted`, the superblock, are readable. Several threads can read at
/// the same time.
final class EncryptedImage: RandomSource {
    static let sectorSize = 0x1000
    private static let atOnce = 1 << 19

    private final class Work {
        let cipher: SectorCipher
        /// For a sector that is only needed in part.
        let sector = Memory(EncryptedImage.sectorSize)

        init(_ dataKey: [UInt8], _ tweakKey: [UInt8]) { cipher = SectorCipher(dataKey: dataKey, tweakKey: tweakKey) }
    }

    private let source: RandomSource
    private let firstEncrypted: Int
    private let works: Pool<Work>

    init(source: RandomSource, dataKey: [UInt8], tweakKey: [UInt8], firstEncrypted: Int) {
        self.source = source
        self.firstEncrypted = firstEncrypted
        works = Pool { Work(dataKey, tweakKey) }
    }

    var size: Int { source.size }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position < 0 { throw EOFException() }
        let size = size
        if position >= size { return -1 }
        let wanted = min(count, size - position)
        try works.use { work in
            var done = 0
            while done < wanted {
                let sector = (position + done) / Self.sectorSize
                let inside = (position + done) % Self.sectorSize
                let part: Int
                if inside == 0 && wanted - done >= Self.sectorSize {
                    // Whole sectors are decrypted where they belong.
                    part = min((wanted - done) / Self.sectorSize * Self.sectorSize, Self.atOnce)
                    try read(work, sector, buffer + done, part)
                } else {
                    part = min(Self.sectorSize - inside, wanted - done)
                    try read(work, sector, work.sector.start, Self.sectorSize)
                    (buffer + done).copyMemory(from: work.sector.start + inside, byteCount: part)
                }
                done += part
            }
        }
        return wanted
    }

    private func read(_ work: Work, _ sector: Int, _ target: UnsafeMutableRawPointer, _ count: Int) throws {
        try source.readPadded(sector * Self.sectorSize, target, count)
        let readable = min(max(firstEncrypted - sector, 0), count / Self.sectorSize)
        let start = readable * Self.sectorSize
        work.cipher.decrypt(sector + readable, Self.sectorSize, target + start, count - start, target + start)
    }
}
