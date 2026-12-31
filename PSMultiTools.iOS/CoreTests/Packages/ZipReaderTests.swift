import XCTest
@testable import Core

final class ZipReaderTests: XCTestCase {
    /// Bytes with numbers of several sizes, the lowest byte first.
    private struct Record {
        var data: [UInt8] = []

        mutating func add(_ size: Int, _ values: Int...) {
            for value in values { for i in 0..<size { data.append(UInt8(truncatingIfNeeded: value >> (i * 8))) } }
        }
    }

    /// Writes archives in both forms: with the usual records, or with the ones for large files.
    private struct Archive {
        var isLarge = false
        /// Text behind the last record.
        var comment = ""
        /// A size that stands in the list in place of the real one.
        var wrongSize: Int?

        func build(_ files: [(name: String, data: [UInt8], isPacked: Bool)]) -> [UInt8] {
            var out = Record()
            var list = Record()
            for (name, data, isPacked) in files {
                let place = out.data.count
                let content = isPacked ? Zlib.pack(data, raw: true) : data
                let method = isPacked ? 8 : 0
                let name = name.utf8Bytes
                out.add(4, 0x0403_4B50)
                out.add(2, 20, 0, method, 0, 0)
                out.add(4, crc32(data), content.count, data.count)
                out.add(2, name.count, 3)
                out.data += name
                out.data += bytes(3)
                out.data += content

                // The block with the large numbers comes behind another one.
                var extra = Record()
                if isLarge {
                    extra.add(2, 0x5455, 1)
                    extra.add(1, 9)
                    extra.add(2, 1, 24)
                    extra.add(8, wrongSize ?? data.count, content.count, place)
                }
                let none = 0xFFFF_FFFF
                list.add(4, 0x0201_4B50)
                list.add(2, 45, 45, 0, method, 0, 0)
                list.add(4, crc32(data), isLarge ? none : content.count, isLarge ? none : wrongSize ?? data.count)
                list.add(2, name.count, extra.data.count, 2, 0, 0)
                list.add(4, 0, isLarge ? none : place)
                list.data += name
                list.data += extra.data
                list.add(2, 0x0707)
            }
            let place = out.data.count
            out.data += list.data
            if isLarge {
                let record = out.data.count
                out.add(4, 0x0606_4B50)
                out.add(8, 44)
                out.add(4, 45, 0, 0)
                out.add(8, files.count, files.count, list.data.count, place)
                out.add(4, 0x0706_4B50, 0)
                out.add(8, record)
                out.add(4, 1)
            }
            out.add(4, 0x0605_4B50, 0)
            out.add(2, isLarge ? 0xFFFF : files.count, isLarge ? 0xFFFF : files.count)
            out.add(4, isLarge ? 0xFFFF_FFFF : list.data.count, isLarge ? 0xFFFF_FFFF : place)
            out.add(2, comment.utf8.count)
            return out.data + comment.utf8Bytes
        }
    }

    private static let message = "The package is damaged or not complete."
    private let files: [(name: String, data: [UInt8], isPacked: Bool)] = [
        ("folder/", [UInt8](), false), ("folder/\u{E4}\u{6E2C}.txt", "Text".utf8Bytes, false),
        ("folder/noise.bin", noise(200_000), true), ("zeros.bin", bytes(300_000), true),
    ]

    func testReadsArchivesInBothForms() throws {
        for isLarge in [false, true] {
            for comment in ["", "A comment", String(repeating: "x", count: 0xFFFF)] {
                let archive = try ZipReader(source: MemorySource(Archive(isLarge: isLarge, comment: comment).build(files)))
                XCTAssertEqual(files.map(\.0), archive.items.map(\.name))
                XCTAssertEqual([true, false, false, false], archive.items.map(\.isFolder))
                for (item, file) in zip(archive.items, files) {
                    XCTAssertEqual(file.1.count, item.size)
                    XCTAssertEqual(crc32(file.1), item.crc)
                    XCTAssertEqual(file.1, try archive.read(item), item.name)
                    XCTAssertEqual(file.1, try use(archive.open(item)) { try $0.readAll() }, item.name)
                }
            }
        }
    }

    func testReadsAnEmptyArchive() throws {
        XCTAssertEqual(ZipReader.smallest, Archive().build([]).count)
        XCTAssertEqual(0, try ZipReader(source: MemorySource(Archive().build([]))).items.count)
        for data in [[], bytes(21), bytes(22), bytes(100_000)] { XCTAssertEqual(Self.message, userMessage { try ZipReader(source: MemorySource(data)) }) }
    }

    /// The sum of the sizes of all files has to fit into a number.
    func testRefusesSizesThatNoFileHas() throws {
        for size in [-1, Int.max, Int.min, 1 << 42 + 1] {
            XCTAssertEqual(Self.message, userMessage { try ZipReader(source: MemorySource(Archive(isLarge: true, wrongSize: size).build(files))) }, "\(size)")
        }
        // A size that is only wrong shows up when somebody reads the file.
        let archive = try ZipReader(source: MemorySource(Archive(isLarge: true, wrongSize: 300_001).build(files)))
        for item in archive.items { XCTAssertEqual(Self.message, userMessage { try archive.read(item) }, item.name) }
    }

    func testNoticesDamagedContent() throws {
        let data = Archive().build(files)
        let item = try ZipReader(source: MemorySource(data)).items[2]
        var problems = 0
        for place in stride(from: item.headerOffset + 60, to: item.headerOffset + 60 + item.storedSize, by: 5000) {
            var damaged = data
            damaged.put(place, bytes(20))
            let archive = try ZipReader(source: MemorySource(damaged))
            do {
                // Noise is stored without compression inside of the packed data, so some damage only changes the checksum.
                if try crc32(archive.read(archive.items[2])) != item.crc { problems += 1 }
            } catch let error as FormatException {
                XCTAssertEqual(Self.message, error.message)
                problems += 1
            }
        }
        XCTAssertGreaterThan(problems, 30)
    }
}
