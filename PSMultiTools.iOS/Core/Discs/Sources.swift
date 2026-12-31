import Foundation

/// A piece of an image: where it starts and how long it is. A start of -1 stands for zeros that are not stored.
struct DiscPart: Hashable {
    let offset: Int
    let length: Int
}

/// One or several parts of another source as one. The files of a disc are read this way.
final class PartsSource: RandomSource {
    private let source: RandomSource
    private let parts: [DiscPart]
    private let starts: [Int]
    private let ownsSource: Bool

    init(source: RandomSource, parts: [DiscPart], ownsSource: Bool = false) {
        self.source = source
        // An empty part would have the same start as the next one.
        self.parts = parts.filter { $0.length > 0 }
        starts = self.parts.reduce(into: [0]) { $0.append($0.last! + $1.length) }
        self.ownsSource = ownsSource
    }

    convenience init(source: RandomSource, offset: Int, length: Int, ownsSource: Bool = false) {
        self.init(source: source, parts: [DiscPart(offset: offset, length: length)], ownsSource: ownsSource)
    }

    var size: Int { starts.last! }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        var low = 0
        var high = parts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= position { low = middle } else { high = middle - 1 }
        }
        let part = parts[low]
        let inside = position - starts[low]
        let wanted = min(count, part.length - inside)
        if part.offset < 0 {
            memset(buffer, 0, wanted)
            return wanted
        }
        // The table of a damaged disc can name places behind the end of the image.
        let read = try source.read(part.offset + inside, buffer, wanted)
        if read <= 0 && wanted > 0 { throw EOFException() }
        return read
    }

    func close() {
        if ownsSource { source.close() }
    }
}

/// The user data of raw CD sectors as one source, for example the 2048 bytes inside of each sector of 2352 bytes.
final class SectorSource: RandomSource, @unchecked Sendable {
    private static let readAhead = 32
    private static let mostSectors = 256

    private let source: RandomSource
    private let start: Int
    private let sectors: Int
    private let sectorSize: Int
    private let dataOffset: Int
    private let dataSize: Int
    private let ownsSource: Bool
    private let lock = NSLock()
    private var raw: [UInt8] = []
    private var first = -1
    private var loaded = 0

    /// - Parameters:
    ///   - start: Position of the first sector.
    ///   - sectorSize: Size of a raw sector: 2352, 2448 or 2336.
    ///   - dataOffset: Position of the user data in the sector: 16 for mode 1, 24 for mode 2.
    ///   - dataSize: Number of bytes to take from each sector.
    init(source: RandomSource, start: Int, sectors: Int, sectorSize: Int, dataOffset: Int, dataSize: Int = DiscImage.sectorSize, ownsSource: Bool = false) {
        precondition(dataOffset + dataSize <= sectorSize, "The data does not fit into the sector.")
        self.source = source
        self.start = start
        self.sectors = max(0, sectors)
        self.sectorSize = sectorSize
        self.dataOffset = dataOffset
        self.dataSize = dataSize
        self.ownsSource = ownsSource
    }

    var size: Int { sectors * dataSize }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        lock.lock()
        defer { lock.unlock() }
        let wanted = min(count, size - position)
        var done = 0
        while done < wanted {
            let sector = (position + done) / dataSize
            if first < 0 || sector < first || sector >= first + loaded { try load(sector, ((position + done) % dataSize + wanted - done + dataSize - 1) / dataSize) }
            done += copy(position + done, buffer + done, wanted - done)
        }
        return done
    }

    func close() {
        if ownsSource { source.close() }
    }

    /// Copies the data from a position on, up to the end of the loaded sectors.
    private func copy(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
        let end = min(position + count, (first + loaded) * dataSize)
        return raw.withUnsafeBytes { raw in
            var at = position
            while at < end {
                let sector = at / dataSize
                let inside = at - sector * dataSize
                let part = min(end - at, dataSize - inside)
                memcpy(buffer + (at - position), raw.baseAddress! + ((sector - first) * sectorSize + dataOffset + inside), part)
                at += part
            }
            return end - position
        }
    }

    /// Reads at least some sectors ahead, and more of them for large requests.
    private func load(_ sector: Int, _ needed: Int) throws {
        let count = min(max(needed, Self.readAhead), Self.mostSectors, sectors - sector)
        first = -1
        if raw.count < count * sectorSize { raw = bytes(count * sectorSize) }
        try source.readFully(start + sector * sectorSize, &raw, offset: 0, count: count * sectorSize)
        first = sector
        loaded = count
    }
}

/// Keeps the last blocks of a source in memory. The tables of a disc are read in small pieces, and every access to a USB drive takes its time.
/// Large requests go to the source directly.
final class CachedSource: RandomSource, @unchecked Sendable {
    /// The size does not change. The system takes its time to tell it, and it is needed for every read.
    let size: Int
    private let source: RandomSource
    private let blockSize: Int
    private let mostBlocks: Int
    private let lock = NSLock()
    /// The block that was used last stands at the end.
    private var blocks: [(number: Int, data: [UInt8])] = []

    init(source: RandomSource, blockSize: Int = 1 << 16, mostBlocks: Int = 8) {
        size = source.size
        self.source = source
        self.blockSize = blockSize
        self.mostBlocks = mostBlocks
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count >= blockSize { return try source.read(position, buffer, count) }
        if position >= size { return -1 }
        let number = position / blockSize
        let inside = position - number * blockSize
        // A damaged place next to the wanted bytes does not matter, so they are read alone when the block cannot be loaded.
        guard let block = try block(number), inside < block.count else { return try source.read(position, buffer, count) }
        let part = min(count, block.count - inside)
        block.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + inside, byteCount: part) }
        return part
    }

    /// Forgets everything, after the source was changed.
    func clear() {
        lock.lock()
        blocks.removeAll()
        lock.unlock()
    }

    func close() { source.close() }

    private func block(_ number: Int) throws -> [UInt8]? {
        lock.lock()
        defer { lock.unlock() }
        if let index = blocks.lastIndex(where: { $0.number == number }) {
            if index < blocks.count - 1 { blocks.append(blocks.remove(at: index)) }
            return blocks.last!.data
        }
        guard let data = try load(number) else { return nil }
        if blocks.count >= mostBlocks { blocks.removeFirst() }
        blocks.append((number, data))
        return data
    }

    private func load(_ number: Int) throws -> [UInt8]? {
        do {
            let start = number * blockSize
            return try source.readAt(start, min(blockSize, size - start))
        } catch let error where error is IOException || error is UserException {
            return nil
        }
    }
}

extension Array where Element == StorageFile {
    /// The files one after the other as one source. Closing it closes all of them.
    func openJoined() throws -> RandomSource {
        var open: [RandomSource] = []
        do {
            for file in self { open.append(try file.open()) }
            return open.count == 1 ? open[0] : JoinedSource(open)
        } catch {
            open.forEach { $0.close() }
            throw error
        }
    }
}
