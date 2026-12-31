import XCTest
@testable import Core

/// Packages of the PS4 and PS5 can have more than 100 GB. These have the content of the small ones and zeros in between.
final class LargePackagesTests: XCTestCase {
    private static let container = 0xD0000
    private static let part = 4 << 30
    private static let more = 9 << 30 + 0x30000
    /// 25 parts of 4 GB and a small one.
    private static let large = 100 << 30 + 0x10000

    /// Place of the container in the large package.
    private let place = LargePackagesTests.container + LargePackagesTests.more

    /// Zeros with some pieces of content.
    private final class SparseSource: RandomSource {
        let size: Int
        private let pieces: [(start: Int, data: [UInt8])]

        init(_ size: Int, _ pieces: [(start: Int, data: [UInt8])]) {
            self.size = size
            self.pieces = pieces
        }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
            if position >= size { return -1 }
            let part = min(count, size - position)
            memset(buffer, 0, part)
            for (start, data) in pieces {
                let from = max(start, position)
                let to = min(start + data.count, position + part)
                if from < to { data.withUnsafeBytes { (buffer + (from - position)).copyMemory(from: $0.baseAddress! + (from - start), byteCount: to - from) } }
            }
            return part
        }
    }

    private func ps5() throws -> RandomSource {
        let small = try TestData.read("ps5.pkg")
        var start = small.part(0, Self.container)
        start.putI64le(0x18, start.i64le(0x18) + Self.more)
        start.putI64le(0x58, place)
        return SparseSource(small.count + Self.more, [(0, start), (place, small.part(Self.container, small.count - Self.container))])
    }

    private func ps4(_ fileSize: Int = LargePackagesTests.large) throws -> RandomSource {
        var start = try TestData.read("ps4.pkg")
        start.putI64be(0x430, Self.large)
        return SparseSource(fileSize, [(0, start)])
    }

    /// The package in parts of 4 GB, and the container as the last one when it has its own part.
    private func split(_ source: RandomSource, _ end: Int, _ last: Int?) throws -> [MemoryFile] {
        func file(_ name: String, _ start: Int, _ size: Int) -> MemoryFile { MemoryFile(name, [], size: size) { _ in try source.slice(start, size) } }
        let parts = stride(from: 0, to: end, by: Self.part).enumerated().map { i, start in file("big_\(i).pkg", start, min(Self.part, end - start)) }
        return parts + (last.map { [file("big_sc.pkg", end, $0 - end)] } ?? [])
    }

    func testReadsAPackageOfThePs5() throws {
        let expected = try Ps5Package.open(MemorySource(TestData.read("ps5.pkg")), "small.pkg")
        let source = CountedSource(try ps5())
        try use(Ps5Package.open(source, "big.pkg")) { package in
            XCTAssertEqual(place, package.containerOffset)
            XCTAssertEqual(expected.imageSize + Self.more, package.imageSize)
            XCTAssertTrue(package.isComplete)
            XCTAssertEqual(expected.contentId, package.contentId)
            XCTAssertEqual(expected.isFakeSigned, package.isFakeSigned)
            XCTAssertEqual(expected.paramJson, package.paramJson)
            XCTAssertEqual(expected.entries.map(\.name), package.entries.map(\.name))
            XCTAssertEqual(expected.entries.map(\.size), package.entries.map(\.size))
            XCTAssertEqual(try expected.readIcon(), try package.readIcon())
            for entry in package.entries { XCTAssertEqual(try expected.readFile(entry.name), try package.readFile(entry.name), entry.name) }
            XCTAssertEqual(try expected.readSupplement(Ps5PackageTables.configurationPath), try package.readSupplement(Ps5PackageTables.configurationPath))
            let lines = try Ps5PackageCheck.run(package, "", false, Operation()).lines
            XCTAssertEqual(try Ps5PackageCheck.run(expected, "", false, Operation()).lines.dropFirst(), lines.dropFirst())
        }
        XCTAssertLessThan(source.bytes, 2 << 20)
    }

    func testReadsAPackageOfThePs4() throws {
        let summary = try PackageSummary.read(ps4(), "big.pkg")
        XCTAssertEqual(Self.large, summary.packageSize)
        XCTAssertEqual(Self.large, summary.fileSize)
        XCTAssertTrue(summary.isComplete)
        XCTAssertEqual("CUSA12345", summary.titleId)
        XCTAssertEqual(124, summary.icon?.count)
        XCTAssertNil(try use(PackageInfo.open(ps4(), "big.pkg")) { $0.warning })
        XCTAssertFalse(try PackageSummary.read(ps4(Self.large - 1), "big.pkg").isComplete)
        let warning = try use(PackageInfo.open(ps4(40 << 30), "big.pkg")) { $0.warning }
        XCTAssertEqual("The file is incomplete: 60.0 GB is missing at the end. Download or copy it again.", warning)
    }

    func testJoinsPartsOf4GB() throws {
        let size = try TestData.read("ps5.pkg").count + Self.more
        let ps5 = try PackageMerger.find(split(ps5(), place, size).reversed()).sets
        XCTAssertEqual(1, ps5.count)
        XCTAssertNil(ps5[0].problem)
        XCTAssertEqual(size, ps5[0].size)
        XCTAssertEqual("UP0002-PPSA54321_00-SAMPLEGAME000005", try PackageSummary.read(ps5[0].open(), ps5[0].outputName).contentId)

        // Part 10 comes behind part 9, not behind part 1.
        let files = try split(ps4(), Self.large, nil)
        XCTAssertEqual(26, files.count)
        let ps4 = try PackageMerger.find(files.sortedBy { sha1($0.name.utf8Bytes).toHex() }).sets
        XCTAssertEqual(1, ps4.count)
        XCTAssertNil(ps4[0].problem)
        XCTAssertEqual(files.map(\.name), ps4[0].parts.map(\.name))
        XCTAssertEqual(Self.large, try PackageSummary.read(ps4[0].open(), ps4[0].outputName).fileSize)
        XCTAssertEqual("Part big_13.pkg is missing.", try PackageMerger.find(files.filter { $0.name != "big_13.pkg" }).sets[0].problem)
        let problem = "The parts are smaller than the package: 96.0 GB of 100 GB. A part is missing or incomplete."
        XCTAssertEqual(problem, try PackageMerger.find(Array(files.dropLast(2))).sets[0].problem)
    }
}
