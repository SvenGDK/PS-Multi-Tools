import XCTest
@testable import Core

final class PackageReaderTests: XCTestCase {
    private let operation = Operation()
    private var ps4: [UInt8] = []

    override func setUpWithError() throws { ps4 = try TestData.read("ps4.pkg") }

    private func read(_ files: StorageFile...) throws -> PackageReader.Found { try PackageReader.fromFiles(files, operation) }

    private func server(hasRanges: Bool = true) throws -> TestHttpServer {
        try TestHttpServer { [ps4] request in
            if request.path != "/files/My%20Game.pkg" { return TestAnswer(status: 404, text: "") }
            return hasRanges ? TestHttpServer.file(request, ps4) : TestAnswer(status: 200, body: ps4, type: "application/octet-stream")
        }
    }

    func testReadsWhatAConsoleNeedsToKnow() throws {
        let packages = try read(MemoryFile("Sample.pkg", ps4)).packages
        XCTAssertEqual(packages.count, 1)
        let item = try XCTUnwrap(packages.first)
        XCTAssertEqual(item.title, "Sample Game \u{2122} 2")
        XCTAssertEqual(item.fileName, "Sample.pkg")
        XCTAssertEqual(item.size, ps4.count)
        XCTAssertEqual(item.contentId, "EP0001-CUSA12345_00-SAMPLEGAME000001")
        XCTAssertEqual(item.contentType, "GD")
        XCTAssertEqual(item.kindText, "Game, Version 01.03")
        XCTAssertEqual(item.order, 0)
        XCTAssertFalse(item.isForPs5)
        XCTAssertNil(item.address)
        XCTAssertNotNil(item.icon)
        XCTAssertEqual(try read(MemoryFile("Sample5.pkg", TestData.read("ps5.pkg"))).packages.first?.isForPs5, true)
    }

    func testJoinsThePartsOfASplitPackage() throws {
        let ps5 = try SplitSamples.packages().filter { $0.name.hasPrefix("x") }
        let ends = [0, 3 << 20, 5 << 20, ps4.count]
        let old = (0..<3).map { (name: "Game_\($0).pkg", data: ps4.part(ends[$0], ends[$0 + 1] - ends[$0])) }
        let found = try PackageReader.fromFiles((ps5 + old).reversed().map { MemoryFile($0.name, $0.data) }, operation)
        XCTAssertEqual(found.problems, [])
        XCTAssertEqual(Set(found.packages.map(\.fileName)), ["x.pkg", "Game.pkg"])
        for (name, expected) in [("x.pkg", ps5.flatMap(\.data)), ("Game.pkg", ps4)] {
            let items = found.packages.filter { $0.fileName == name }
            XCTAssertEqual(items.count, 1)
            XCTAssertEqual(items[0].size, expected.count)
            XCTAssertTrue(try use(XCTUnwrap(items[0].open)()) { try $0.readAll() } == expected)
        }
    }

    func testJoinsAPackageWithTwoFiles() throws {
        let data = try TestData.read("ps5.pkg").part(0, 0xF0000), end = 0xD0000
        let found = try read(MemoryFile("Tube_sc.pkg", data.part(end, data.count - end)), MemoryFile("Tube.pkg", data.part(0, end)))
        XCTAssertEqual(found.problems, [])
        XCTAssertEqual(found.packages.map(\.fileName), ["Tube.pkg"])
        let item = try XCTUnwrap(found.packages.first)
        XCTAssertEqual(item.size, data.count)
        XCTAssertTrue(try use(XCTUnwrap(item.open)()) { try $0.readAll() } == data)
    }

    func testAsksForTheOtherParts() throws {
        let part = try SplitSamples.find(SplitSamples.packages(), "x_1.pkg")
        let found = try read(MemoryFile("x_1.pkg", part), MemoryFile("Sample.pkg", ps4))
        XCTAssertEqual(found.packages.map(\.fileName), ["Sample.pkg"])
        XCTAssertEqual(found.problems, ["x_1.pkg is one part of a split package. Add all of its parts at once."])
    }

    func testNamesFilesThatCannotBeSent() throws {
        let found = try read(MemoryFile("notes.pkg", Array("This is no package.".utf8)), MemoryFile("Short.pkg", ps4.part(0, ps4.count - (1 << 20))))
        XCTAssertTrue(found.packages.isEmpty)
        XCTAssertEqual(found.problems.count, 2)
        XCTAssertEqual(found.problems.last, "Short.pkg is incomplete: 1.00 MB is missing at the end. Download it again, or merge its parts first.")
    }

    func testReadsAPackageOnAWebServer() throws {
        let web = try server()
        defer { web.close() }
        let address = "http://127.0.0.1:\(web.port)/files/My%20Game.pkg"
        let direct = try PackageReader.fromAddress(address, false, operation)
        XCTAssertEqual(direct.title, "Sample Game \u{2122} 2")
        XCTAssertEqual(direct.address, address)
        XCTAssertNil(direct.open)
        XCTAssertEqual(direct.size, ps4.count)
        let relayed = try PackageReader.fromAddress(address, true, operation)
        XCTAssertNil(relayed.address)
        XCTAssertTrue(try use(XCTUnwrap(relayed.open)()) { try $0.readAll() } == ps4)
    }

    func testAServerWithoutRangesOnlyTellsNameAndSize() throws {
        let web = try server(hasRanges: false)
        defer { web.close() }
        let item = try PackageReader.fromAddress("http://127.0.0.1:\(web.port)/files/My%20Game.pkg", false, operation)
        XCTAssertEqual(item.title, "My Game")
        XCTAssertEqual(item.size, ps4.count)
        XCTAssertNil(item.icon)
    }

    func testAnAddressWithoutAFileIsAnError() throws {
        let web = try server()
        defer { web.close() }
        let missing = "http://127.0.0.1:\(web.port)/other.pkg"
        XCTAssertEqual(userMessage { try PackageReader.fromAddress(missing, false, operation) }, "The file is no longer available on the server.")
        let unknown = PackageReader.unknown("http://ps4.example/a/Game%201.pkg?key=1")
        XCTAssertEqual(unknown.title, "Game 1.pkg")
        XCTAssertEqual(unknown.address, "http://ps4.example/a/Game%201.pkg?key=1")
        XCTAssertEqual(PackageReader.unknown("http://ps4.example/").title, "ps4.example")
    }
}
