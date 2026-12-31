import XCTest
@testable import Core

final class GameDumperTests: XCTestCase {
    private static let game = "\(GameDumper.mountFolder)/PPSA01325-app0"
    private var server: TestFtpServer!
    private var temporary: DiskFolder!
    private var output: DiskFolder!
    private let log = Atomic<[String]>([])
    private var operation: Core.Operation!

    override func setUpWithError() throws {
        server = try TestFtpServer()
        temporary = try temporaryFolder()
        output = DiskFolder(temporary.path + "/output")
        operation = Operation { [log] line in log.run { $0.append(line) } }
    }

    override func tearDown() { server.close() }

    /// The paths of all files below the folder of a result.
    private func files(_ outcome: Outcome) throws -> [String] {
        try XCTUnwrap(outcome.files.first as? DiskFolder).walk().filter { $0.entry is StorageFile }.map(\.path).sorted()
    }

    private func text(_ outcome: Outcome, _ path: String) throws -> String? { try XCTUnwrap(outcome.files.first as? DiskFolder).fileAt(path)?.readAll().text() }

    private func putGame() {
        let game = Self.game
        server.put("\(game)/eboot.bin", "program").put("\(game)/sce_sys/param.json", "{}").put("\(game)/sce_sys/trophy2/trophy00.ucp", "of the game")
            .put("\(game)/data/a.bin", bytes(100_000)).folder("\(game)/empty")
        server.folder("\(GameDumper.mountFolder)/PPSA01325-patch0").put("\(GameDumper.mountFolder)/file-app0", "x")
        server.put("/system_data/priv/appmeta/PPSA01325/trophy2/npbind.dat", "\u{1}NPWR12345_00\u{0}NPWR12345_00 NPWR99999_01")
        server.put("/system_data/priv/appmeta/PPSA01325/nptitle.dat", "title")
        server.put("/user/appmeta/PPSA01325/icon0.png", "icon").put("/user/trophy2/nobackup/conf/NPWR12345_00/TROPHY.UCP", "trophies")
        server.put("/user/np_uds/nobackup/conf/NPWR12345_00/uds.ucp", "uds")
    }

    func testFindsTrophyIdsLikeTheDesktopProgram() throws {
        let values = try TestValues("ps5/reference.txt")
        XCTAssertEqual(GameDumper.findTrophyIds(values["trophies.in"].latin1).joined(separator: "|"), values["trophies.out"])
        XCTAssertEqual(GameDumper.findTrophyIds(nil), [])
    }

    func testCopiesTheRunningGameAndItsMetadata() throws {
        putGame()
        let job = DumpJob(source: .gameAndMetadata, address: server.address, output: output)
        XCTAssertNil(try job.question())
        let outcome = try job.run(operation)
        XCTAssertEqual(outcome.state, .good, outcome.message)
        let folder = try XCTUnwrap(outcome.files.first as? DiskFolder)
        XCTAssertEqual(folder.path, output.path + "/Dumps/PPSA01325-app0")
        XCTAssertEqual(try files(outcome), [
            "data/a.bin", "eboot.bin", "sce_sys/icon0.png", "sce_sys/nptitle.dat", "sce_sys/param.json", "sce_sys/trophy2/TROPHY.UCP", "sce_sys/trophy2/npbind.dat",
            "sce_sys/trophy2/trophy00.ucp", "sce_sys/uds/uds00.ucp",
        ])
        // The file of the game itself stays.
        XCTAssertEqual(try text(outcome, "sce_sys/trophy2/trophy00.ucp"), "of the game")
        XCTAssertTrue(log.value.contains("Running game: PPSA01325-app0") && log.value.contains("Trophy ID: NPWR12345_00"))
        XCTAssertEqual(outcome.message, "9 files were copied (97.7 KB).")

        // Another dump gets its own folder, a continued one the same.
        let second = try DumpJob(source: .game, address: server.address, output: output).run(operation)
        XCTAssertEqual(second.files.first?.name, "PPSA01325-app0 (2)")
        XCTAssertEqual(try files(second).count, 4)
        server.commands.removeAll()
        let third = try DumpJob(source: .game, address: server.address, output: output, skipsComplete: true).run(operation)
        XCTAssertEqual(third.files.first?.identity, folder.identity)
        XCTAssertFalse(server.commands.contains { $0.hasPrefix("RETR") })
        XCTAssertEqual(third.message, "0 files were copied (0 B). 4 files were already complete.")
    }

