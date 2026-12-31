import XCTest
@testable import Core

/// Files and folders with the marks of all formats. The list with the results comes from the desktop program.
final class FileInspectorTests: XCTestCase {
    private func expected(_ group: String) throws -> [(key: String, value: String)] {
        let lines = try Expected.text("discs/inspect.txt").lines().filter { $0.hasPrefix(group) }
        XCTAssertFalse(lines.isEmpty)
        return lines.map { (String($0.substringBefore("=").dropFirst(group.count)), $0.substringAfter("=")) }
    }

    /// The desktop program writes the kinds with a capital letter.
    private func name(_ entry: StorageEntry) -> String { FileInspector.identify(entry).rawValue.capitalizedFirst }

    func testRecognizesFiles() throws {
        for (key, value) in try expected("file ") {
            let parts = key.components(separatedBy: "|")
            var data = bytes(try XCTUnwrap(Int(parts[1])))
            for place in parts[2].components(separatedBy: ",") where !place.isEmpty {
                let (offset, hex) = (place.substringBefore(":"), place.substringAfter(":"))
                data.put(try XCTUnwrap(Int(offset)), try XCTUnwrap(parseHex(hex)))
            }
            XCTAssertEqual(name(FormatSamples.File(parts[0], data)), value, key)
        }
    }

    func testRecognizesFolders() throws {
        for (key, value) in try expected("folder ") {
            let root = FormatSamples.Folder("root")
            for line in key.components(separatedBy: "|") where !line.isEmpty {
                let path = line.substringBefore(">")
                var folder = root
                for part in path.components(separatedBy: "/").dropLast() { folder = try XCTUnwrap(try folder.folder(part) as? FormatSamples.Folder) }
                folder.put(FormatSamples.File(path.substringAfterLast("/"), line.substringAfter(">", "").utf8Bytes))
            }
            XCTAssertEqual(name(root), value, key)
        }
    }

    func testRecognizesDiscImagesByTheirContent() throws {
        for (key, value) in try expected("disc ") {
            XCTAssertEqual(name(FormatSamples.File("x.dat", try Zlib.gunzip(Expected.bytes("discs/inspect/\(key).gz")))), value, key)
        }
    }

    func testACueSheetMakesSoundTracksAPartOfItsDisc() {
        func kinds(_ names: String...) -> [FileKind] { FileInspector.identify(names.map { FormatSamples.File($0, bytes(2352 * 4)) }).map(\.kind) }
        XCTAssertEqual(kinds("Game (Track 02).bin", "Game (Track 03).img"), [.payload, .payload])
        XCTAssertEqual(kinds("Game (Track 02).bin", "Game (Track 03).IMG", "Game.cue"), [.rawImage, .rawImage, .cue])
        // Other files next to a sheet stay what they are.
        XCTAssertEqual(kinds("Game.cue", "loader.jar", "Game.66600"), [.cue, .payload, .unknown])
    }

    private final class UnreadableFile: StorageFile, RandomSource {
        let name = "x.iso"
        let size = 100_000
        let modified = 0
        let location = ""
        let identity = ""

        func open() throws -> RandomSource { self }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { throw IOException("The drive is gone.") }

        func edit() throws -> RandomTarget { throw IOException() }

        func replace(_ data: [UInt8]) throws { throw IOException() }

        func rename(_ name: String) throws -> StorageEntry { throw IOException() }

        func delete() throws { throw IOException() }
    }

    func testNeverFails() throws {
        XCTAssertEqual(FileInspector.identify(UnreadableFile()), .unknown)
        // Thousands of lists inside of each other
        XCTAssertEqual(FileInspector.identify(FormatSamples.File("app.json", ("{\"pieces\":" + String(repeating: "[", count: 200_000)).utf8Bytes)), .unknown)
        // Images with damage at every place of their tables
        let iso = try Zlib.gunzip(Expected.bytes("discs/inspect/ps3b.gz"))
        let file = FormatSamples.File("x.iso", iso)
        for position in stride(from: 16 * 2048, to: iso.count, by: 7) {
            file.data[position] ^= 0xFF
            _ = FileInspector.identify(file)
            file.data[position] = iso[position]
        }
    }

    func testFindsFilesOfFoldersInUpperAndLowerCase() throws {
        let game = FormatSamples.Folder("game")
        try XCTUnwrap(game.folder("SCE_SYS") as? FormatSamples.Folder).put(FormatSamples.File("Param.JSON", []))
        XCTAssertEqual(FileInspector.identify(game), .ps5Folder)
        // The console takes the one with the exact name.
        try XCTUnwrap(game.folder("sce_sys") as? FormatSamples.Folder).put(FormatSamples.File("param.sfo", "CUSA00001".utf8Bytes))
        XCTAssertEqual(FileInspector.identify(game), .ps4Folder)
    }

    func testNamesEveryKind() {
        for kind in FileKind.allCases {
            XCTAssertFalse(kind.label.isEmpty)
            XCTAssertEqual(kind.isFolder, kind.rawValue.hasSuffix("Folder"), kind.rawValue)
        }
        XCTAssertEqual(FileKind.unknown.label, "Unknown file")
        XCTAssertEqual(FileKind.allCases.filter { $0.label == "Unknown file" }, [.unknown])
    }
}
