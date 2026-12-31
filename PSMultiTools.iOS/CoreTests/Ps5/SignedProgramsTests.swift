import XCTest
@testable import Core

final class SignedProgramsTests: XCTestCase {
    private let signed: [UInt8] = [0x4F, 0x15, 0x3D, 0x1D]
    private var program: [UInt8] = []
    private var library: [UInt8] = []
    private var folder: DiskFolder!
    private let log = Ps5Log()

    override func setUpWithError() throws {
        program = try Expected.bytes("media/program.elf")
        library = try Expected.bytes("media/library.prx")
        folder = try temporaryFolder()
    }

    private func signatureOf(_ data: [UInt8]) throws -> [UInt8] {
        let output = ByteArrayOutput()
        try FakeSigner.sign(MemorySource(data), output, Operation())
        return output.data
    }

    private func game() throws -> DiskFolder {
        let game = try folder.subfolder("game \(UUID().uuidString)")
        try game.put("eboot.bin", program)
        try game.put("data.bin", bytes(100))
        try game.put("sce_module/libc.prx", library)
        try game.put("sce_module/signed.sprx", signed)
        return game
    }

    private func data(_ game: DiskFolder, _ path: String) throws -> [UInt8]? { try game.fileAt(path)?.readAll() }

    private func countsOf(_ game: DiskFolder) throws -> [Int] {
        let content = try SignedPrograms.read(game, Operation())
        return [content.decrypted, content.signed, content.backups, content.older]
    }

    func testSignsAGameAndBringsTheOriginalsBack() throws {
        let game = try game()
        XCTAssertEqual(try countsOf(game), [2, 1, 0, 0])
        let result = try SignedPrograms.sign(game, true, false, log.operation())
        XCTAssertEqual(result.message, "2 programs were signed.")
        XCTAssertEqual(result.state, .good)
        XCTAssertEqual(log.lines, ["Signed eboot.bin", "Signed sce_module/libc.prx"])
        XCTAssertEqual(try data(game, "eboot.bin"), try signatureOf(program))
        XCTAssertEqual(try data(game, "eboot.bin.esbak"), program)
        XCTAssertEqual(try data(game, "sce_module/libc.prx.esbak"), library)
        XCTAssertEqual(try data(game, "sce_module/signed.sprx"), signed)
        XCTAssertEqual(try countsOf(game), [0, 3, 2, 0])
        XCTAssertEqual(
            userMessage { try SignedPrograms.sign(game, true, false, Operation()) }, "There are no decrypted programs in this folder. Signed ones do not have to be signed again."
        )

        XCTAssertEqual(try SignedPrograms.restore(game, Operation()).message, "2 programs were restored.")
        XCTAssertEqual(try data(game, "eboot.bin"), program)
        XCTAssertEqual(try data(game, "sce_module/libc.prx"), library)
        XCTAssertEqual(try countsOf(game), [2, 1, 0, 0])
        XCTAssertEqual(userMessage { try SignedPrograms.restore(game, Operation()) }, "There are no backups (.esbak) in this folder.")
    }

    func testKeepsOrReplacesOlderOriginals() throws {
        for replaces in [false, true] {
            let game = try game()
            let old: [UInt8] = [1, 2, 3]
            try game.put("eboot.bin.esbak", old)
            XCTAssertEqual(try countsOf(game), [2, 1, 1, 1])
            _ = try SignedPrograms.sign(game, true, replaces, Operation())
            XCTAssertEqual(try data(game, "eboot.bin.esbak"), replaces ? program : old)
            XCTAssertEqual(try Ps5Executables.identify(XCTUnwrap(game.fileAt("eboot.bin"))), .signed)
        }
        let game = try game()
        _ = try SignedPrograms.sign(game, false, false, Operation())
        XCTAssertEqual(try countsOf(game), [0, 3, 0, 0])
    }

    func testLeavesADamagedProgramUnchanged() throws {
        let game = try game()
        var broken = library
        broken[0x39] = 0x7F
        try game.put("sce_module/libc.prx", broken)
        let result = try SignedPrograms.sign(game, true, false, Operation())
        XCTAssertEqual(result.message, "1 program was signed. 1 program could not be signed and is unchanged. See the log.")
        XCTAssertEqual(result.state, .warning)
        XCTAssertEqual(try data(game, "sce_module/libc.prx"), broken)
        XCTAssertEqual(try game.subfolder("sce_module").entryNames, ["libc.prx", "signed.sprx"])

        let onlyBroken = try folder.subfolder("broken")
        try onlyBroken.put("a.prx", broken)
        XCTAssertEqual(try SignedPrograms.sign(onlyBroken, true, false, Operation()).state, .bad)
    }

    func testStopsWhenTheUserCancels() throws {
        let game = try game()
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try SignedPrograms.sign(game, true, false, operation) }
        try game.put("eboot.bin.esbak", program)
        assertThrows(CancellationException.self) { try SignedPrograms.restore(game, operation) }
        XCTAssertEqual(try data(game, "eboot.bin"), program)
        XCTAssertEqual(game.entryNames, ["eboot.bin", "eboot.bin.esbak", "data.bin", "sce_module"])
    }

    func testStopsInTheMiddleOfAProgram() throws {
        let game = try game()
        let operation = Operation()
        let observer = operation.progress.observe { if $0.status == "Signing sce_module/libc.prx" { operation.cancel() } }
        defer { observer.close() }
        assertThrows(CancellationException.self) { try SignedPrograms.sign(game, true, false, operation) }
        // The first program is complete, the second one as before.
        XCTAssertEqual(try data(game, "eboot.bin"), try signatureOf(program))
        XCTAssertEqual(try data(game, "sce_module/libc.prx"), library)
        XCTAssertEqual(try game.subfolder("sce_module").entryNames, ["libc.prx", "signed.sprx"])
    }
}
