import XCTest
@testable import Core

final class DiscInfoTests: XCTestCase {
    private let values = Ps5Samples.values

    func testReadsTheDiscInformationLikeTheDesktopProgram() throws {
        values.compare("disc") { text in
            let info = try DiscInfo.parse(Array(text.utf8))
            return [info.masterDataId, info.role, info.number, info.total, info.masterVersion, info.pubToolsVersion, info.requiredSoftware].joined(separator: "|")
        }
        let info = try DiscInfo.parse(Array(values["disc.0.in"].utf8))
        XCTAssertEqual(info.toRows().map(\.value), ["PPSA01325-01", "install", "1 of 2", "01.00", "04.00 (0x0400000000000000)", "03.20 (0x0320000000000000)"])
        for value in ["", "abc", "0x", "0x0", "0x+900"] { XCTAssertEqual(DiscInfo.versionText(value), value) }
        for version in ["09.00 (0x09000000)", "10.01 (0x1001000000000000)", "04.03.12.34 (0x0403123400000000)"] {
            XCTAssertEqual(DiscInfo.versionText(version.substringAfter("(").trimEnd(")")), version)
        }
    }

    func testEndsWithDamagedFiles() {
        let start = uptime
        let message = "The disc has no readable disc information."
        XCTAssertEqual(userMessage { try DiscInfo.parse([UInt8](repeating: UInt8(ascii: "{"), count: 2_000_000)) }, message)
        XCTAssertLessThan(uptime - start, 20_000)
        // The object can also stand behind many others. All of its values count.
        for text in ["{", #"{"a":{}}"#] {
            let late = String(repeating: text, count: 10_000) + #"{"discNumber":1,"disc":[{"role":"install"}],"discTotal":2}"#
            XCTAssertEqual(try DiscInfo.parse(Array(late.utf8)).toRows().map(\.value), ["install", "1 of 2"])
        }
        for text in ["", "{", "{}", "{\"disc\":[]}", "{\"disc\":1}", "\"disc\"", "{\"disc\":[{\"role\":\"\\"] { XCTAssertEqual(userMessage { try DiscInfo.parse(Array(text.utf8)) }, message) }
    }

    func testReadsTheFileOfAConsole() throws {
        let server = try TestFtpServer()
        defer { server.close() }
        let operation = Operation()
        try use(ConsoleFtp.connect(server.address, operation)) { ftp in
            XCTAssertEqual(userMessage { try DiscInfo.read(ftp, operation) }, "There is no PS5 game disc in the drive, or the console has not read it yet.")
            // The file on the console starts with binary data.
            server.put(DiscInfo.remotePath, [0, 0xFF, 0x7B, 0x22, 3] + Array(values["disc.0.in"].utf8) + [0, 0])
            XCTAssertEqual(try DiscInfo.read(ftp, operation).toRows().count, 6)
        }
    }
}