    func testCopiesOnlyTheMetadata() throws {
        putGame()
        let target = try temporary.folder("target")
        let job = DumpJob(source: .metadata, address: server.address, target: target, output: output)
        let outcome = try job.run(operation)
        XCTAssertEqual(outcome.files.first?.identity, target.identity)
        XCTAssertEqual(try text(outcome, "sce_sys/trophy2/trophy00.ucp"), "trophies")
        XCTAssertEqual(try text(outcome, "sce_sys/uds/uds00.ucp"), "uds")
        XCTAssertEqual(try job.question(), "\(target.location) already contains files. Files with the same name are replaced.")
        XCTAssertNil(try DumpJob(source: .game, address: server.address, target: target, output: output, skipsComplete: true).question())
        XCTAssertNil(try DumpJob(source: .game, address: server.address, target: temporary.folder("empty"), output: output).question())
        server.folder("\(GameDumper.mountFolder)/PPSA00000-app0")
        XCTAssertEqual(userMessage { try DumpJob(source: .metadata, address: server.address, output: output).run(operation) }, "The console has no metadata for PPSA00000.")
        XCTAssertTrue(log.value.contains { $0.hasPrefix("Also mounted: PPSA01325-app0. To dump one of them, enter /mnt/sandbox/pfsmnt/PPSA01325-app0") })
    }

    func testReportsFilesThatCouldNotBeCopied() throws {
        putGame()
        server.refused.insert("\(Self.game)/eboot.bin")
        let outcome = try DumpJob(source: .game, address: server.address, output: output).run(operation)
        XCTAssertEqual(outcome.state, .warning)
        XCTAssertEqual(try files(outcome).count, 3)
        XCTAssertEqual(outcome.message, "3 files were copied (97.7 KB). 1 file could not be copied: eboot.bin. The log shows the reason.")
        XCTAssertTrue(log.value.contains { $0.contains("eboot.bin") })
    }

    func testCopiesDiscsAndFolders() throws {
        server.folder(GameDumper.discFolder).folder(GameDumper.mountFolder)
        XCTAssertEqual(userMessage { try DumpJob(source: .disc, address: server.address, output: output).run(operation) }, "There is no disc in the drive of the PS5.")
        let game = DumpJob(source: .game, address: server.address, output: output)
        XCTAssertEqual(userMessage { try game.run(operation) }, "No running game was found. Start the game on the PS5 and leave it open.")
        server.put("/mnt/disc/bd/param.json", "x").put("/data/folder/a/b.txt", "b").folder("/data/nothing")
        XCTAssertEqual(try files(DumpJob(source: .disc, address: server.address, output: output).run(operation)), ["bd/param.json"])
        let outcome = try DumpJob(source: .folder, address: server.address, folder: " /data/folder/ ", output: output).run(operation)
        XCTAssertEqual(outcome.files.first?.name, "folder")
        XCTAssertEqual(try files(outcome), ["a/b.txt"])
        let empty = DumpJob(source: .folder, address: server.address, folder: "/data/nothing", output: output)
        XCTAssertEqual(userMessage { try empty.run(operation) }, "The folder /data/nothing is empty.")
        XCTAssertEqual(try DumpJob(source: .folder, address: server.address, folder: "/", output: output).run(operation).files.first?.name, "PS5")
        for source in DumpSource.allCases { XCTAssertFalse(source.label.isEmpty || source.help.isEmpty) }
    }

