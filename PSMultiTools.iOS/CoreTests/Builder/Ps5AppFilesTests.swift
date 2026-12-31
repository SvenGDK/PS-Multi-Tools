import XCTest
@testable import Core

final class Ps5AppFilesTests: XCTestCase {
    private let param = #"{ "contentId": "UP9000-PPSA00000_00-PROSPERO00000000", "contentVersion": "01.002.003" }"#

    override func setUp() { BuildData.useAppFiles() }

    /// Files as "path=content". Without a content it is some text, and "/" at the end stands for a folder.
    private func folder(_ files: [String]) -> BuildData.MemoryFolder {
        let root = BuildData.MemoryFolder("App")
        for file in ["sce_sys/param.json=" + param] + files {
            var parts = file.substringBefore("=").components(separatedBy: "/")
            let name = parts.removeLast()
            let folder = parts.reduce(root) { $0.sub($1) }
            if !name.isEmpty { folder.put(name, file.substringAfter("=", "text").utf8Bytes) }
        }
        return root
    }

    private func read(_ files: String...) throws -> Ps5AppFiles { try Ps5AppFiles.of(folder(files), Operation()) }

    private func pathsOf(_ files: String...) throws -> [String] { try Ps5AppFiles.of(folder(files), Operation()).tree.files.map(\.path).filter { $0 != Ps5AppFiles.param } }

    func testCountAndSizeAreThoseOfAllFiles() throws {
        let files = try read("a.txt=12345", "b/c.txt=678")
        XCTAssertEqual(files.count, 3)
        XCTAssertEqual(files.size, 8 + param.utf8.count)
        XCTAssertEqual(try files.readParam().contentVersion, "01.002.003")
    }

    func testAFolderWithoutParamJsonIsNoApp() {
        let message = userMessage { try Ps5AppFiles.of(BuildData.MemoryFolder("Other"), Operation()) }
        XCTAssertEqual(message, "There is no sce_sys/param.json in Other. Choose the folder of an app or game.")
    }

    func testBackupsAndGeneratedFilesStayOut() throws {
        XCTAssertEqual(
            try pathsOf(
                "a.txt", "b/c.txt", "eboot.bin.bak", "eboot.bin.esbak", "b/lib.prx.BAK", "b/lib.sprx.psbak", "app.gp5", "sce_suppl/x/y.xml", "encrypted/a.pkg_0",
                "encrypted/deep/b.pkg_1", "sce_sys/license.dat", "sce_sys/param.sfo", "sce_sys/about/right.sprx", "sce_sys/deep/about/x.dat", "sce_sys/playgo-chunk.dat"
            ),
            ["a.txt", "b/c.txt"]
        )
        // Only files of a dump can be left out with their folder.
        XCTAssertEqual(try pathsOf("encrypted/a.pkg_0", "encrypted/level.dat"), ["encrypted/a.pkg_0", "encrypted/level.dat"])
        XCTAssertEqual(try pathsOf("decrypted/level.dat"), ["decrypted/level.dat"])
        XCTAssertEqual(try pathsOf("data/sce_suppl/a.txt"), ["data/sce_suppl/a.txt"])
    }

    func testPicturesOfTheConsoleAreUsedWhenTheOriginalsAreMissing() throws {
        XCTAssertEqual(
            try pathsOf("sce_sys/icon0.png", "sce_sys/icon0.dds", "sce_sys/PIC0.DDS", "sce_sys/keystone", "sce_sys/deep/pic1.dds"),
            ["sce_sys/icon0.png", "sce_sys/keystone", "sce_sys/pic0.dds"]
        )
    }

    func testSystemFilesAreFoundInAllSpellings() throws {
        let root = BuildData.MemoryFolder("App")
        root.sub("SCE_SYS").put("Param.json", param.utf8Bytes)
        let files = try Ps5AppFiles.of(root, Operation())
        XCTAssertEqual(try files.readParam().contentId, "UP9000-PPSA00000_00-PROSPERO00000000")
    }

    func testReadableCopiesOnlyTakeThePlaceOfEncryptedPrograms() throws {
        let encrypted = try SamplePrograms.make("self:app:encrypted:3000", 1)
        let right = try SamplePrograms.make("self:app:right:3000", 2)
        let copy = try SamplePrograms.make("elf:app:3000", 3)
        let root = folder(["eboot.bin", "Media/Lib.prx", "decrypted/eboot.bin", "decrypted/media/lib.prx", "decrypted/other.prx"])
        try root.file("eboot.bin").data = right
        try root.file("Media/Lib.prx").data = encrypted
        for path in ["eboot.bin", "media/lib.prx", "other.prx"] { try root.file("decrypted/" + path).data = copy }
        let files = try Ps5AppFiles.of(root, Operation())
        XCTAssertEqual(files.replacedPrograms, ["Media/Lib.prx"])
        XCTAssertEqual(files.tree.files.map(\.path), ["Media/Lib.prx", "eboot.bin", Ps5AppFiles.param])
        XCTAssertEqual(try files.tree.find("media/lib.prx")?.read(), copy)
        XCTAssertEqual(try files.tree.find("eboot.bin")?.read(), right)
        XCTAssertNil(try files.findProblem(Operation()))

        root.entries["decrypted"] = nil
        XCTAssertEqual(try Ps5AppFiles.of(root, Operation()).findProblem(Operation()), "Media/Lib.prx: The program is encrypted and cannot start.")
    }

    func testNamesThatWindowsDoesNotKnowAreRefused() {
        for name in ["a:b.txt", "what?.txt", "a|b", "line\nbreak"] {
            XCTAssertEqual(userMessage { try read(name) }, "\"\(name)\" cannot be used as a name in a package.")
        }
    }

    func testTwoNamesThatOnlyDifferInTheirCaseAreRefused() {
        let message = userMessage { try Ps5PackageBuilder.build(read("data/a.txt", "data/A.txt"), BuildData.MemoryFolder(), "a.pkg", Ps5PackageOptions(), Operation()) }
        XCTAssertEqual(message, "'data/a.txt' and 'data/A.txt' cannot be packed together. Upper and lower case are the same in a package.")
    }

    func testReadingALargeFolderCanBeCancelled() {
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try Ps5AppFiles.of(folder(["a/b/c.txt"]), operation) }
    }
}
