import XCTest
@testable import Core

final class ContainerTests: XCTestCase {
    private let works = Pool { KrakenWork() }

    private func open(_ data: [UInt8]) throws -> KrakenImage { try KrakenImage.open(MemorySource(data), works) }

    private func messageOf<R>(line: UInt = #line, _ action: () throws -> R) -> String {
        var message = ""
        XCTAssertThrowsError(try action(), line: line) {
            XCTAssertTrue($0 is DamagedImageException, "\($0)", line: line)
            message = describe($0)
        }
        return message
    }

    /// A copy with a change.
    private func changed(_ data: [UInt8], _ change: (inout [UInt8]) -> Void) -> [UInt8] {
        var data = data
        change(&data)
        return data
    }

    /// Reads parts of all sizes and compares them.
    private func checkParts(_ expected: [UInt8], _ image: RandomSource, line: UInt = #line) throws {
        var random = JavaRandom(3)
        var buffer = bytes(expected.count + 5)
        for round in 0..<200 {
            let position = random.nextInt(expected.count)
            let count = min(expected.count - position, round % 4 == 0 ? random.nextInt(expected.count) : 1 + random.nextInt(3000))
            try image.readFully(position, &buffer, offset: 5, count: count)
            XCTAssertTrue(buffer[5..<5 + count] == expected[position..<position + count], "\(position) \(count)", line: line)
        }
        XCTAssertEqual(try image.read(expected.count, &buffer, offset: 0, count: 1), -1, line: line)
        assertThrows(EOFException.self, line: line) { try image.read(-1, &buffer, offset: 0, count: 1) }
    }

    func testReadsContainersOfVersion2And3() throws {
        for version in 2...3 {
            let image = try open(TestPackages.container(version))
            let data = try image.readWhole()
            XCTAssertEqual(["\(TestPackages.hash(data)) \(data.count) data"], TestPackages.list("container-\(version)"))
            try checkParts(data, open(TestPackages.container(version)))
        }
    }

    func testRestoresTheOrderOfTheBytes() throws {
        var container = TestPackages.container(3)
        let plain = try open(container).readWhole()
        let table = tableOf(container)
        for pattern in 1...12 {
            // The second block has the usual order.
            for block in [0, 2] { container.putI64le(table + block * 16, container.i64le(table + block * 16) & ~(15 << 44) | pattern << 44) }
            var expected = plain
            for start in [0, 0x80000] { expected.put(start, restored(plain.part(start, min(0x40000, plain.count - start)), pattern)) }
            XCTAssertTrue(try open(container).readWhole() == expected, "pattern \(pattern)")
            if pattern == 6 { try checkParts(expected, open(container)) }
        }
        container.putI64le(table, container.i64le(table) | 15 << 44)
        XCTAssertEqual(messageOf { try open(container) }, "Block 0 in the table of the compression container is damaged.")
    }

    func testRestoresTheOrderOfStoredBlocks() throws {
        // A container with one stored block of 1000 bytes, written by hand.
        let content = TestPackages.random(1000)
        var container = bytes(0x400 + 1000)
        container.putI32le(0, ZlibImage.magic)
        container[4] = 3
        container[6] = 2
        container.putI32le(8, 0x40000)
        container.putI64le(0x18, 1000)
        container[0x48] = 3
        container.putI32le(0x4A, 0x100)
        container.putI32le(0x52, 32)
        container[0x58] = 7
        container.putI32le(0x5A, 0x400)
        container.putI64le(0x100, 5 << 44)
        container.putI64le(0x110, 1000)
        container.putI64le(0x118, 1000)
        container.put(0x400, content)
        let expected = restored(content, 5)
        XCTAssertEqual(try open(container).readWhole(), expected)
        try checkParts(expected, open(container))
    }