    func testCopiesTheSystemLibraries() throws {
        let elf: [UInt8] = [0x7F, 0x45, 0x4C, 0x46]
        let job = DumpJob(source: .libraries, address: server.address, output: output)
        server.folder("/system/common/lib").folder("/system/priv/lib")
        XCTAssertEqual(userMessage { try job.run(operation) }, "No libraries were found. The FTP server has no access to /system.")
        server.put("/system/common/lib/libA.sprx", elf + bytes(100)).put("/system/common/lib/libB.sprx", [0x4F, 0x15, 0x3D, 0x1D] + bytes(50))
        server.put("/system/common/lib/notes.txt", "x")
        server.put("/system/priv/lib/libC.self", elf + bytes(10)).put("/system/priv/lib/libD.sbin", elf)
        server.refused.insert("/system/priv/lib/libD.sbin")
        XCTAssertNil(try job.question())
        let first = try job.run(operation)
        XCTAssertEqual(first.files.first?.name, "System libraries")
        XCTAssertEqual(try files(first), ["common/lib/libA.sprx", "common/lib/libB.sprx", "priv/lib/libC.self"])
        XCTAssertEqual(
            first.message,
            "3 files were copied (172 B). 1 file could not be copied: libD.sbin. The log shows the reason. "
                + "1 file is still encrypted. Use the FTP payload ftpsrv, which decrypts it.")
        XCTAssertEqual(first.state, .warning)
        XCTAssertTrue(log.value.contains("libB.sprx: 54 B (still encrypted)"))

        // Complete files are left out, also a decrypted one that has another size than the list says.
        server.refused.removeAll()
        server.listedSizes["/system/common/lib/libA.sprx"] = 5000
        server.commands.removeAll()
        let second = try job.run(operation)
        XCTAssertEqual(second.message, "1 file was copied (4 B). 3 files were already complete.")
        XCTAssertEqual(server.commands.filter { $0.hasPrefix("RETR") }, ["RETR /system/priv/lib/libD.sbin"])
    }

    // MARK: Programs

    private func receive(_ port: Int, target: StorageFolder? = nil) throws -> Outcome {
        try DumpJob(source: .programs, address: server.address, target: target, output: output, programPort: port).run(operation)
    }

    func testReceivesTheArchiveOfAPayload() throws {
        let archive = (0..<700_000).map { UInt8($0 % 251) } + bytes(1024)
        let folder = DiskFolder(output.path + "/Dumps/Programs")
        let complete = try TestTcpServer { try $0.write(archive) }
        defer { complete.close() }
        XCTAssertEqual(try receive(complete.port).message, "self-dump.tar was saved (\(ByteSize.format(archive.count))).")
        XCTAssertTrue(try folder.fileAt("self-dump.tar")?.readAll() == archive)

        // A broken connection keeps the complete archive of the earlier dump.
        func broken(_ data: [UInt8]) throws -> TestTcpServer {
            try TestTcpServer { socket in
                try socket.write(data)
                Thread.sleep(forTimeInterval: 0.3)
                socket.resetOnClose()
            }
        }
        let first = try broken(archive.part(0, 5000))
        defer { first.close() }
        let outcome = try receive(first.port, target: folder)
        XCTAssertEqual(outcome.state, .warning)
        XCTAssertEqual(outcome.message, "The connection was lost before the archive was complete. The received part was saved as self-dump (incomplete).tar (4.88 KB).")
        XCTAssertEqual(try folder.list().map(\.name).sorted(), ["self-dump (incomplete).tar", "self-dump.tar"])
        XCTAssertEqual(try folder.fileAt("self-dump.tar")?.size, archive.count)

        // The console often resets the connection at the end. The two empty blocks tell that nothing is missing.
        let second = try broken(archive.part(archive.count - 3000, 3000))
        defer { second.close() }
        XCTAssertEqual(try receive(second.port, target: folder).state, .good)
        XCTAssertEqual(try folder.fileAt("self-dump.tar")?.size, 3000)

        let empty = try TestTcpServer { _ in }
        defer { empty.close() }
        XCTAssertEqual(userMessage { try receive(empty.port) }, "The payload on the PS5 ended the connection without data. Start it again.")
        XCTAssertEqual(userMessage { try receive(1) }, "No connection to 127.0.0.1:1. Send a SELF dumper payload to the PS5 first.")
    }

    func testLeavesNothingBehindAfterACancel() throws {
        let folder = try temporary.folder("target")
        let payload = try TestTcpServer { socket in
            try socket.write(bytes(1000))
            _ = try socket.input.read()
        }
        defer { payload.close() }
        let job = Operation()
        startThread("Test") {
            Thread.sleep(forTimeInterval: 0.4)
            job.cancel()
        }
        assertThrows(CancellationException.self) { try GameDumper.receivePrograms("127.0.0.1", folder, job, port: payload.port) }
        XCTAssertEqual(try folder.list().map(\.name), [])
    }
}
