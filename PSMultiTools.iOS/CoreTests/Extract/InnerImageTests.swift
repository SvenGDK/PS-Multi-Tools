import XCTest
@testable import Core

final class InnerImageTests: XCTestCase {
    private let works = Pool { KrakenWork() }

    /// The inner image and the block table of a package that is not encrypted.
    private struct Parts {
        let image: [UInt8]
        let table: [UInt8]

        init(_ package: [UInt8]) throws {
            let size = package.i64le(0x18)
            let stored = ImageRange(image: MemorySource(package), start: 0x10000, size: size)
            let place = package.i64le(0x20) - 0x10000
            let outer: RandomSource = place > 0 ? OuterImage(source: stored, size: size, superblock: place / 0x10000, keys: nil, digests: nil) : stored
            let superblock = try PfsSuperblock.read(outer, place, PfsSuperblock.ps5)
            let tree = try PfsImage.read(outer, superblock, Operation(), place: place, layout: place > 0 ? .firstBlock : .blocks)
            image = try tree.file("pfs_image.dat")!.open(outer).readWhole()
            table = try tree.file("naps_pkg_layout.dat")!.open(outer).readWhole()
        }
    }

    private func open(_ image: [UInt8], _ table: [UInt8]) throws -> InnerImage {
        try InnerImage(image: MemorySource(image), table: BlockTable.read(MemorySource(table)), works: works, operation: Operation())
    }

    private func messageOf<R>(line: UInt = #line, _ action: () throws -> R) -> String {
        var message = ""
        XCTAssertThrowsError(try action(), line: line) {
            XCTAssertTrue($0 is DamagedImageException, "\($0)", line: line)
            message = describe($0)
        }
        return message
    }

