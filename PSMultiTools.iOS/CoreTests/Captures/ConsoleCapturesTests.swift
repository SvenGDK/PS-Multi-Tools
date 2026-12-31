import XCTest
@testable import Core

final class ConsoleCapturesTests: XCTestCase {
    private var server: TestFtpServer!
    private var ftp: ConsoleFtp!
    private var target: DiskFolder!
    private let operation = Operation()
    private let hdr = noise(90_000)
    private let picture = noise(70_000, seed: 2)
    private let video = noise(400_000, seed: 3)
    private let root = "/user/av_contents"

    override func setUpWithError() throws {
        server = try TestFtpServer()
        ftp = try ConsoleFtp.connect(server.address, operation)
        target = try temporaryFolder()
    }

    override func tearDown() {
        ftp.close()
        server.close()
    }

    private func fill() throws {
        server.put("\(root)/photo/NPXS40087/PPSA01234/0ff/20260131_201500_00526534.jxr", hdr)
        server.put("\(root)/photo/NPXS40087/PPSA01234/0ff/20260201_090000_00526535.jpg", picture)
        server.put("\(root)/video/NPXS40087/CUSA00002/1a3/20260130_100000_00000007.webm", video)
        server.put("\(root)/photo/NPXS40087/NPXS40002/000/20251224_180000_00000001.jpg", picture)
        server.put("\(root)/photo/NPXS40087/PPSA01234/0ff/notes.txt", "no picture")
        server.put("\(root)/thumbnails/photo/NPXS40087/PPSA01234/0ff/20260131_201500_00526534.jxr.jxr", "small hdr")
        server.put("\(root)/thumbnails/photo/NPXS40087/PPSA01234/0ff/20260201_090000_00526535.jpg.jpeg", "small jpg")
        server.put("/user/appmeta/PPSA01234/param.json", #"{"titleId":"PPSA01234","localizedParameters":{"defaultLanguage":"en-US","en-US":{"titleName":"Space: Racer"}}}"#)
        let sfo = SfoFile()
        try sfo.set("TITLE", "Old\nGame")
        server.put("/user/appmeta/CUSA00002/param.sfo", sfo.toBytes())
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    private func content(_ path: String) throws -> [UInt8] { try XCTUnwrap(target.fileAt(path)).readAll() }

    func testListsCapturesWithTheNewestFirst() throws {
        try fill()
        let captures = try ConsoleCaptures.list(ftp, operation)
        XCTAssertEqual(captures.map(\.name), ["20260201_090000_00526535.jpg", "20260131_201500_00526534.jxr", "20260130_100000_00000007.webm", "20251224_180000_00000001.jpg"])
        XCTAssertEqual(captures.map(\.titleId), ["PPSA01234", "PPSA01234", "CUSA00002", ""])
        XCTAssertEqual(captures.map(\.isHdr), [false, true, false, false])
        XCTAssertEqual(captures.map(\.isVideo), [false, false, true, false])
        XCTAssertEqual(captures[1].taken, try date(2026, 1, 31, 20, 15))
        XCTAssertEqual(captures[1].size, hdr.count)
    }

    func testAFileWithoutATimeInItsNameHasTheTimeOfTheFile() throws {
        for name in ["picture.jpg", "20261331_201500_1.jpg", "20260131-201500.jpg", "2026013a_201500.jpg", "20260131_256000.jpg"] { server.put("\(root)/photo/\(name)", "x") }
        XCTAssertEqual(Set(try ConsoleCaptures.list(ftp, operation).map(\.taken)), [Date(timeIntervalSince1970: 1_767_268_800)])
    }

    func testAConsoleWithoutCapturesHasAnEmptyList() throws {
        server.folder("/user")
        XCTAssertEqual(try ConsoleCaptures.list(ftp, operation), [])
    }

    func testReadsTheNamesOfGames() throws {
        try fill()
        server.put("/user/appmeta/PPSA09999/param.json", "damaged")
        XCTAssertEqual(
            try ConsoleCaptures.names(ftp, ["PPSA01234", "CUSA00002", "PPSA09999", "PPSA00000", "", "PPSA01234"], operation), ["PPSA01234": "Space: Racer", "CUSA00002": "Old Game"]
        )
    }

    func testFindsThePreviews() throws {
        try fill()
        let captures = try ConsoleCaptures.list(ftp, operation)
        XCTAssertEqual(try ConsoleCaptures.preview(ftp, captures[0], operation)?.text(), "small jpg")
        XCTAssertEqual(try ConsoleCaptures.preview(ftp, captures[1], operation)?.text(), "small hdr")
        XCTAssertNil(try ConsoleCaptures.preview(ftp, captures[2], operation))
        // A picture stands in for its missing preview.
        XCTAssertEqual(try ConsoleCaptures.preview(ftp, captures[3], operation), picture)
    }

    func testCopiesIntoOneFolderForEachGameAndOnlyOnce() throws {
        try fill()
        let captures = try ConsoleCaptures.list(ftp, operation)
        func copy() throws -> CaptureCopy { try ConsoleCaptures.copy(ftp, captures, target, operation, { $0.titleId.nilIfEmpty ?? "Menu" }) { "jpg of \($0.count)".utf8Bytes } }
        let first = try copy()
        XCTAssertEqual(first.copied, 4)
        XCTAssertEqual(first.existing, 0)
        XCTAssertEqual(first.failures, [])
        XCTAssertEqual(try content("PPSA01234/20260131_201500_00526534.jpg").text(), "jpg of \(hdr.count)")
        XCTAssertEqual(try content("CUSA00002/20260130_100000_00000007.webm"), video)
        XCTAssertEqual(try content("Menu/20251224_180000_00000001.jpg"), picture)
        XCTAssertEqual(try target.fileAt("CUSA00002/20260130_100000_00000007.webm")?.modified, Int(try date(2026, 1, 30, 10, 0).timeIntervalSince1970 * 1000))
        server.commands = []
        let second = try copy()
        XCTAssertEqual(second.copied, 0)
        XCTAssertEqual(second.existing, 4)
        XCTAssertEqual(second.files.count, 4)
        XCTAssertFalse(server.commands.contains { $0.hasPrefix("RETR") })
    }

    func testReplacesAnIncompleteCopyButNoPictureThatTheUserHasChanged() throws {
        server.put("\(root)/video/NPXS40087/CUSA00002/1a3/20260130_100000_00000007.mp4", Array(video[0..<1000]))
        server.put("\(root)/photo/NPXS40087/CUSA00002/0ff/20260130_110000_00000008.jpg", picture)
        func copy() throws -> CaptureCopy { try ConsoleCaptures.copy(ftp, ConsoleCaptures.list(ftp, operation), target, operation, { $0.titleId }, nil) }
        XCTAssertEqual(try copy().copied, 2)
        // The console has finished the video in the meantime.
        server.put("\(root)/video/NPXS40087/CUSA00002/1a3/20260130_100000_00000007.mp4", video)
        try Data("smaller".utf8).write(to: URL(fileURLWithPath: target.path + "/CUSA00002/20260130_110000_00000008.jpg"))
        let second = try copy()
        XCTAssertEqual(second.copied, 1)
        XCTAssertEqual(second.existing, 1)
        XCTAssertEqual(try content("CUSA00002/20260130_100000_00000007.mp4"), video)
        XCTAssertEqual(try content("CUSA00002/20260130_110000_00000008.jpg").text(), "smaller")
    }

    func testKeepsTheFilesOfTheConsoleWhenItShould() throws {
        try fill()
        let captures = try ConsoleCaptures.list(ftp, operation).filter(\.isHdr)
        _ = try ConsoleCaptures.copy(ftp, captures, target, operation, { _ in "All" }, nil)
        XCTAssertEqual(try content("All/20260131_201500_00526534.jxr"), hdr)
    }

    func testGoesOnAfterAFileThatCannotBeCopied() throws {
        try fill()
        let captures = try ConsoleCaptures.list(ftp, operation)
        server.refused.insert(captures[0].path)
        let result = try ConsoleCaptures.copy(ftp, captures, target, operation, { _ in "All" }) { [hdr] in
            if $0.count == hdr.count { throw UserException("The picture is damaged.") }
            return $0
        }
        XCTAssertEqual(result.copied, 2)
        XCTAssertEqual(result.failures.map(\.path), [captures[0].path, captures[1].path])
        XCTAssertEqual(result.failures[1].reason, "The picture is damaged.")
        XCTAssertEqual(Set(try target.folder("All").list().map(\.name)), ["20260130_100000_00000007.webm", "20251224_180000_00000001.jpg"])
    }

    func testALostConsoleEndsTheCopy() throws {
        try fill()
        let captures = try ConsoleCaptures.list(ftp, operation)
        server.close()
        ftp.close()
        userMessage { try ConsoleCaptures.copy(ftp, captures, target, operation, { _ in "All" }, nil) }
    }
}