    func testTellsWhatIsWrongWithAContainer() throws {
        let good = TestPackages.container(3)
        let old = TestPackages.container(2)
        let table = tableOf(good)
        XCTAssertEqual(messageOf { try open(changed(good) { $0[4] = 1 }) }, "This is not a PFS compression container of version 2 or 3.")
        XCTAssertEqual(messageOf { try open(good.part(0, 80)) }, "This is not a PFS compression container of version 2 or 3.")
        XCTAssertEqual(messageOf { try open(changed(good) { $0.putI32le(8, 0x40001) }) }, "The blocks of the compression container are too large.")
        XCTAssertEqual(messageOf { try open(changed(good) { $0[6] = 0 }) }, "The compression container has no block table.")
        XCTAssertEqual(messageOf { try open(changed(good) { $0.putI64le(0x18, 533_288) }) }, "The blocks of the compression container do not have all of its data.")
        XCTAssertEqual(messageOf { try open(changed(good) { $0.putI64le(0x18, -1) }) }, "The header of the compression container is damaged.")
        XCTAssertEqual(messageOf { try open(changed(old) { $0.putI64le(0x18, 1 << 50) }) }, "The header of the compression container is damaged.")
        let wrongEnd = changed(good) { $0.putI64le(table + 24, $0.i64le(table + 24) - 1) }
        XCTAssertEqual(messageOf { try open(wrongEnd) }, "Block 1 in the table of the compression container is damaged.")

        // The first block starts with its literals.
        let image = try open(changed(good) { $0.put(0x400, [UInt8](repeating: 0xFF, count: 0x20)) })
        XCTAssertEqual(messageOf { try image.readWhole() }, "Block 0 is damaged (Malformed).")
        XCTAssertEqual(try image.readAt(0x80000, 100), try open(good).readAt(0x80000, 100))
    }

    func testNeverFailsInAnUnclearWayWhenAContainerIsDamaged() throws {
        var random = JavaRandom(8)
        var target = bytes(40_000)
        for version in 2...3 {
            var data = TestPackages.container(version)
            let table = version == 2 ? 0x400 : tableOf(data)
            for place in Array(0..<0x88) + Array(table..<table + 64) {
                let good = data[place]
                for _ in 0..<6 {
                    data[place] = UInt8(random.nextInt(256))
                    do {
                        let image = try open(data)
                        if image.size > 0 { _ = try image.read(random.nextInt(min(image.size, 540_000)), &target) }
                    } catch where error is DamagedImageException || error is EOFException {
                        // The messages have been checked above. The size in the header can be wrong, too.
                    }
                }
                data[place] = good
            }
        }
    }

    /// A container with blocks of 64 KB: packed with zlib (p), stored (s), and marked as empty (e).
    private func zlib(_ data: [UInt8], _ kinds: String) -> [UInt8] {
        let blockSize = 0x10000
        let start = 0x400
        var places: [Int] = []
        var container = bytes(start)
        for (i, kind) in kinds.enumerated() {
            places.append(container.count)
            var block = Array(data[i * blockSize..<min((i + 1) * blockSize, data.count)])
            block += bytes(blockSize - block.count)
            container += kind == "p" ? Zlib.pack(block) : kind == "s" ? block : bytes(blockSize + 1)
        }
        places.append(container.count)
        container.putI32le(0, ZlibImage.magic)
        container.putI32le(0x0C, blockSize)
        container.putI64le(0x10, blockSize)
        container.putI64le(0x18, 0x100)
        container.putI64le(0x20, start)
        container.putI64le(0x28, data.count)
        for (i, place) in places.enumerated() { container.putI64le(0x100 + i * 8, place) }
        return container
    }

    func testReadsContainersWithZlibBlocks() throws {
        var data = TestPackages.random(11 * 0x10000 + 777)
        // Packed blocks need something that repeats, and empty ones have only zeros.
        let kinds = "ppsspspeessp"
        for (i, kind) in kinds.enumerated() {
            let end = min((i + 1) * 0x10000, data.count)
            if kind == "p" && i * 0x10000 + 5000 < end { for at in i * 0x10000 + 5000..<end { data[at] = data[at - 4999] } }
            if kind == "e" { data.put(i * 0x10000, bytes(end - i * 0x10000)) }
        }
        let container = zlib(data, kinds)
        XCTAssertTrue(try ZlibImage.openPs5(MemorySource(container)).readWhole() == data)
        try checkParts(data, ZlibImage.openPs5(MemorySource(container)))
        try checkParts(data, ZlibImage.openPs4(MemorySource(container)))

        let damaged = changed(container) { $0.put(0x500, [UInt8](repeating: 0xFF, count: 0x100)) }
        XCTAssertEqual(messageOf { try ZlibImage.openPs5(MemorySource(damaged)).readWhole() }, "The block 0 of the PFSC container is damaged.")
        XCTAssertEqual(userMessage { try ZlibImage.openPs4(MemorySource(damaged)).readWhole() }, "The package is damaged: a block of the image cannot be unpacked.")
        // The last block is cut off.
        XCTAssertEqual(messageOf { try ZlibImage.openPs5(MemorySource(Array(container.dropLast(10)))).readWhole() }, "The block 11 of the PFSC container is damaged.")
    }

