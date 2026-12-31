import Foundation

/// Formats of compressed disc images.
enum CompressedIsoFormat: Hashable, CaseIterable {
    /// CSO version 1, for the PSP and all emulators.
    case cso

    /// CSO version 2: each block uses deflate or LZ4.
    case cso2

    /// ZSO: LZ4, faster to read than CSO.
    case zso

    /// DAX, an old PSP format. Only for reading.
    case dax

    var label: String {
        switch self {
        case .cso, .cso2: return "CSO"
        case .zso: return "ZSO"
        case .dax: return "DAX"
        }
    }

    /// The end of the file name with point.
    var ending: String { "." + label.lowercased() }
}

/// CSO (version 1 and 2), ZSO or DAX file as source of the original image.
final class CompressedIsoSource: RandomSource, @unchecked Sendable {
    /// Where the compressed bytes of a block are and how they are compressed.
    struct StoredBlock {
        let number: Int
        let offset: Int
        let length: Int
        let method: BlockMethod
    }

    enum BlockMethod {
        case none
        case deflate
        case zlib
        case lz4
    }

    static let headerSize = 0x18
    static let maxBlockSize = 0x40000

    /// Bit in the table for blocks that are not compressed (version 1) or use LZ4 (version 2).
    static let flag = 0x8000_0000
    private static let daxHeaderSize = 0x20
    private static let daxBlockSize = 0x2000
    private static let readAhead = 1 << 16
    private static let mostAhead = 1 << 20

    let format: CompressedIsoFormat

    /// Bytes of the original image in one compressed block.
    let blockSize: Int

    /// Size of the original image.
    let size: Int

    private let source: RandomSource
    /// Size of the compressed file. The system needs longer to tell it than a block takes, so it is only asked once.
    private let sourceSize: Int
    private let ownsSource: Bool
    private let shift: Int
    private let table: PagedNumbers
    private let daxSizes: [UInt8]
    private let daxPlain: [Bool]

    private let lock = Lock()
    private let inflaters = InflaterPair()
    private var block: [UInt8]
    private var current = -1
    private var window: [UInt8] = []
    private var windowStart = 0
    private var windowSize = 0

    init(source: RandomSource, ownsSource: Bool = true) throws {
        self.source = source
        self.ownsSource = ownsSource
        sourceSize = source.size
        let head = try source.readUpTo(0, Self.daxHeaderSize)
        if !Self.isCompressed(head) || head.count < Self.headerSize { throw UserException(t("This is not a CSO, ZSO or DAX file.")) }
        if head.hasAt(0, "DAX") {
            if head.count < Self.daxHeaderSize { throw EOFException() }
            format = .dax
            size = head.u32le(4)
            blockSize = Self.daxBlockSize
            shift = 0
            let version = head.u32le(8)
            let areas = head.u32le(12)
            if version > 1 { throw UserException(t("DAX version {0} is not supported.", version)) }
            if size == 0 { throw UserException(t("The header of the compressed image is damaged.")) }
            let frames = (size + Self.daxBlockSize - 1) / Self.daxBlockSize
            table = PagedNumbers(source, Self.daxHeaderSize, frames)
            daxSizes = try source.readAt(Self.daxHeaderSize + 4 * frames, 2 * frames)
            if version == 1 && areas > frames { throw Self.damaged(0) }
            daxPlain = version == 1 && areas > 0 ? Self.plainFrames(try source.readAt(Self.daxHeaderSize + 6 * frames, areas * 8), frames) : []
        } else {
            let version = head.u8(0x14)
            format = head.hasAt(0, "Z") ? .zso : version == 2 ? .cso2 : .cso
            size = head.i64le(8)
            blockSize = head.u32le(0x10)
            shift = head.u8(0x15)
            if version > 2 { throw UserException(t("CSO version {0} is not supported.", version)) }
            if !(0x200...Self.maxBlockSize).contains(blockSize) || size <= 0 || shift > 20 { throw UserException(t("The header of the compressed image is damaged.")) }
            // The size of the header is not reliable. Many programs write 0, the table always follows at 0x18.
            table = PagedNumbers(source, Self.headerSize, (size - 1) / blockSize + 2)
            if table.end > sourceSize { throw UserException(t("The compressed image is incomplete.")) }
            daxSizes = []
            daxPlain = []
        }
        block = bytes(blockSize)
    }

