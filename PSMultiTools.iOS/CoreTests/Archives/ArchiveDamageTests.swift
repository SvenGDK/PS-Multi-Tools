import XCTest
@testable import Core

/// Damaged lists and heads with checksums that are right again. So the damage gets past the first check, and every number in them can be wrong.
final class ArchiveDamageTests: XCTestCase {
    private static let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Files/archives").standardized.path

    private func sample(_ name: String) throws -> [UInt8] { try DiskFile(Self.samples + "/" + name).readAll() }

    /// Changes some bytes in a part of the data. Many values are the ones at the edges.
    private func damage(_ data: inout [UInt8], _ range: Range<Int>, _ random: inout JavaRandom) {
        for _ in 0..<1 + random.nextInt(3) {
            let place = range.lowerBound + random.nextInt(range.count)
            switch random.nextInt(5) {
            case 0: data[place] = 0xFF
            case 1: data[place] = 0
            case 2: data[place] = data[place] &+ (random.nextInt(2) == 0 ? 1 : 255)
            case 3: data[place] ^= 1 << UInt8(random.nextInt(8))
            default: data[place] = UInt8(truncatingIfNeeded: random.nextInt())
            }
        }
    }

    /// The archive can be extracted, or there is an error for the user. Damaged sizes can lead to very large files, so each folder only takes a part of them.
    private func attempt(_ name: String, _ data: [UInt8], _ round: Int) {
        do {
            try ArchiveExtractor.extract(MemoryTestFile(name, data), MemoryTestFolder(limit: 30_000_000), Operation())
        } catch {
            XCTAssertTrue(error is UserException || (error as? IOException)?.message == MemoryTestTarget.endMessage, "\(name), round \(round): \(error)")
        }
    }

    func testSurvivesDamagedListsOf7zArchives() throws {
        for name in ["single-blocks.7z", "two-in-a-block.7z", "bcj2.7z", "update.7z"] {
            let good = try sample(name)
            let start = 32 + good.i64le(12)
            let size = good.i64le(20)
            XCTAssertEqual(good[start], 1, "The list has to be readable.")
            var random = JavaRandom(Int64(size))
            for round in 0..<1500 {
                var data = good
                damage(&data, start..<start + size, &random)
                data.putI32le(28, crc32(data, offset: start, count: size))
                data.putI32le(8, crc32(data, offset: 12, count: 20))
                attempt(name, data, round)
            }
        }
    }

    func testSurvivesDamagedHeadsOfXzFiles() throws {
        for name in ["filters.bin.xz", "blocks.txt.xz", "small-dictionary.txt.xz", "filter-ia64.bin.xz"] {
            let good = try sample(name)
            let size = (good.u8(12) + 1) * 4
            var random = JavaRandom(Int64(good.count))
            for round in 0..<500 {
                var data = good
                damage(&data, 13..<12 + size - 4, &random)
                data.putI32le(12 + size - 4, crc32(data, offset: 12, count: size - 4))
                // The first chunk of the packed data has its own settings.
                if round % 2 == 0 { damage(&data, 12 + size..<12 + size + 8, &random) }
                attempt(name, data, round)
            }
        }
    }

    func testSurvivesDamagedHeadsOfTarArchives() throws {
        for name in ["ustar.tar.gz", "pax.tar.xz", "gnu.tar.bz2", "long-gnu.tgz", "long-pax.tgz", "gaps-gnu.tgz", "gaps-0.0.tgz", "gaps-0.1.tgz", "gaps-1.0.tgz"] {
            let packed = inputOf(try sample(name))
            let good = try (name.hasSuffix("xz") ? XzInput(packed) : name.hasSuffix("bz2") ? Bzip2Input(packed) : GzipInput(packed)).readAll()
            // The blocks of the heads, of the attributes behind them and of the lists of gaps.
            let blocks = stride(from: 0, to: good.count, by: 512).filter {
                good.hasAt($0 + 257, "ustar") || good.hasAt($0 + 2, " ") || good.hasAt($0 + 3, " ") || good.hasAt($0, "0")
            }
            XCTAssertFalse(blocks.isEmpty)
            var random = JavaRandom(Int64(good.count))
            for round in 0..<400 {
                var data = good
                let block = blocks[random.nextInt(blocks.count)]
                damage(&data, block..<block + 512, &random)
                if data.hasAt(block + 257, "ustar") {
                    // The checksum counts itself as blanks.
                    for i in block + 148..<block + 156 { data[i] = 32 }
                    let sum = data[block..<block + 512].reduce(0) { $0 + Int($1) }
                    data.put(block + 148, (String(sum, radix: 8).padStart(6, "0") + "\0 ").latin1)
                }
                attempt("a.tar", data, round)
            }
        }
    }

    func testSurvivesDamagedListsOfZipArchives() throws {
        for name in ["stream.zip", "zip64.zip", "zip64-large.zip", "extra-names.zip", "mac-ditto.zip", "python-lzma.zip", "deflate64.zip"] {
            let good = try sample(name)
            let start = good.indexOf([0x50, 0x4B, 1, 2])
            var random = JavaRandom(Int64(good.count))
            for round in 0..<600 {
                var data = good
                damage(&data, start..<good.count, &random)
                attempt(name, data, round)
            }
        }
    }

    /// Nonsense in the packed data gets to the decoders, because the checksum is only compared at the end.
    func testSurvivesNonsenseInThePackedData() throws {
        for name in ["lzma.7z", "lzma2.7z", "deflate64.7z", "bzip2.7z", "bcj2.7z", "delta.7z", "large.txt.bz2", "runs.bin.bz2", "large.txt.gz", "crc64.txt.xz"] {
            let good = try sample(name)
            let start = name.hasSuffix("7z") ? 32 : name.hasSuffix("xz") ? 24 : name.hasSuffix("gz") ? 10 : 14
            let end = name.hasSuffix("7z") ? 32 + good.i64le(12) : good.count
            var random = JavaRandom(Int64(good.count))
            for round in 0..<300 {
                var data = good
                damage(&data, start..<(round % 3 == 0 ? min(start + 60, end) : end), &random)
                if round % 10 == 0 { for i in start + (end - start) / 2..<end { data[i] = UInt8(truncatingIfNeeded: random.nextInt()) } }
                attempt(name, data, round)
            }
        }
    }

    /// A short archive can claim to need a dictionary of 4 GB. Only what is used takes memory.
    func testDoesNotTakeMemoryForLargeDictionaries() throws {
        var data = try sample("crc64.txt.xz")
        let size = (data.u8(12) + 1) * 4
        let place = data.indexOf([0x21, 1], from: 13) + 2
        // The size of the dictionary has one byte: 28 stands for 64 MB.
        data[place] = 28
        data.putI32le(12 + size - 4, crc32(data, offset: 12, count: size - 4))
        XCTAssertEqual(try ArchiveExtractor.extract(MemoryTestFile("a.xz", data), MemoryTestFolder(), Operation()), 1)
        // The largest one is refused when the device does not have that much.
        data[place] = 40
        data.putI32le(12 + size - 4, crc32(data, offset: 12, count: size - 4))
        do {
            try ArchiveExtractor.extract(MemoryTestFile("a.xz", data), MemoryTestFolder(), Operation())
        } catch {
            XCTAssertEqual(describe(error), "This device does not have enough free memory for this file.")
        }
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        print("## Most memory: \(usage.ru_maxrss >> 20) MB")
    }
}
