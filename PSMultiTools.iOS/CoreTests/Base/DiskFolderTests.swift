import XCTest
@testable import Core

final class DiskFolderTests: XCTestCase {
    private var folder: DiskFolder!

    override func setUpWithError() throws { folder = try temporaryFolder() }

    private func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    private func textOf(_ name: String) throws -> String { try String(contentsOfFile: folder.path + "/" + name, encoding: .utf8) }

    private func newFile(_ name: String, _ text: String = "") throws { try text.write(toFile: folder.path + "/" + name, atomically: false, encoding: .utf8) }

    func testANewFileAppearsWhenItIsComplete() throws {
        try newFile("a.txt", "old")
        do {
            let file = try folder.create("a.txt")
            defer { file.close() }
            try file.target.write(0, "new".utf8Bytes)
            XCTAssertEqual(try textOf("a.txt"), "old")
        }
        XCTAssertEqual(try textOf("a.txt"), "old")
        XCTAssertEqual(try names(), ["a.txt"])

        XCTAssertEqual(try folder.write("a.txt", "new".utf8Bytes).size, 3)
        XCTAssertEqual(try textOf("a.txt"), "new")
        XCTAssertEqual(try names(), ["a.txt"])
    }

    func testFindsFreeNames() throws {
        XCTAssertEqual(try folder.uniqueName("a.tar.gz"), "a.tar.gz")
        try newFile("a.tar.gz")
        XCTAssertEqual(try folder.uniqueName("a.tar.gz"), "a.tar (2).gz")
        try newFile("A.TAR (2).GZ")
        XCTAssertEqual(try folder.uniqueName("a.tar.gz"), "a.tar (3).gz")
        _ = try folder.folder("Game 1.0")
        XCTAssertEqual(try folder.uniqueName("Game 1.0", isFolder: true), "Game 1.0 (2)")
    }

    func testDoesNotTouchAFileThatItMustNotChange() throws {
        try newFile("a.txt", "other app")
        XCTAssertFalse(folder.isLocked("a.txt"))
        XCTAssertFalse(folder.isLocked("b.txt"))
        chmod(folder.path + "/a.txt", 0o444)
        XCTAssertTrue(folder.isLocked("a.txt"))
        userMessage { try folder.create("a.txt") }
        userMessage { try folder.requireUnlocked("a.txt") }
        XCTAssertEqual(try folder.uniqueName("a.txt"), "a (2).txt")
        XCTAssertEqual(try textOf("a.txt"), "other app")
        XCTAssertEqual(try names(), ["a.txt"])
    }

    func testRenamesWithoutReplacingAnotherFile() throws {
        try newFile("a.txt", "a")
        try newFile("b.txt", "b")
        let file = try XCTUnwrap(folder.find("a.txt"))
        userMessage { try file.rename("b.txt") }
        XCTAssertEqual(try file.rename("A.TXT").name, "A.TXT")
        XCTAssertEqual(try names(), ["A.TXT", "b.txt"])
        XCTAssertEqual(try textOf("b.txt"), "b")
    }

    func testFollowsPathsInsideOfTheFolder() throws {
        let writer = FolderWriter(folder)
        try writer.write("sce_sys/about/right.sprx", bytes(3))
        try writer.write("sce_sys\\param.json", bytes(2))
        XCTAssertEqual(try folder.fileAt("SCE_SYS/about/right.sprx")?.size, 3)
        XCTAssertNil(try folder.fileAt("sce_sys/about"))
        XCTAssertNil(try folder.at("sce_sys/missing/file"))
        XCTAssertEqual(try folder.walk().map(\.path), ["sce_sys", "sce_sys/about", "sce_sys/about/right.sprx", "sce_sys/param.json"])
        for path in ["../a", "a/../../b", "a\\..\\b", "", "/"] { userMessage { try writer.create(path) } }
        XCTAssertEqual(try names(), ["sce_sys"])
    }

    func testMakesNamesThatEveryDriveAccepts() {
        XCTAssertEqual(FileNames.clean("a:b?c"), "a-b_c")
        XCTAssertEqual(FileNames.clean(" name. . "), "name")
        XCTAssertEqual(FileNames.clean("..."), "file")
        XCTAssertEqual(FileNames.clean("\u{2066}Ga\u{0}me\u{2069}"), "Game")
        XCTAssertEqual(FileNames.clean("e\u{301}").unicodeScalars.map(\.value), [0xE9])
        XCTAssertEqual(FileNames.clean(String(repeating: "x", count: 300) + ".pkg"), String(repeating: "x", count: 180) + ".pkg")
        XCTAssertTrue(FileNames.split("x.pkg") == ("x", ".pkg"))
        XCTAssertTrue(FileNames.split(".nomedia") == (".nomedia", ""))
    }

    func testTellsPathsApartThatAreTheSame() {
        let paths = ["a.txt", "b/a.txt", "a.txt", "A.TXT", "b/a.txt", "a (2).txt", "c", "c"]
        XCTAssertEqual(FileNames.distinct(paths), ["a.txt", "b/a.txt", "a (2).txt", "A (3).TXT", "b/a (2).txt", "a (2) (2).txt", "c", "c (2)"])
        XCTAssertEqual(FileNames.distinct(["a", "A", "a"], ignoresCase: false), ["a", "A", "a (2)"])
    }

    func testLongNamesFitOnTheDriveInEveryLanguage() throws {
        for sign in ["x", "é", "日", "\u{1F600}", "\u{E17}\u{E35}\u{E48}"] {
            let name = FileNames.clean(String(repeating: sign, count: 300) + ".pkg")
            XCTAssertTrue(name.hasSuffix(".pkg"))
            XCTAssertEqual(try folder.write(name, [1]).readAll(), [1], name)
            // A large file has another name until it is complete.
            XCTAssertEqual(try folder.write(name, bytes(2 << 20)).size, 2 << 20, name)
        }
        XCTAssertEqual(try names().count, 5)
    }

    func testChangesAndDeletesFiles() throws {
        let file = try folder.write("a.txt", "one".utf8Bytes)
        try file.replace("two".utf8Bytes)
        XCTAssertEqual(try file.readAll().text(), "two")
        let target = try file.edit()
        try target.write(1, "oo".utf8Bytes)
        try target.truncate(2)
        target.close()
        XCTAssertEqual(try file.readAll().text(), "to")
        file.setModified(1_767_268_800_000)
        XCTAssertEqual(file.modified, 1_767_268_800_000)
        try file.delete()
        // A file that is gone already is no error.
        try file.delete()
        XCTAssertEqual(try names(), [])
        assertThrows(FileNotFoundException.self) { try file.open() }
        let inner = try folder.folder("a").folder("b")
        XCTAssertEqual(userMessage { try folder.create("a") }, "a is a folder, not a file.")
        try inner.write("c", [1])
        assertThrows(IOException.self) { try DiskFile(folder.path + "/a").open() }
        try folder.folder("a").delete()
        XCTAssertEqual(try names(), [])
        XCTAssertGreaterThan(folder.free ?? 0, 0)
        XCTAssertGreaterThan(DiskFolder(folder.path + "/not/there").free ?? 0, 0)
        XCTAssertEqual(try DiskFolder(folder.path + "/not/there").list().count, 0)
        XCTAssertTrue(userMessage { try folder.requireSpace(1 << 60) }.hasPrefix("Not enough space in "))
    }
}
