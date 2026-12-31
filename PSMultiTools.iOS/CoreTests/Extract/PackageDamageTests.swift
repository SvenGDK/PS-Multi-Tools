import XCTest
@testable import Core

/// Damages packages in thousands of ways. Every one has to end with files or with a message, never with a crash. The variable PSMT_ROUNDS of the environment
/// multiplies the number of rounds for a longer search.
final class PackageDamageTests: XCTestCase {
    /// Numbers at the borders of what a field can hold. Sums and products with them are too large when nobody checks them before.
    private static let extremes = [
        0, 1, -1, 0x7F, 0x80, 0xFFFF, 0x10000, 0x40000, 0x7FFF_FFFF, 0x8000_0000, 0xFFFF_FFFF, 1 << 32, 1 << 40, 1 << 62, Int.max, Int.max - 0xFFFF, Int.min, Int.min + 1,
    ]

    private let factor = ProcessInfo.processInfo.environment["PSMT_ROUNDS"].flatMap { Int($0) } ?? 1

    /// How many damages the packages have noticed. The others changed only the content of a file.
    private var messages = 0

    /// Changes some bytes in one of the areas. Returns the places and what was there before.
    private func damage(_ data: inout [UInt8], _ areas: [Range<Int>], _ random: inout JavaRandom) -> [(place: Int, old: UInt8)] {
        var changes: [(place: Int, old: UInt8)] = []
        func set(_ place: Int, _ value: UInt8) {
            if place >= data.count { return }
            changes.append((place, data[place]))
            data[place] = value
        }
        for _ in 0..<1 + random.nextInt(3) {
            let area = areas[random.nextInt(areas.count)]
            let place = area.lowerBound + random.nextInt(area.count)
            switch random.nextInt(4) {
            case 0:
                let value = Self.extremes[random.nextInt(Self.extremes.count)]
                for i in 0..<8 { set(place / 8 * 8 + i, UInt8(truncatingIfNeeded: value >> (i * 8))) }
            case 1:
                let value = Self.extremes[random.nextInt(Self.extremes.count)]
                let isReversed = random.nextInt(2) == 0
                for i in 0..<4 { set(place / 4 * 4 + i, UInt8(truncatingIfNeeded: value >> (isReversed ? 24 - i * 8 : i * 8))) }
            default: set(place, UInt8(random.nextInt(256)))
            }
        }
        return changes
    }

    /// Opens damaged forms of a package and extracts some of its files.
    private func run(_ package: [UInt8], _ areas: [Range<Int>], _ rounds: Int, seed: Int, _ extract: (StorageFile, inout JavaRandom) throws -> Void) {
        var random = JavaRandom(Int64(seed))
        var data = package
        for _ in 0..<rounds * factor {
            let changes = damage(&data, areas, &random)
            do {
                try extract(TestPackageFile("test.pkg", data), &random)
            } catch {
                XCTAssertFalse(describe(error).isEmpty)
                XCTAssertTrue(error is UserException || error is EOFException, "\(error)")
                messages += 1
            }
            for (place, old) in changes.reversed() { data[place] = old }
        }
        XCTAssertEqual(data, package)
    }

    /// A few of the files. A damaged number can make up huge ones, and writing them takes too long.
    private func some(_ files: [PackedFile], _ random: inout JavaRandom) -> [String] {
        let small = files.filter { $0.size < 4 << 20 }
        return small.isEmpty ? [] : (0..<4).map { _ in small[random.nextInt(small.count)].path }
    }

    private func extractPs5(_ passcode: String) -> (StorageFile, inout JavaRandom) throws -> Void {
        { file, random in
            let options = Ps5ExtractOptions(passcode: passcode, withInstallationData: true)
            let package = try Ps5PackageExtractor.open(file, options, Operation(), neighbours: NoFolder())
            _ = try package.extract(NoFolder(), Operation(), selection: self.some(package.files, &random))
            package.close()
        }
    }

