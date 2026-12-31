import XCTest
@testable import Core

/// Extracts real packages, compares them with the desktop program and measures the speed. The variable PSMT_PACKAGES of the environment has a folder with packages
/// that fit to the usual passcode. Next to "name.pkg" stands "name.pkg.txt" with a line "checksum size path" for each file. Without the folder the tests are left out.
final class RealPackageTests: XCTestCase {
    private func folder() throws -> DiskFolder {
        guard let path = ProcessInfo.processInfo.environment["PSMT_PACKAGES"] else { throw XCTSkip("There are no real packages.") }
        return DiskFolder(path)
    }

    private func time() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    /// Prints the best and the middle speed of some rounds.
    private func measure(_ name: String, _ bytes: Int, rounds: Int = 5, _ work: () throws -> Void) rethrows {
        let times = try (0..<rounds).map { _ in
            let start = time()
            try work()
            return time() - start
        }.sorted()
        let speeds = [times[0], times[rounds / 2]].map { Int(Double(bytes) / $0 / 1e6) }
        print("speed: \(name): best \(speeds[0]) MB/s, middle \(speeds[1]) MB/s")
    }

    func testExtractsLikeTheDesktopProgram() throws {
        let folder = try folder()
        for entry in try folder.list().sortedBy({ $0.name }) {
            guard let file = entry as? StorageFile, let list = try folder.fileAt(file.name + ".txt") else { continue }
            let expected = String(decoding: try list.readAll(), as: UTF8.self).lines().filter { !$0.isEmpty }
            let target = try temporaryFolder()
            let operation = Operation { print("log: \($0)") }
            let count: Int
            if try use(file.open(), { try $0.readAt(0x74, 4).u32be(0) < 0x20 && $0.readAt(0, 4).u32be(0) == 0x7F43_4E54 }) {
                let package = try Ps4PackageExtractor.open(file, operation: operation)
                defer { package.close() }
                var written = 0
                try measure("\(file.name) to the drive", package.totalSize, rounds: 1) { written = try package.extract(target, .application, operation) }
                count = written
            } else {
                let package = try Ps5PackageExtractor.open(file, Ps5ExtractOptions(withInstallationData: true), operation, neighbours: folder)
                defer { package.close() }
                var written = 0
                try measure("\(file.name) to the drive", package.totalSize, rounds: 1) { written = try package.extract(target, operation).files }
                count = written
            }
            let files = try target.walk().compactMap { path, entry in try (entry as? StorageFile).map { "\(try checksum($0)) \($0.size) \(path)" } }
            XCTAssertEqual(Set(files).subtracting(expected).sorted(), [], file.name)
            XCTAssertEqual(Set(expected).subtracting(files).sorted(), [], file.name)
            XCTAssertEqual(count, expected.count, file.name)
            try target.delete()
        }
        var info = rusage()
        getrusage(RUSAGE_SELF, &info)
        print("speed: most memory \(info.ru_maxrss >> 20) MB")
    }

    private func checksum(_ file: StorageFile) throws -> String {
        let source = try file.open()
        defer { source.close() }
        let digest = Digests.sha256()
        var buffer = bytes(1 << 20)
        var at = 0
        while at < source.size {
            let read = try source.read(at, &buffer)
            digest.update(buffer, offset: 0, count: read)
            at += read
        }
        return digest.digest().toHex().lowercased()
    }

    /// The largest PS5 package for debug mode.
    private func debugPackage() throws -> StorageFile {
        let files = try folder().list().compactMap { $0 as? StorageFile }.filter { $0.name.hasSuffix(".pkg") }
        let debug = try files.filter { try use($0.open()) { try $0.readAt(0, 6) == [0x7F, 0x46, 0x49, 0x48, 1, 0] } }
        guard let largest = debug.max(by: { $0.size < $1.size }) else { throw XCTSkip("There is no package for debug mode.") }
        return largest
    }

    /// Without the time of the drive for the files.
    func testReadingSpeed() throws {
        let package = try Ps5PackageExtractor.open(debugPackage(), Ps5ExtractOptions(), Operation())
        defer { package.close() }
        try measure("reading the whole package", package.totalSize, rounds: 3) { _ = try package.extract(NoFolder(), Operation()) }
    }

    func testDecoderSpeed() throws {
        let (table, image) = try innerImage()
        let packed = (0..<table.count).filter { table.packedSize($0) != table.size($0) }
        let decoder = KrakenDecoder()
        let target = Memory(KrakenDecoder.blockSize)
        for part in 0..<4 {
            let numbers = packed[(packed.count * part / 4)...].prefix(200)
            let blocks = try numbers.map { try image.readAt(table.place($0), table.packedSize($0)) }
            let total = numbers.map(table.size).reduce(0, +)
            measure("Kraken, packed to \(blocks.map(\.count).reduce(0, +) * 100 / total) %", total) {
                for (number, block) in zip(numbers, blocks) {
                    block.withUnsafeBytes { UnsafeMutableRawBufferPointer(decoder.packed).copyMemory(from: $0) }
                    XCTAssertEqual(decoder.decode(block.count, table.firstPackedSize(number), table.flags(number), target.start, table.size(number)), .success)
                }
            }
        }
    }

    func testPartSpeed() throws {
        _ = try folder()
        let data = Memory(1 << 16)
        measure("SHA-3", 200 << 16) { for _ in 0..<200 { _ = Sha3.hash(UnsafeRawBufferPointer(start: data.start, count: data.count)) } }
        let cipher = SectorCipher(dataKey: bytes(16), tweakKey: bytes(16))
        for size in [0x1000, 0x10000] {
            measure("sectors of \(size) bytes", 500 << 16) { for i in 0..<500 { cipher.decrypt(i, size, data.start, data.count, data.start) } }
        }
    }

    /// The packed files of the package and the places of their blocks.
    private func innerImage() throws -> (BlockTable, RandomSource) {
        let source = try debugPackage().open()
        let container = try Ps5PackageContainer.open(source, "real.pkg", nil)
        let image = try XCTUnwrap(container.image)
        let stored = ImageRange(image: source, start: image.offset, size: image.size)
        let place = image.superblock - image.offset
        let superblock = try PfsSuperblock.read(stored, place, PfsSuperblock.ps5)
        let key = PackageKeys.fromPasscode(container.contentId, TestPackages.zeros, PackageKeys.image, PackageKeys.sha3)
        let keys = superblock.seed == "PPRPLAIN-NOAUTH!".utf8Bytes ? nil : PackageKeys.ofImage(key, superblock.seed, true)
        let outer = OuterImage(source: stored, size: stored.size, superblock: place / OuterImage.blockSize, keys: keys, digests: nil)
        let tree = try PfsImage.read(outer, superblock, Operation(), place: place, layout: .firstBlock)
        let packed = try XCTUnwrap(tree.file("pfs_image.dat"))
        outer.innerBlocks = packed.start / OuterImage.blockSize..<(packed.start + packed.size + OuterImage.blockSize - 1) / OuterImage.blockSize
        return (try BlockTable.read(XCTUnwrap(tree.file(BlockTable.fileName)).open(outer)), packed.open(outer))
    }
}