    private func messageOf(_ table: [UInt8], line: UInt = #line) -> String { messageOf(line: line) { try BlockTable.read(MemorySource(table)) } }

    func testReadsPartsOfFiles() throws {
        let parts = try Parts(TestPackages.ps5App)
        let inner = try open(parts.image, parts.table)
        let expected = TestPackages.list("ps5-app")
        var random = JavaRandom(9)
        for file in inner.tree.files {
            let content = try inner.open(file)
            let data = try content.readWhole()
            XCTAssertTrue(expected.contains("\(TestPackages.hash(data)) \(file.size) \(file.path)"), file.path)
            var buffer = bytes(data.count + 3)
            for _ in 0..<(data.isEmpty ? 0 : 20) {
                let position = random.nextInt(data.count)
                let count = 1 + random.nextInt(data.count - position)
                try content.readFully(position, &buffer, offset: 3, count: count)
                XCTAssertTrue(buffer[3..<3 + count] == data[position..<position + count], file.path)
            }
            XCTAssertEqual(try content.read(file.size, &buffer, offset: 0, count: 1), -1)
        }
    }

    func testRestoresTheOrderOfTheBytes() throws {
        let parts = try Parts(TestPackages.ps5App)
        let table = try BlockTable.read(MemorySource(parts.table))
        XCTAssertFalse(table.isOld)
        let inner = try open(parts.image, parts.table)
        let file = try XCTUnwrap(inner.tree.files.first { $0.name == "blocks and one.bin" })
        let plain = try inner.open(file).readWhole()
        XCTAssertEqual(plain.count, 0x40001)

        for pattern in [1, 4, 6, 12] {
            let changed = try open(parts.image, withPattern(parts.table, table.find(file.start), pattern))
            let expected = restored(plain.part(0, 0x40000), pattern) + plain[0x40000...]
            XCTAssertTrue(try changed.open(changed.tree.file(file.path)!).readWhole() == expected, "\(pattern)")
        }
        // The table has to describe the pattern, and in the known way.
        var changed = withPattern(parts.table, 3, 12)
        changed[16 + (parts.table.i64le(8) & 0xFFFFFF) * 8 + 11 * 8] += 1
        XCTAssertEqual(messageOf(changed), "The block table (naps_pkg_layout.dat) cannot be read: it has blocks with the unknown pattern 12.")
        XCTAssertEqual(messageOf(withPattern(parts.table, 3, 13)), "The block table (naps_pkg_layout.dat) cannot be read: it has blocks with the unknown pattern 13.")
    }

    /// Adds the descriptions of all patterns to a table and gives one block a pattern.
    private func withPattern(_ table: [UInt8], _ block: Int, _ pattern: Int) -> [UInt8] {
        var patterns = bytes(12 * 8)
        for i in 1...12 { for (j, part) in ByteOrders.partsOf(i).enumerated() { patterns[(i - 1) * 8 + j] = UInt8(part) } }
        let at = 16 + (table.i64le(8) & 0xFFFFFF) * 8
        var result = Array(table[0..<at]) + patterns + Array(table[at...])
        result.putI64le(0, result.i64le(0) | 12 << 28)
        let starts = table.i64le(0) & 0xFFFFFF + 1
        let units = table.i64le(0) >> 32
        var record = (at + patterns.count + starts * 6 + (units / 8 + 1) * 10 + 7) / 8 * 8
        var number = -1
        while true {
            if result.i64le(record) & 1 << 18 == 0 {
                number += 1
                if number == block { break }
            }
            record += 9
        }
        result[record + 8] = UInt8(pattern << 4)
        return result
    }

    func testReadsOldTables() throws {
        let parts = try Parts(TestPackages.ps5Old)
        let table = try BlockTable.read(MemorySource(parts.table))
        XCTAssertTrue(table.isOld)
        XCTAssertEqual(table.count, 14)
        // A stored file in one record, and a packed one whose further blocks are missing.
        XCTAssertTrue(table.hasPart(352_848, 270_000))
        XCTAssertFalse(table.hasPart(352_848, 270_001))
        XCTAssertFalse(table.hasPart(52_848, 300_000))
        let inner = try open(parts.image, parts.table)
        assertThrows(UnreadableFileException.self) { try inner.open(inner.tree.file("level/one/map.bin")!) }
        let packed = try inner.open(inner.tree.file("level/two/b.txt")!)
        assertThrows(UnreadableFileException.self) { try packed.readWhole() }
        XCTAssertEqual(try inner.open(inner.tree.file("level/two/c.txt")!).readWhole().count, 200_000)
    }

    func testTellsWhatIsWrongWithATable() throws {
        let parts = try Parts(TestPackages.ps5App)
        let good = parts.table
        func changed(_ change: (inout [UInt8]) -> Void) -> [UInt8] {
            var table = good
            change(&table)
            return table
        }
        let text = "The block table (naps_pkg_layout.dat) cannot be read: "
        let starts = 16 + (good.i64le(8) & 0xFFFFFF) * 8
        XCTAssertEqual(messageOf(good.part(0, 15)), text + "it is too short.")
        XCTAssertEqual(messageOf(changed { $0[2] = 9 }), text + "its header does not fit to its size.")
        XCTAssertEqual(messageOf(changed { $0.put(0, bytes(3)) }), text + "its header does not fit to its size.")
        XCTAssertEqual(messageOf(changed { $0[10] = 1 }), text + "its header does not fit to its size.")
        XCTAssertEqual(messageOf(changed { $0[starts + 4] = 1 }), text + "the starts of its files are not in order.")
        XCTAssertEqual(messageOf(good.part(0, good.count - 40)), text + "its records do not fit to its files.")
        XCTAssertEqual(messageOf(changed { $0[starts + 6] += 1 }), text + "its records do not fit to its files.")

        // A place behind the end of the image is only a problem of its file.
        let inner = try open(parts.image, good)
        let table = try BlockTable.read(MemorySource(good))
        let last = try XCTUnwrap(inner.tree.files.filter { $0.size > 0 }.max { $0.start < $1.start })
        let short = parts.image.part(0, table.place(table.find(last.start)) + 5)
        XCTAssertEqual(messageOf { try open(short, good) }, "The file system of the package is damaged. The package is damaged or not complete.")
        var image = parts.image
        image.put(table.place(table.find(inner.tree.file("data/text.txt")!.start)), [UInt8](repeating: 0xFF, count: 20))
        let damaged = try open(image, good)
        XCTAssertEqual(messageOf { try damaged.open(damaged.tree.file("data/text.txt")!).readWhole() }, "'data/text.txt' is damaged. A packed block is damaged.")
        XCTAssertEqual(try damaged.open(damaged.tree.file("data/random.bin")!).readWhole().count, 330_001)
    }

    func testNeverFailsInAnUnclearWayWhenATableIsDamaged() throws {
        var random = JavaRandom(6)
        for package in [TestPackages.ps5App, TestPackages.ps5Old] {
            let parts = try Parts(package)
            for _ in 0..<1500 {
                var table = parts.table
                for _ in 0..<1 + random.nextInt(3) { table[random.nextInt(table.count)] = UInt8(random.nextInt(256)) }
                do {
                    let inner = try open(parts.image, table)
                    let file = inner.tree.files[random.nextInt(inner.tree.files.count)]
                    _ = try inner.open(file).readWhole()
                } catch where error is DamagedImageException || error is UnreadableFileException {
                    // The messages are checked above, or written where the names of all files are known.
                }
            }
        }
    }
}