    private func extractPs4(_ passcode: String) -> (StorageFile, inout JavaRandom) throws -> Void {
        { file, random in
            let package = try Ps4PackageExtractor.open(file, passcode: passcode)
            _ = try package.extract(NoFolder(), .application, Operation(), selection: self.some(package.files, &random))
            package.close()
        }
    }

    /// The parts of a PS5 package that tell where something is.
    private func headsOf(_ package: [UInt8]) -> [Range<Int>] {
        let container = package.i64le(0x58)
        let superblock = package.i64le(0x20)
        let entries = container + 0x5A0..<min(container + 0x2000, package.count)
        return [0..<0x100, container..<container + 0x100, entries, superblock..<superblock + 0x400, superblock + 0x10000..<superblock + 0x13000]
    }

    /// The same parts of a PS4 package: the start of the header, the place of the image, the table of the entries and the start of the image.
    private func headsOfPs4(_ package: [UInt8]) -> [Range<Int>] {
        let table = package.u32be(0x18), image = package.i64be(0x410)
        return [0..<0x20, 0x410..<0x440, table..<table + package.u32be(0x10) * 32, image..<image + 0x400]
    }

    func testFakeSignedPackages() {
        let package = TestPackages.ps5App
        run(package, headsOf(package), 250, seed: 11, extractPs5(TestPackages.zeros))
        run(package, [0x10000..<package.count], 150, seed: 12, extractPs5(TestPackages.zeros))
        // The block table and the packed tables of the file system are at the end of the image.
        let end = package.i64le(0x20)
        run(package, [end - 0x40000..<end], 250, seed: 13, extractPs5(TestPackages.zeros))
        XCTAssertGreaterThan(messages, 50)
    }

    func testPackagesOfOlderPrograms() {
        for (i, package) in [TestPackages.ps5Plain, TestPackages.ps5Zlib, TestPackages.ps5Old].enumerated() {
            run(package, headsOf(package), 100, seed: 20 + i, extractPs5(TestPackages.passcode))
            run(package, [0x10000..<package.i64le(0x58)], 100, seed: 30 + i, extractPs5(TestPackages.passcode))
        }
        XCTAssertGreaterThan(messages, 50)
    }

    func testEncryptedPackages() {
        // The digests would notice every damage at once, so the one that decides about their use is changed.
        var first = TestPackages.ps5Key
        let container = first.i64le(0x58)
        let row = (0..<first.u32be(container + 0x10)).map { container + first.u32be(container + 0x18) + $0 * 32 }.first { first.u32be($0) == 0x40A }!
        first[container + first.u32be(row + 16) + (first.i64le(0x20) - 0x10000) / 0x10000 * 32] &+= 1
        for (i, package) in [first, TestPackages.ps5Kraken, TestPackages.ps5Direct, TestPackages.ps5Inner].enumerated() {
            run(package, headsOf(package) + [0x10000..<package.i64le(0x58)], 100, seed: 40 + i, extractPs5(TestPackages.passcode))
        }
        XCTAssertGreaterThan(messages, 50)
    }

    func testPs4Packages() {
        for (i, (package, passcode)) in [(TestPackages.ps4App, TestPackages.zeros), (TestPackages.ps4Addon, TestPackages.passcode)].enumerated() {
            run(package, headsOfPs4(package), 300, seed: 50 + i, extractPs4(passcode))
            run(package, [0x1000..<package.count], 200, seed: 60 + i, extractPs4(passcode))
        }
        XCTAssertGreaterThan(messages, 50)
    }

    /// Changes the plain file system of images, which the encryption of a package would turn into noise.
    func testFileSystems() throws {
        for (i, package) in [TestPackages.ps5Plain, TestPackages.ps5App].enumerated() {
            let size = package.i64le(0x18)
            var image = package.part(0x10000, size)
            let place = package.i64le(0x20) - 0x10000
            var random = JavaRandom(Int64(70 + i))
            let areas = place > 0 ? [place..<size] : [0..<0x30000, 0x60000..<0x80000]
            for layout in [PfsLayout.blocks, .firstBlock, .places] {
                for _ in 0..<700 * factor {
                    let changes = damage(&image, areas, &random)
                    do {
                        let source = MemorySource(image)
                        let tree = try PfsImage.read(source, PfsSuperblock.read(source, place, PfsSuperblock.ps5), Operation(), place: place, layout: layout)
                        for file in tree.files.prefix(50) { _ = try file.open(source).readAt(0, min(file.size, 10_000)) }
                    } catch where isDamage(error) {
                        // The messages are checked in other tests.
                    }
                    for (place, old) in changes.reversed() { image[place] = old }
                }
            }
        }
    }