    func testLetsTheLastBlockOfAPs4ImageEndEarly() throws {
        // The data of the last block is cut off, together with the end of the image. The rest of the block counts as zeros.
        let data = Array("many small words, ".utf8Bytes.cycled(0x10000)) + "end of the image, ".utf8Bytes.cycled(0x9000)
        var container = zlib(data, "pp")
        container.removeLast(8)
        container.putI64le(0x110, container.count)
        let result = try ZlibImage.openPs4(MemorySource(container)).readWhole()
        XCTAssertTrue(result.starts(with: data[0..<0x10100]))
        container.putI64le(0x110, container.count + 5)
        XCTAssertEqual(userMessage { try ZlibImage.openPs4(MemorySource(container)).readWhole() }, "The package is damaged: a block of the image cannot be unpacked.")
    }

    func testRefusesDamagedHeadersOfContainersWithZlibBlocks() throws {
        let good = zlib(TestPackages.random(0x30000), "sss")
        let damages: [(inout [UInt8]) -> Void] = [
            { $0[0] = 0 }, { $0.putI32le(4, 1) }, { $0.putI32le(0x0C, 0x100_0000) }, { $0.putI32le(0x0C, 0x800) },
            { $0.putI64le(0x18, -8) }, { $0.putI64le(0x18, 1 << 40) }, { $0.putI64le(0x18, Int.max) },
            { $0.putI64le(0x20, 1 << 40) }, { $0.putI64le(0x20, 0x110) }, { $0.putI64le(0x20, Int.min) },
            { $0.putI64le(0x28, -1) }, { $0.putI64le(0x28, Int.max) }, { $0.putI64le(0x28, 1 << 40) },
        ]
        for (i, damage) in damages.enumerated() {
            XCTAssertEqual(messageOf { try ZlibImage.openPs5(MemorySource(changed(good, damage))) }, "The header of the compression container is damaged.", "\(i)")
        }
        assertThrows(DamagedImageException.self) { try ZlibImage.openPs5(MemorySource(good.part(0, 20))) }
        XCTAssertTrue(try ZlibImage.openPs5(MemorySource(good)).readWhole() == TestPackages.random(0x30000))
        // Places inside of the table that go back or that no file has.
        for places in [[0x400, 5], [Int.max - 5, Int.min + 4], [Int.max - 0xFFFF, Int.min], [Int.min, Int.min + 100], [-0x10000, 0], [0x400, Int.max]] {
            let damaged = changed(good) { data in for (i, place) in places.enumerated() { data.putI64le(0x100 + i * 8, place) } }
            let image = try ZlibImage.openPs5(MemorySource(damaged))
            assertThrows(DamagedImageException.self) { try image.readWhole() }
            // More bytes than a block has are the mark of an empty one.
            if places[1] == Int.max { XCTAssertEqual(try image.readAt(0, 100), bytes(100)) } else { assertThrows(DamagedImageException.self) { try image.readAt(0, 100) } }
        }
    }

    /// Place of the block table in a container of version 3.
    private func tableOf(_ container: [UInt8]) -> Int {
        let section = stride(from: 0x48, to: 0x200, by: 16).first { container[$0] == 3 }!
        return container.i64le(section + 2) & 0xFFFF_FFFF_FFFF
    }
}

private extension Array where Element == UInt8 {
    /// The bytes again and again up to a size.
    func cycled(_ size: Int) -> [UInt8] { (0..<size).map { self[$0 % count] } }
}