    var blockCount: Int { (size - 1) / blockSize + 1 }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        return try lock.run {
            let wanted = min(count, size - position)
            var done = 0
            while done < wanted {
                let number = (position + done) / blockSize
                let inside = (position + done) % blockSize
                let part = min(wanted - done, sizeOf(number) - inside)
                do {
                    if number != current {
                        if part == sizeOf(number) {
                            try load(number, buffer + done, wanted - done)
                            done += part
                            continue
                        }
                        current = -1
                        try loadBlock(number, wanted - done)
                        current = number
                    }
                } catch {
                    // The good blocks before a damaged one can still be used.
                    if done > 0 { return done }
                    throw error
                }
                block.withUnsafeBytes { (buffer + done).copyMemory(from: $0.baseAddress! + inside, byteCount: part) }
                done += part
            }
            return done
        }
    }

    func close() {
        lock.run { inflaters.close() }
        if ownsSource { source.close() }
    }

    /// Bytes of the original image in a block. Only the last one can be shorter.
    func sizeOf(_ number: Int) -> Int { min(blockSize, size - number * blockSize) }

    /// Where a block is stored and how it is compressed. Not for several threads at the same time.
    func locate(_ number: Int) throws -> StoredBlock {
        let entry = try table.number(number)
        if format == .dax {
            return StoredBlock(number: number, offset: entry, length: daxSizes.u16le(2 * number), method: !daxPlain.isEmpty && daxPlain[number] ? .none : .zlib)
        }
        let start = (entry & ~Self.flag) << shift
        let end = (try table.number(number + 1) & ~Self.flag) << shift
        let isMarked = entry & Self.flag != 0
        let length = end - start
        // Alignment can make a block longer than its data, never longer than twice the original.
        if length < 0 || length > blockSize * 2 + 1 << shift { throw Self.damaged(number) }
        let method: BlockMethod
        if format == .cso2 {
            method = length >= blockSize ? .none : isMarked ? .lz4 : .deflate
        } else {
            method = isMarked ? .none : format == .zso ? .lz4 : .deflate
        }
        // The last block may end at the end of the file, before the length that the table names.
        let stored = method == .none ? sizeOf(number) : min(length, blockSize * 2 + 1024)
        return StoredBlock(number: number, offset: start, length: min(stored, max(0, sourceSize - start)), method: method)
    }

    /// Decompresses one block. The target has room for it. Can be used from several threads, each with its own inflaters.
    func decompress(_ place: StoredBlock, _ data: [UInt8], _ offset: Int, _ target: UnsafeMutableRawPointer, _ inflaters: InflaterPair) throws {
        precondition(offset >= 0 && place.length >= 0 && offset + place.length <= data.count)
        let wanted = sizeOf(place.number)
        let written: Int
        do {
            switch place.method {
            case .none:
                written = min(wanted, place.length)
                data.withUnsafeBytes { if let start = $0.baseAddress { memcpy(target, start + offset, written) } }
            case .lz4:
                written = try data.withUnsafeBufferPointer {
                    guard let start = $0.baseAddress else { return 0 }
                    return try Lz4Block.decompress(start + offset, place.length, target.assumingMemoryBound(to: UInt8.self), wanted)
                }
            case .deflate, .zlib:
                written = try inflaters.inflate(place.method == .zlib, data, offset, place.length, target, wanted)
            }
        } catch let error where error is FormatException || error is DataFormatException {
            throw Self.damaged(place.number)
        }
        if written < wanted { throw Self.damaged(place.number) }
    }

    private func loadBlock(_ number: Int, _ expected: Int) throws { try block.withUnsafeMutableBytes { try load(number, $0.baseAddress!, expected) } }

    /// Loads a block and reads ahead, because blocks are small and every access to a USB drive takes its time.
    private func load(_ number: Int, _ target: UnsafeMutableRawPointer, _ expected: Int) throws {
        let place = try locate(number)
        if place.offset < windowStart || place.offset + place.length > windowStart + windowSize {
            let count = min(max(place.length, min(max(expected, Self.readAhead), Self.mostAhead)), max(place.length, sourceSize - place.offset))
            windowSize = 0
            if window.count < count { window = bytes(count) }
            try source.readFully(place.offset, &window, offset: 0, count: count)
            windowStart = place.offset
            windowSize = count
        }
        try decompress(place, window, place.offset - windowStart, target, inflaters)
    }

    /// True when the first bytes belong to a CSO, ZSO or DAX file.
    static func isCompressed(_ head: [UInt8]) -> Bool { head.hasAt(0, "CISO") || head.hasAt(0, "ZISO") || head.hasAt(0, "DAX\0") }

    /// The frames that are not compressed. The ranges name their first frame and their number of frames.
    private static func plainFrames(_ ranges: [UInt8], _ frames: Int) -> [Bool] {
        var changes = [Int](repeating: 0, count: frames + 1)
        for i in stride(from: 0, to: ranges.count, by: 8) {
            let first = ranges.u32le(i)
            if first >= frames { continue }
            changes[first] += 1
            changes[min(frames, first + ranges.u32le(i + 4))] -= 1
        }
        var open = 0
        return (0..<frames).map { i in
            open += changes[i]
            return open > 0
        }
    }

    private static func damaged(_ number: Int) -> FormatException { FormatException(t("The compressed image is damaged in block {0}.", number)) }
}

