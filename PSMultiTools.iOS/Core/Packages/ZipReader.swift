import Foundation

/// A file or folder of a ZIP archive. The name of a folder ends with a slash.
struct ZipItem {
    let name: String
    let size: Int
    let storedSize: Int
    let crc: Int
    let method: Int
    let headerOffset: Int

    var isFolder: Bool { name.isEmpty || name.hasSuffix("/") || name.hasSuffix("\\") }
}

/// Reads the ZIP archive behind the container of a package.
final class ZipReader {
    /// Size of an archive without files.
    static let smallest = 22

    private static let endMagic = 0x0605_4B50
    private static let locatorMagic = 0x0706_4B50
    private static let locatorSize = 20
    private static let largeEndMagic = 0x0606_4B50
    private static let largeEndSize = 56
    private static let itemMagic = 0x0201_4B50
    private static let itemSize = 46
    private static let localMagic = 0x0403_4B50
    private static let localSize = 30
    private static let large = 0xFFFF_FFFF
    private static let largeNumbers = 1
    private static let maxDirectory = 64 << 20
    private static let maxInMemory = 128 << 20
    /// No file is larger. With this limit, the sizes of all files together always fit into a number, whatever a damaged archive says.
    private static let largest = 1 << 42
    private static let stored = 0
    private static let deflated = 8

    private let source: RandomSource
    let items: [ZipItem]

    init(source: RandomSource) throws {
        self.source = source
        let end = try Self.findEnd(source)
        var count = end.u16le(10)
        var length = end.u32le(12)
        var offset = end.u32le(16)
        if count == 0xFFFF || length == Self.large || offset == Self.large, let large = try Self.readLargeEnd(source, source.size - end.count) {
            count = large.i64le(32)
            length = large.i64le(40)
            offset = large.i64le(48)
        }
        if offset < 0 || length < 0 || length > Self.maxDirectory || offset > source.size - length { throw Ps5Container.incomplete() }
        if count < 0 || count > length / Self.itemSize { throw Ps5Container.incomplete() }
        items = try Self.readDirectory(source.readAt(offset, length), count)
    }

    /// The content of a file. It is not compared with its checksum.
    func open(_ item: ZipItem) throws -> ByteInput {
        if item.headerOffset > source.size - Self.localSize { throw Ps5Container.incomplete() }
        let head = try source.readAt(item.headerOffset, Self.localSize)
        if head.u32le(0) != Self.localMagic { throw Ps5Container.incomplete() }
        let start = item.headerOffset + Self.localSize + head.u16le(26) + head.u16le(28)
        if start > source.size - item.storedSize { throw Ps5Container.incomplete() }
        let content = SourceInput(source, position: start, end: start + item.storedSize)
        switch item.method {
        case Self.stored: return content
        case Self.deflated: return UnpackedInput(content)
        default: throw Ps5Container.incomplete()
        }
    }

    /// The content of a small file.
    func read(_ item: ZipItem) throws -> [UInt8] {
        if item.size > Self.maxInMemory { throw Ps5Container.incomplete() }
        return try use(open(item)) { content in
            let data = try content.readUpTo(item.size)
            if data.count < item.size { throw Ps5Container.incomplete() }
            return data
        }
    }

    /// The record at the end of the archive with everything behind it.
    private static func findEnd(_ source: RandomSource) throws -> [UInt8] {
        let count = min(source.size, smallest + 0xFFFF)
        let tail = try source.readAt(source.size - count, count)
        for i in stride(from: count - smallest, through: 0, by: -1) where tail.u32le(i) == endMagic { return tail.part(i, count - i) }
        throw Ps5Container.incomplete()
    }

    /// Large archives have a second record with larger numbers. A locator in front of the first one has its place.
    private static func readLargeEnd(_ source: RandomSource, _ end: Int) throws -> [UInt8]? {
        if end < locatorSize { return nil }
        let locator = try source.readAt(end - locatorSize, locatorSize)
        let place = locator.i64le(8)
        if locator.u32le(0) != locatorMagic || place < 0 || place > end - largeEndSize { return nil }
        let record = try source.readAt(place, largeEndSize)
        return record.u32le(0) == largeEndMagic ? record : nil
    }

    private static func readDirectory(_ data: [UInt8], _ count: Int) throws -> [ZipItem] {
        var list: [ZipItem] = []
        list.reserveCapacity(count)
        var at = 0
        for _ in 0..<count {
            if at > data.count - itemSize || data.u32le(at) != itemMagic { throw Ps5Container.incomplete() }
            let nameSize = data.u16le(at + 28)
            let extraSize = data.u16le(at + 30)
            let next = at + itemSize + nameSize + extraSize + data.u16le(at + 32)
            if next > data.count { throw Ps5Container.incomplete() }
            var numbers = [data.u32le(at + 24), data.u32le(at + 20), data.u32le(at + 42)]
            readLargeNumbers(data, at + itemSize + nameSize, extraSize, &numbers)
            if numbers.contains(where: { $0 < 0 || $0 > largest }) { throw Ps5Container.incomplete() }
            let name = data.text(at + itemSize, nameSize)
            list.append(ZipItem(name: name, size: numbers[0], storedSize: numbers[1], crc: data.u32le(at + 16), method: data.u16le(at + 10), headerOffset: numbers[2]))
            at = next
        }
        return list
    }

    /// Numbers that need more than four bytes are in an extra block. Only the ones without room are there, in a fixed order.
    private static func readLargeNumbers(_ data: [UInt8], _ start: Int, _ size: Int, _ numbers: inout [Int]) {
        var at = start
        let end = start + size
        while at + 4 <= end {
            let next = at + 4 + data.u16le(at + 2)
            if data.u16le(at) == largeNumbers {
                var place = at + 4
                for i in numbers.indices where numbers[i] == large && place + 8 <= min(end, next) {
                    numbers[i] = data.i64le(place)
                    place += 8
                }
                return
            }
            at = next
        }
    }
}

/// Unpacks a file and has the same error for all kinds of damaged data.
private final class UnpackedInput: ByteInput {
    private let input: InflaterInput

    init(_ input: ByteInput) { self.input = InflaterInput(input, inflater: Inflater(raw: true)) }

    override func read(_ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        do {
            return try input.read(buffer, count)
        } catch is DataFormatException {
            throw Ps5Container.incomplete()
        }
    }

    override func close() { input.close() }
}
