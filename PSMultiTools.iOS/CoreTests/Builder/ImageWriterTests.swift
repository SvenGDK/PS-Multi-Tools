import XCTest
@testable import Core

/// Writes images with files of all sizes around those of the blocks, and compares them with the ones of the C# library.
final class ImageWriterTests: XCTestCase {
    func testImagesAreTheSameAsThoseOfTheDesktopProgram() throws {
        let expected = try BuildData.lines("images-expected.txt")
        let cases = try Samples.read(BuildData.lines("images.txt"))
        XCTAssertEqual(expected.count, 2 * cases.count)
        for (i, sample) in cases.enumerated() {
            for (j, isPacked) in [true, false].enumerated() { XCTAssertEqual(try describe(sample, isPacked), expected[2 * i + j]) }
        }
    }

    /// The checksum of the image, and everything that the container needs to know about it.
    private func describe(_ sample: Samples.Case, _ isPacked: Bool) throws -> String {
        let files = sample.files.filter { $0.kind != "folder" }.map { SourceFile(path: $0.path, data: $0.data, isModule: $0.kind == "module") }
        let layout = try ImageLayout(files: files, emptyFolders: sample.files.filter { $0.kind == "folder" }.map(\.path))
        let target = BuildData.MemoryTarget()
        let image = try ImageWriter(layout: layout, target: target, start: 0, isPacked: isPacked, operation: Operation()).write()
        var checksums = bytes(image.checksums.count * 4)
        for (i, checksum) in image.checksums.enumerated() { checksums.putI32le(i * 4, Int(checksum)) }
        var sums = bytes(layout.blocks.count * 16)
        for (i, block) in layout.blocks.enumerated() {
            sums.putI64le(i * 16, block.checksum)
            sums.putI64le(i * 16 + 8, block.shortChecksum)
        }
        let name = "\(sample.name) \(isPacked ? "True" : "False") \(target.size) \(BuildData.hash(target.data))"
        let hashes = [bytesOf(image.digests), checksums, bytesOf(image.blockDigests), sums].map { String(BuildData.hash($0).prefix(16)) }.joined(separator: " ")
        let parts = image.parts.map(String.init).joined(separator: "+")
        return "\(name) \(hashes) \(image.packedBlocks) \(image.tablesOffset) \(image.superblock) \(image.blockTable.count) \(layout.gaps) \(parts)"
    }

    private func bytesOf(_ digests: DigestList) -> [UInt8] { (0..<digests.count).flatMap { digests[$0] } }

    /// Behind 1,832 blocks of 64 KB the lists of the blocks need a list of their own.
    func testAnImageCanHaveMoreBlocksThanOneListNames() throws {
        let files = [
            SourceFile(path: "eboot.bin", data: Samples.random(1_000_000, 400_000_000), isModule: true), SourceFile(path: "data/big.bin", data: Samples.random(125_000_000)),
            SourceFile(path: "data/text.txt", data: Samples.text(300_000, 1)),
        ]
        let layout = try ImageLayout(files: files, emptyFolders: ["empty"])
        let target = BuildData.MemoryTarget()
        let image = try ImageWriter(layout: layout, target: target, start: 0, isPacked: false, operation: Operation()).write()
        XCTAssertEqual([target.size, image.packedBlocks, image.tablesOffset, image.superblock, image.blockTable.count], [127_074_304, 1930, 126_418_944, 1931, 21_136])
        XCTAssertEqual(image.parts, [126_484_480, 655_360])
        XCTAssertEqual(BuildData.hash(target.data), "60c841e033048d501b7221e994ce4c7ce312ac281bf6af274f5aeaff4dd93035")
    }

    func testFilesThatAreTooLargeForTheFormatAreRefused() throws {
        let most = OuterTables.mostBlocks * FileSystem.blockSize
        try ImageOutput.checkSize(most)
        XCTAssertEqual(userMessage { try ImageOutput.checkSize(most + 1) }, "The files are too large for a package. The limit is 202 GiB.")
    }

    func testBlocksWithTheSameDataAreFound() {
        let known = KnownBlocks(blocks: 3)
        let digests = (0..<6).map { sha256([UInt8($0)]) }
        XCTAssertNil(known.add(digests[0], true))
        XCTAssertNil(known.add(digests[1], false), "The block cannot share its place.")
        XCTAssertNil(known.add(digests[1], true))
        XCTAssertEqual(known.add(digests[0], true), 0)
        XCTAssertEqual(known.add(digests[1], true), 2)
        XCTAssertNil(known.add(digests[1], false))
        XCTAssertTrue(known.contains(digests[0]) && known.contains(digests[1]))
        XCTAssertFalse(known.contains(digests[2]))
        XCTAssertEqual((0..<known.digests.count).map { known.digests[$0] }, [0, 1, 1, 0, 1, 1].map { digests[$0] })
    }
}