/// Decompresses deflate data, with and without the zlib header. Not for several threads at the same time.
final class InflaterPair: Closeable {
    private var plain: Inflater?
    private var withHeader: Inflater?

    /// Returns the number of bytes, which is lower than wanted when the data ends early.
    func inflate(_ hasHeader: Bool, _ source: [UInt8], _ offset: Int, _ count: Int, _ target: UnsafeMutableRawPointer, _ wanted: Int) throws -> Int {
        let inflater = (hasHeader ? withHeader : plain) ?? Inflater(raw: !hasHeader)
        if hasHeader { withHeader = inflater } else { plain = inflater }
        inflater.reset()
        inflater.setInput(source, offset: offset, count: count)
        // Without this the list would be copied when somebody changes it.
        defer { inflater.setInput([]) }
        var done = 0
        var isPadded = false
        while done < wanted {
            let part = try inflater.inflate(target + done, wanted - done)
            done += part
            if part > 0 { continue }
            if inflater.isFinished || !inflater.needsInput || isPadded { break }
            // Without the header the library may ask for one more byte behind the data.
            inflater.setInput([0])
            isPadded = true
        }
        // zlib data ends with a checksum, which is only compared at its end. The last block can have more data than the image needs.
        if hasHeader && done == wanted && !inflater.isFinished {
            var rest = bytes(1024)
            while try inflater.inflate(&rest) > 0 {}
        }
        return done
    }

    func close() {
        plain?.close()
        withHeader?.close()
        plain = nil
        withHeader = nil
    }
}

extension CompressedIsoSource {
    /// A long list of 32-bit numbers in a file. Only the part in use is in memory. Not for several threads at the same time.
    fileprivate final class PagedNumbers {
        private static let pageNumbers = 1 << 15
        private static let mostPages = 4

        private let source: RandomSource
        private let offset: Int
        private let count: Int
        /// The page that was used last stands at the end.
        private var pages: [(index: Int, data: [UInt8])] = []

        init(_ source: RandomSource, _ offset: Int, _ count: Int) {
            self.source = source
            self.offset = offset
            self.count = count
        }

        /// Position behind the list.
        var end: Int { offset + 4 * count }

        func number(_ index: Int) throws -> Int {
            if index < 0 || index >= count { throw EOFException() }
            let page = index / Self.pageNumbers
            if pages.last?.index != page { try load(page) }
            return pages[pages.count - 1].data.u32le(index % Self.pageNumbers * 4)
        }

        private func load(_ page: Int) throws {
            if let known = pages.firstIndex(where: { $0.index == page }) {
                pages.append(pages.remove(at: known))
                return
            }
            let start = page * Self.pageNumbers
            let data = try source.readAt(offset + 4 * start, 4 * min(Self.pageNumbers, count - start))
            if pages.count >= Self.mostPages { pages.removeFirst() }
            pages.append((page, data))
        }
    }
}
