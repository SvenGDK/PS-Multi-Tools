import XCTest
@testable import Core

final class DiscKeysTests: XCTestCase {
    private let key = "0123456789ABCDEFABCDEF0011223344"

    private func expected(_ start: String) throws -> [(key: String, value: String)] {
        let values = try Ps3Samples.expected("ps3.txt").filter { $0.key.hasPrefix(start) }
        XCTAssertFalse(values.isEmpty, start)
        return values.sorted { $0.key < $1.key }
    }

    func testReadsKeysFromText() throws {
        for (name, value) in try expected("key ") {
            let text = name.dropFirst(4).replacingOccurrences(of: "\\t", with: "\t")
            // Without folders there are no paths of key files.
            let wanted = value.contains("does not exist") ? "null ! This is not a disc key. A key has 32 characters from 0 to 9 and A to F." : value
            XCTAssertEqual("\(DiscKeys.parse(text) ?? "null") \(try Ps3Samples.attempt { try DiscKeys.fromInput(text) })", wanted, name)
        }
    }

    func testReadsKeyFiles() throws {
        let folder = try temporaryFolder()
        for (line, value) in try expected("keyfile ") {
            let parts = line.components(separatedBy: " ")
            let data = parseHex(parts[2])!
            let size = Int(parts[3])!
            let file = try folder.testFile(parts[1], Array(data.prefix(size)) + bytes(max(0, size - data.count)))
            XCTAssertEqual(try Ps3Samples.attempt { try DiscKeys.readFile(file) }, value, line)
        }
    }

    func testReadsTableWithKeys() throws {
        let folder = try temporaryFolder()
        let table = try folder.testFile("dkeydb.html", Ps3Samples.resource("ps3/dkeydb.html"))
        let lines = try DiscKeys.readTable(table).map { "\($0.titleId)|\($0.name)|\($0.size)|\($0.key)" }
        XCTAssertEqual(lines.joined(separator: "\n"), try Ps3Samples.expected("ps3.txt")["table"])
        for (line, value) in try expected("find ") {
            let parts = line.dropFirst(5).components(separatedBy: "|")
            if ["a.iso", "d.iso"].contains(parts[0]) { continue }
            let found = try DiscKeys.find(folder.testFile(parts[0], []), .none, parts[1], Int(parts[2])!, table: table)
            XCTAssertEqual(found.map { "\($0.key) \($0.source)" } ?? "null", value, line)
        }
    }

    func testFindsKeyFilesNextToTheImageAndInOtherFolders() throws {
        let root = try temporaryFolder()
        let iso = try root.testFile("Game.iso.0", [])
        let other = try temporaryFolder()
        func find() throws -> DiscKey? { try DiscKeys.find(iso, Neighbours(folder: root), "BLES01234", 1, keyFolder: other) }
        XCTAssertNil(try find())
        try other.testFile("Game.key", Ps3Samples.noise(1, 16))
        XCTAssertEqual(try find()?.source.suffix(8), "Game.key")
        try root.testFile("REDKEY/Game.dkey", key.lowercased().utf8Bytes)
        XCTAssertEqual(try find()?.key, key)
        // A damaged file does not hide the good one.
        try root.testFile("Game.dkey", "nothing".utf8Bytes)
        XCTAssertEqual(try find()?.key, key)
        try root.testFile("Game.key", Ps3Samples.noise(2, 16))
        XCTAssertEqual(try find()?.source.suffix(8), "Game.key")
        XCTAssertNotEqual(try find()?.key, key)
    }
}
