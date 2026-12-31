import XCTest
@testable import Core

final class DiscIdsTests: XCTestCase {
    private let expected = try! DiscSamples.expected("images.txt")

    func testFindsTheIdsOfDiscs() throws {
        let folder = try temporaryFolder()
        let names = try XCTUnwrap(expected["ids"]).components(separatedBy: " ")
        XCTAssertEqual(names.count, 11)
        for name in names {
            let file = try folder.with("\(name).iso", DiscSamples.resource("ids/\(name).iso.gz"))
            let disc = try DiscImage.open(file)
            defer { disc.close() }
            let found = try [DiscIds.read(disc) ?? "null", DiscIds.bootFile(disc) ?? "null", DiscSamples.name(DiscIds.isPs2(disc)), DiscIds.find(file) ?? "null"]
            XCTAssertEqual(found.joined(separator: " "), expected["ids.\(name)"], name)
        }
    }

    func testFindsIdsInTexts() {
        let texts = [
            "cdrom0:\\SLUS_200.62;1", "SLUS20062", "slus-200.62", "XSLUS_200.62", "SLUS_200.623", "SLUS_200.6", "abc SCES 12345 def", "SLUS__200.62", "SLES-1234",
            "BLUS30001", "", "SLUS_200.62 SLES_000.01", "1SLUS_200.62",
        ]
        XCTAssertEqual(texts.map { DiscIds.normalize($0) ?? "null" }.joined(separator: "|"), expected["normalize"])
        XCTAssertEqual((texts + ["SLUS-20062"]).map(DiscIds.toBootName).joined(separator: "|"), expected["bootname"])
        let regions = ["SLES-1", "SCUS-1", "slpm-1", "SLKA", "SCAJ", "SCCS", "PAPX", "PUPX", "XXXX", "SL", ""]
        XCTAssertEqual(regions.map(DiscIds.regionOf).joined(separator: "|"), expected["region"])
    }

    func testSearchesFilesWithoutFileSystem() throws {
        let folder = try temporaryFolder()
        func search(_ before: Int, _ line: String, wholeFile: Bool = false) throws -> String {
            let data = DiscSamples.noise(9, before) + line.utf8Bytes + DiscSamples.noise(10, 1000)
            return try DiscIds.find(folder.with("search.bin", data), wholeFile: wholeFile) ?? "null"
        }
        XCTAssertEqual(try search(1 << 20 + 200, " BOOT = cdrom:\\SLES_987.65;1 "), expected["search"])
        // The line stands on the border of two blocks.
        let line = " BOOT2 = cdrom0:\\SLES_555.55;1 "
        XCTAssertEqual(try search(1 << 20 + 256 - 20, line), expected["search.border"])
        XCTAssertEqual(try search(7 << 20 + 256 - 20, line) + " " + search(7 << 20 + 256 - 20, line, wholeFile: true), expected["search.far"])
        // The user can stop the search.
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try DiscIds.find(DiskFile(folder.path + "/search.bin"), wholeFile: true, operation: operation) }
    }
}