    /// Damaged blocks may write anything into their place, but not a byte more.
    func testPackedBlocks() throws {
        let decoder = KrakenDecoder()
        var random = JavaRandom(80)
        let image = TestPackages.ps5App
        let table = try blockTable(image)
        let packed = (0..<table.count).filter { table.packedSize($0) != table.size($0) }
        XCTAssertGreaterThan(packed.count, 20)
        var good = 0
        let rounds = 3000 * factor
        for round in 0..<rounds {
            let number = packed[round % packed.count]
            var data = image.part(0x10000 + table.place(number), table.packedSize(number))
            for _ in 0..<1 + random.nextInt(3) { data[random.nextInt(random.nextInt(2) == 0 ? min(64, data.count) : data.count)] = UInt8(random.nextInt(256)) }
            data.withUnsafeBytes { UnsafeMutableRawBufferPointer(decoder.packed).copyMemory(from: $0) }
            let size = random.nextInt(4) == 0 ? 1 + random.nextInt(table.size(number)) : table.size(number)
            let first = random.nextInt(8) == 0 ? random.nextInt(data.count + 2) : table.firstPackedSize(number)
            let flags = random.nextInt(8) == 0 ? random.nextInt(256) : table.flags(number)
            var target = [UInt8](repeating: 0x55, count: size + 64)
            if decoder.decode(data.count, first, flags, &target, 32, size) == .success { good += 1 }
            XCTAssertTrue(target[..<32].allSatisfy { $0 == 0x55 } && target[(32 + size)...].allSatisfy { $0 == 0x55 }, "\(round)")
        }
        // Some damages change only the content of the block.
        XCTAssertGreaterThan(good, 0)
        XCTAssertLessThan(good, rounds)
    }

    /// Bytes without any sense.
    func testNoise() {
        let decoder = KrakenDecoder()
        var random = JavaRandom(90)
        for _ in 0..<8000 * factor {
            let size = 1 + random.nextInt(random.nextInt(8) == 0 ? 0x40000 : 3000)
            let packedSize = 1 + random.nextInt(random.nextInt(8) == 0 ? 0x10000 : 2000)
            for i in 0..<min(packedSize, 300) { decoder.packed[random.nextInt(2) == 0 ? i : random.nextInt(packedSize)] = UInt8(random.nextInt(256)) }
            // An array without codes in front lets the decoder come further.
            if random.nextInt(2) == 0 { for (i, byte) in [0, 0, UInt8(random.nextInt(200))].enumerated() where 8 + i < packedSize { decoder.packed[8 + i] = byte } }
            var target = bytes(size)
            _ = decoder.decode(packedSize, 1 + random.nextInt(packedSize), random.nextInt(256), &target, 0, size)
            _ = decoder.findFlags(0, packedSize, size, random.nextInt(2) == 0)
        }
    }

    private func blockTable(_ package: [UInt8]) throws -> BlockTable {
        let stored = ImageRange(image: MemorySource(package), start: 0x10000, size: package.i64le(0x18))
        let place = package.i64le(0x20) - 0x10000
        let outer = OuterImage(source: stored, size: stored.size, superblock: place / 0x10000, keys: nil, digests: nil)
        let tree = try PfsImage.read(outer, PfsSuperblock.read(outer, place, PfsSuperblock.ps5), Operation(), place: place, layout: .firstBlock)
        XCTAssertEqual(tree.file("pfs_image.dat")?.start, 0)
        return try BlockTable.read(tree.file(BlockTable.fileName)!.open(outer))
    }
}
