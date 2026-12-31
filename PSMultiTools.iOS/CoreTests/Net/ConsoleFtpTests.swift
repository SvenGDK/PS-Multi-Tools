import XCTest
@testable import Core

final class ConsoleFtpTests: XCTestCase {
    private var server: TestFtpServer!
    private var connection: ConsoleFtp?
    private var local: DiskFolder!
    private let operation = Operation()

    override func setUpWithError() throws {
        server = try TestFtpServer()
        local = try temporaryFolder()
    }

    override func tearDown() {
        connection?.close()
        server.close()
    }

    private var ftp: ConsoleFtp {
        get throws {
            if let connection { return connection }
            let fresh = try ConsoleFtp.connect(server.address, operation)
            connection = fresh
            return fresh
        }
    }

    private func noise(_ count: Int) -> [UInt8] { CoreTests.noise(count, seed: UInt64(count)) }

    private func localPaths() throws -> [String] { try local.walk().map(\.path) }

    private func contentOf(_ name: String) throws -> [UInt8] { try XCTUnwrap(local.fileAt(name)).readAll() }

    /// Runs a block a little later on another thread.
    private func later(_ milliseconds: Int, _ block: @escaping () -> Void) {
        startThread("Test") {
            Thread.sleep(forTimeInterval: Double(milliseconds) / 1000)
            block()
        }
    }

    func testListsFoldersFirstAndSortsByName() throws {
        server.put("/data/b.txt", "12345").put("/data/A.txt", "1").folder("/data/zoo").folder("/data/Apps").put("/data/größe 100%20.bin", "123").put("/data/a;b=c.txt", "")
        let entries = try ftp.list("/data/", operation)
        XCTAssertEqual(entries.map(\.name), ["Apps", "zoo", "A.txt", "a;b=c.txt", "b.txt", "größe 100%20.bin"])
        XCTAssertEqual(entries.map(\.isFolder), [true, true, false, false, false, false])
        let file = try XCTUnwrap(entries.first { $0.name == "b.txt" })
        XCTAssertEqual(file.size, 5)
        XCTAssertEqual(file.path, "/data/b.txt")
        XCTAssertEqual(file.modified, 1_767_268_800_000)
    }

    func testListsTheSameWithoutMlsd() throws {
        server.put("/data/b c.txt", "12345").folder("/data/zoo").link("/data/link", "/data/zoo")
        func shown(_ entries: [FtpEntry]) -> [String] { entries.map { "\($0.name) \($0.isFolder) \($0.size)" } }
        let expected = shown(try ftp.list("/data", operation))
        for refuses in [false, true] {
            server.hasMlsd = refuses
            server.refusesMlsd = refuses
            let other = try ConsoleFtp.connect(server.address, operation)
            defer { other.close() }
            let entries = try other.list("/data", operation)
            XCTAssertEqual(shown(entries), expected)
            XCTAssertEqual(entries.first { $0.name == "link" }?.isLink, true)
            XCTAssertEqual(entries.filter { !$0.isLink }.compactMap(\.mode).sorted(), [644, 755])
            XCTAssertEqual(entries.first { !$0.isLink }?.owner, "root")
        }
    }

    func testAsksForRightsOnlyWhenTheyAreNeeded() throws {
        server.put("/data/a.txt", "1").put("/data/b.txt", "2")
        server.node("/data/b.txt")!.mode = 777
        XCTAssertNil(try ftp.list("/data", operation)[0].mode)
        XCTAssertEqual(try ftp.list("/data", operation, withRights: true).map(\.mode), [644, 777])
        XCTAssertEqual(server.commands.filter { $0 == "LIST" }.count, 1)
        server.hasRights = true
        XCTAssertEqual(try ftp.list("/data", operation, withRights: true).map(\.mode), [644, 777])
        XCTAssertEqual(server.commands.filter { $0 == "LIST" }.count, 1)
    }

    func testNamesTheReasonOfTheConsole() throws {
        XCTAssertEqual(userMessage { try ftp.list("/missing", operation) }, "/missing could not be listed. The console answered: 550 No such file or directory")
        XCTAssertEqual(userMessage { try ftp.deleteFile("/a", operation) }, "/a could not be deleted. The console answered: 550 No such file or directory")
        // The connection is still in step.
        XCTAssertEqual(try ftp.list("/", operation), [])
        XCTAssertEqual(server.connections.value, 1)
    }

    func testFindsFilesAndFolders() throws {
        server.put("/data/a.txt", "abc")
        XCTAssertEqual(try ftp.find("/data/a.txt", operation)?.size, 3)
        XCTAssertEqual(try ftp.find("/data", operation)?.isFolder, true)
        XCTAssertEqual(try ftp.find("/", operation)?.path, "/")
        XCTAssertNil(try ftp.find("/data/A.txt", operation))
        XCTAssertNil(try ftp.find("/none/a.txt", operation))
        XCTAssertTrue(try ftp.exists("/data/a.txt", operation))
    }

    func testReadsAndWritesSmallFiles() throws {
        let data = noise(300_000)
        server.put("/data/a.bin", data)
        XCTAssertEqual(try ftp.read("/data/a.bin", operation), data)
        XCTAssertNil(try ftp.read("/data/b.bin", operation))
        XCTAssertNil(try ftp.read("/none/b.bin", operation))
        XCTAssertEqual(userMessage { try ftp.read("/data/a.bin", operation, maxSize: 1024) }, "/data/a.bin is larger than 1.00 KB.")
        XCTAssertEqual(try ftp.read("/data/a.bin", operation), data)

        try ftp.write("/user/new/folder/x.ini", "abc".utf8Bytes, operation)
        XCTAssertEqual(server.text("/user/new/folder/x.ini"), "abc")
        try ftp.write("/user/new/folder/x.ini", [], operation)
        XCTAssertEqual(server.text("/user/new/folder/x.ini"), "")
        // The file is written in place, so it keeps its permissions on a real console.
        XCTAssertFalse(server.commands.contains { $0.hasPrefix("RNFR") })
    }

    func testReportsAFullConsole() throws {
        server.folder("/data").space = 1000
        XCTAssertEqual(userMessage { try ftp.write("/data/a.bin", noise(5000), operation) }, "/data/a.bin could not be written. The console answered: 552 No space left on device")
        XCTAssertTrue(userMessage { try ftp.uploadFile(MemorySource(noise(3_000_000)), "/data/b.bin", operation) }.contains("552 No space left on device"))
        XCTAssertFalse(server.exists("/data/b.bin.part"))
    }

    func testDownloadsAFileWithProgress() throws {
        let data = noise(3_000_001)
        server.put("/data/game.pkg", data)
        XCTAssertEqual(try ftp.downloadFile("/data/game.pkg", local, "copy.pkg", operation).readAll(), data)
        XCTAssertEqual(operation.progress.value.fraction, 1)
        XCTAssertEqual(try localPaths(), ["copy.pkg"])
        XCTAssertEqual(userMessage { try ftp.downloadFile("/data/none", local, "x", operation) }, "/data/none does not exist on the console.")
        XCTAssertEqual(userMessage { try ftp.downloadFile("/data", local, "x", operation) }, "/data is a folder, not a file.")
        XCTAssertEqual(try localPaths(), ["copy.pkg"])
    }

    func testContinuesADownloadAfterLostConnections() throws {
        let data = noise(2_000_000)
        server.put("/data/game.pkg", data)
        for resets in [false, true] {
            server.resets = resets
            server.dropAfter = 300_000
            server.drops = 5
            server.commands = []
            XCTAssertEqual(try ftp.downloadFile("/data/game.pkg", local, "game.pkg", operation).readAll(), data)
            XCTAssertEqual(server.drops, 0)
            XCTAssertGreaterThanOrEqual(server.commands.filter { $0.hasPrefix("REST ") }.count, 4)
        }
    }

    func testContinuesADownloadAfterALostDataConnection() throws {
        let data = noise(900_000)
        server.put("/data/game.pkg", data)
        server.dropsOnlyData = true
        server.dropAfter = 300_000
        server.drops = 2
        XCTAssertEqual(try ftp.downloadFile("/data/game.pkg", local, "game.pkg", operation).readAll(), data)
    }

    func testStartsADownloadAgainWhenTheServerDoesNotKnowRest() throws {
        let data = noise(900_000)
        server.put("/data/game.pkg", data).hasRest = false
        server.dropAfter = 500_000
        server.drops = 2
        XCTAssertEqual(try ftp.downloadFile("/data/game.pkg", local, "game.pkg", operation).readAll(), data)
    }

    func testGivesUpWhenNoDataArrivesAnyMore() throws {
        server.put("/data/game.pkg", noise(100_000))
        server.dropAfter = 0
        server.drops = 100
        XCTAssertEqual(userMessage { try ftp.downloadFile("/data/game.pkg", local, "game.pkg", operation) }, "game.pkg could not be downloaded. The connection to 127.0.0.1:\(server.port) was lost.")
        XCTAssertEqual(server.drops, 96)
        XCTAssertEqual(try localPaths(), [])
    }

    func testDownloadsAFolder() throws {
        let big = noise(700_000)
        server.put("/data/app/eboot.bin", big).put("/data/app/sce_sys/param.json", "{}").put("/data/app/sce_sys/empty", "").folder("/data/app/leer").put("/system/secret", "x")
        server.link("/data/app/link", "/system")
        var lines: [String] = []
        let result = try ftp.downloadFolder("/data/app", local, Operation { lines.append($0) })
        XCTAssertEqual(result, FtpFolderResult(files: 3, bytes: 700_002, skipped: 0, failures: []))
        XCTAssertEqual(try localPaths(), ["eboot.bin", "leer", "sce_sys", "sce_sys/empty", "sce_sys/param.json"])
        XCTAssertEqual(try contentOf("eboot.bin"), big)
        XCTAssertEqual(lines, ["/data/app/link is a link and was left out."])

        server.put("/data/app/sce_sys/param.json", "{ }")
        XCTAssertEqual(try ftp.downloadFolder("/data/app", local, operation, skipComplete: true), FtpFolderResult(files: 1, bytes: 3, skipped: 2, failures: []))
        XCTAssertEqual(try ftp.downloadFolder("/data/app", local, operation) { $0.name == "eboot.bin" }, FtpFolderResult(files: 1, bytes: 700_000, skipped: 0, failures: []))
    }

    func testTriesAllFilesOfAFolder() throws {
        server.put("/data/a", "1").put("/data/b", "22").put("/data/c", "333")
        server.refused.insert("/data/b")
        let result = try ftp.downloadFolder("/data", local, operation, keepGoing: true)
        XCTAssertEqual(result.files, 2)
        XCTAssertEqual(result.bytes, 4)
        XCTAssertEqual(result.failures, [FtpFailure(path: "/data/b", reason: "b could not be downloaded. The console answered: 550 Permission denied")])
        XCTAssertEqual(try localPaths(), ["a", "c"])
        XCTAssertEqual(
            userMessage { try ftp.downloadFolder("/data", local, operation) }, "1 of 3 files could not be downloaded. /data/b. b could not be downloaded. The console answered: 550 Permission denied"
        )
    }

    func testKeepsFilesApartThatGetTheSameName() throws {
        server.put("/data/a.txt", "1").put("/data/a.txt ", "22").put("/data/A.TXT", "333").put("/data/b/c?", "4444").put("/data/b/c*", "55555")
        XCTAssertEqual(try ftp.downloadFolder("/data", local, operation).files, 5)
        let copies = try local.walk().compactMap { path, entry in try (entry as? StorageFile).map { (path, try $0.readAll().text()) } }
        XCTAssertEqual(Set(copies.map(\.1)), ["1", "22", "333", "4444", "55555"])
        XCTAssertEqual(copies.map(\.0).filter { $0.hasPrefix("b/") }.sorted(), ["b/c_", "b/c_ (2)"])
        // The second run finds the same names.
        XCTAssertEqual(try ftp.downloadFolder("/data", local, operation, skipComplete: true).skipped, 5)
    }

    func testUploadsAFileUnderAnotherNameFirst() throws {
        let data = noise(2_500_000)
        server.put("/data/pkg/game.pkg", "old")
        let wasOldFileThere = Atomic(false)
        server.onCommand = { [server] in if $0.hasPrefix("RNFR") { wasOldFileThere.value = server!.text("/data/pkg/game.pkg") == "old" } }
        try ftp.uploadFile(MemorySource(data), "/data/pkg/game.pkg", operation)
        XCTAssertTrue(wasOldFileThere.value)
        XCTAssertEqual(server.data("/data/pkg/game.pkg"), data)
        XCTAssertEqual(server.paths, ["/data", "/data/pkg", "/data/pkg/game.pkg"])
        // Missing folders are created.
        try ftp.uploadFile(MemorySource([]), "/mnt/usb0/a/b/empty.bin", operation)
        XCTAssertEqual(server.text("/mnt/usb0/a/b/empty.bin"), "")
    }

    func testContinuesAnUploadAfterLostConnections() throws {
        let data = noise(2_000_000)
        server.folder("/data")
        for resets in [false, true] {
            server.resets = resets
            server.dropAfter = 400_000
            server.drops = 4
            server.commands = []
            try ftp.uploadFile(MemorySource(data), "/data/game.pkg", operation)
            XCTAssertEqual(server.data("/data/game.pkg"), data)
            XCTAssertTrue(server.commands.contains { $0.hasPrefix("APPE ") })
            XCTAssertEqual(server.paths, ["/data", "/data/game.pkg"])
        }
    }

    func testStartsAnUploadAgainWhenTheServerDoesNotKnowAppe() throws {
        let data = noise(900_000)
        server.folder("/data").hasAppend = false
        server.dropAfter = 500_000
        server.drops = 1
        try ftp.uploadFile(MemorySource(data), "/data/game.pkg", operation)
        XCTAssertEqual(server.data("/data/game.pkg"), data)
        XCTAssertEqual(server.commands.filter { $0.hasPrefix("STOR ") }.count, 2)
    }

    func testDoesNotCheckTheSizeOfSignedPrograms() throws {
        let program: [UInt8] = [0x4F, 0x15, 0x3D, 0x1D] + noise(1000)
        server.folder("/data").listedSizes["/data/eboot.bin.part"] = 700
        server.listedSizes["/data/eboot.bin"] = 700
        try ftp.uploadFile(MemorySource(program), "/data/eboot.bin", operation)
        try ftp.write("/data/eboot.bin", program, operation)
        XCTAssertEqual(server.data("/data/eboot.bin"), program)
        server.listedSizes["/data/a.bin"] = 700
        XCTAssertEqual(userMessage { try ftp.write("/data/a.bin", noise(1000), operation) }, "Only 700 of 1000 bytes of a.bin arrived. Check the free space on the console.")
    }

    func testUploadsAFolder() throws {
        try local.folder("app").folder("sce_sys").write("param.json", "{}".utf8Bytes)
        _ = try local.folder("app").folder("leer")
        try local.folder("app").write("eboot.bin", noise(600_000))
        server.put("/data/homebrew/app/eboot.bin", "old")
        let app = try local.folder("app")
        XCTAssertEqual(try ftp.uploadFolder(app, "/data/homebrew/app", operation), FtpFolderResult(files: 2, bytes: 600_002, skipped: 0, failures: []))
        XCTAssertEqual(server.paths.filter { $0.hasPrefix("/data/homebrew/app/") }, ["eboot.bin", "leer", "sce_sys", "sce_sys/param.json"].map { "/data/homebrew/app/" + $0 })
        XCTAssertEqual(server.data("/data/homebrew/app/eboot.bin")?.count, 600_000)

        server.refused.insert("/data/homebrew/app/eboot.bin.part")
        let partial = try ftp.uploadFolder(app, "/data/homebrew/app", operation, keepGoing: true)
        XCTAssertEqual(partial.files, 1)
        XCTAssertEqual(partial.failures.map(\.path), ["/data/homebrew/app/eboot.bin"])
        XCTAssertEqual(partial.bytes, 2, "Only the bytes of complete files count.")
    }

    func testRenamesFilesAndFolders() throws {
        server.put("/data/a.txt", "new").put("/data/b.txt", "old").put("/data/folder/x", "1")
        try ftp.rename("/data/a.txt", "/data/b.txt", operation)
        XCTAssertEqual(server.text("/data/b.txt"), "new")
        XCTAssertFalse(server.exists("/data/a.txt"))
        try ftp.rename("/data/folder", "/data/other", operation)
        XCTAssertEqual(server.text("/data/other/x"), "1")
        XCTAssertEqual(userMessage { try ftp.rename("/data/none", "/data/c", operation) }, "/data/none could not be renamed. The console answered: 550 No such file or directory")
    }

    func testReplacesAFileWhenTheConsoleRefusesIt() throws {
        server.replacesFiles = false
        for twice in [false, true] {
            server.answersTwice = twice
            server.put("/data/a.txt", "new").put("/data/b.txt", "old").folder("/data/folder")
            try ftp.rename("/data/a.txt", "/data/b.txt", operation)
            XCTAssertEqual(server.text("/data/b.txt"), "new")
            XCTAssertFalse(server.exists("/data/a.txt"))
            // The answers are still in step.
            XCTAssertEqual(try ftp.list("/data", operation).map(\.name), ["folder", "b.txt"])
        }
        XCTAssertEqual(userMessage { try ftp.rename("/data/b.txt", "/data/folder", operation) }, "/data/b.txt could not be renamed to folder. The console refused it.")
        XCTAssertEqual(server.text("/data/b.txt"), "new")
    }

    func testDeletesAFolderButNothingBehindALink() throws {
        for hidden in [false, true] {
            server.hidesLinks = hidden
            server.put("/user/save/keep.dat", "1").put("/data/app/a/b/c.txt", "1").put("/data/app/d.txt", "2").folder("/data/app/empty")
            server.link("/data/app/save", "/user/save").link("/data/app/file", "/user/save/keep.dat")
            try ftp.deleteFolder("/data/app", operation)
            XCTAssertEqual(server.paths, ["/data", "/user", "/user/save", "/user/save/keep.dat"])
        }
        XCTAssertEqual(userMessage { try ftp.deleteFolder("/", operation) }, "The root folder of the console cannot be deleted.")
        XCTAssertEqual(userMessage { try ftp.deleteFolder("/data/none", operation) }, "/data/none could not be listed. The console answered: 550 No such file or directory")
    }

    func testListsATreeWithoutEndlessLinks() throws {
        server.put("/data/a/b/c.txt", "1").link("/data/a/loop", "/data").put("/data/skip/x", "1")
        XCTAssertEqual(try ftp.listTree("/data", operation) { $0.name != "skip" }.map(\.path), ["/data/a", "/data/a/b", "/data/a/b/c.txt", "/data/a/loop"])
        server.hidesLinks = true
        var lines: [String] = []
        let tree = try ftp.listTree("/data/a", Operation { lines.append($0) }) { $0.name != "skip" && $0.name != "b" }
        XCTAssertTrue((60...200).contains(tree.count))
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].hasSuffix("is nested too deeply and was left out."))
    }

    func testSendsRawCommands() throws {
        server.put("/data/a.elf", "1")
        XCTAssertEqual(try ftp.sendCommand("SITE CHMOD 755 /data/a.elf", operation), "Permissions changed.")
        XCTAssertEqual(server.node("/data/a.elf")?.mode, 755)
        XCTAssertEqual(userMessage { try ftp.sendCommand("MTRW", operation) }, "The console refused the command MTRW. The console answered: 502 Command not implemented.")
        let reply = try ftp.tryCommand("MTRW", operation)
        XCTAssertFalse(reply.isAccepted)
        XCTAssertEqual(reply.text, "Command not implemented.")
        XCTAssertEqual(userMessage { try ftp.deleteFile("/data/a\r\nDELE /data/a.elf", operation) }, "Names with line breaks cannot be used on the console.")
        XCTAssertTrue(server.exists("/data/a.elf"))
    }

    func testConnectsAgainAfterTheConsoleWasAway() throws {
        server.put("/data/a.txt", "abc")
        XCTAssertTrue(try ftp.exists("/data/a.txt", operation))
        server.disconnectAll()
        XCTAssertEqual(try ftp.read("/data/a.txt", operation)?.text(), "abc")
        XCTAssertEqual(server.connections.value, 2)
        XCTAssertTrue(try ftp.isAlive(operation))
        server.close()
        XCTAssertFalse(try ftp.isAlive(operation))
        XCTAssertEqual(userMessage { try ftp.list("/", operation) }, "No connection to 127.0.0.1:\(server.port). Start the FTP payload on the console and check the address.")
    }

    func testChecksTheLogin() throws {
        server.user = "ps5"
        server.password = "geheim"
        try ConsoleFtp.connect(server.address, operation).close()
        var wrong = server.address
        wrong.password = "falsch"
        XCTAssertEqual(userMessage { try ConsoleFtp.connect(wrong, operation) }, "The FTP server at 127.0.0.1:\(server.port) refused the user name or password.")
        XCTAssertEqual(userMessage { try ConsoleFtp.connect(FtpAddress(host: " ", port: 2121), operation) }, "Enter the IP address of the console first.")
        XCTAssertEqual(userMessage { try ConsoleFtp.connect(FtpAddress(host: "192.168.0", port: 2121), operation) }, "192.168.0 is not a valid IP address.")
    }

    func testFindsThePortOfTheServer() throws {
        let free = try TcpServer(port: 0, address: IPv4("127.0.0.1")!)
        free.close()
        let found = try ConsoleFtp.connectToAny(server.address, operation)
        XCTAssertEqual(found.port, server.port)
        found.close()
        // A program of this computer that uses one of the two usual ports is left alone.
        try XCTSkipUnless(TestFtpServer.usualPortsAreFree())
        var closed = server.address
        closed.port = free.port
        XCTAssertEqual(
            userMessage { try ConsoleFtp.connectToAny(closed, operation) }, "No FTP server answers at 127.0.0.1, ports \(free.port), 2121, 1337. Start the FTP payload on the console and check the address."
        )
    }

    func testCancelsADownloadAndStaysUsable() throws {
        server.put("/data/game.pkg", noise(4_000_000)).delay = 50
        let job = Operation()
        later(400) { job.cancel() }
        let start = uptime
        assertThrows(CancellationException.self) { try ftp.downloadFile("/data/game.pkg", local, "game.pkg", job) }
        XCTAssertLessThan(uptime - start, 1500)
        XCTAssertEqual(try localPaths(), [])
        server.delay = 0
        XCTAssertTrue(try ftp.exists("/data/game.pkg", operation))
    }

    func testCancelsAnUploadAndRemovesThePartialFile() throws {
        server.folder("/data").delay = 50
        let job = Operation()
        later(400) { job.cancel() }
        assertThrows(CancellationException.self) { try ftp.uploadFile(MemorySource(noise(20_000_000)), "/data/game.pkg", job) }
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(server.paths, ["/data"])
        server.delay = 0
        XCTAssertEqual(try ftp.list("/data", operation), [])
    }

    func testKeepsSpacesAtTheEndsOfNames() throws {
        for hasMlsd in [true, false] {
            server.hasMlsd = hasMlsd
            server.disconnectAll()
            server.put("/data/a", "short").put("/data/a ", "long").put("/data/ b", "front").put("/data/dir /x", "1")
            XCTAssertEqual(try ftp.list("/data", operation).map(\.name), ["dir ", " b", "a", "a "])
            XCTAssertEqual(try ftp.list("/data", operation).last?.path, "/data/a ")
            XCTAssertEqual(try ftp.read("/data/a ", operation)?.text(), "long")
            try ftp.deleteFile("/data/a ", operation)
            XCTAssertEqual(server.text("/data/a"), "short")
            try ftp.deleteFolder("/data/dir ", operation)
            XCTAssertEqual(server.paths, ["/data", "/data/ b", "/data/a"])
        }
    }

    /// Such files have the same name on this device. None may take the place of the other, also not when the download continues later.
    func testDownloadsFilesWhoseNamesDifferOnlyInASpace() throws {
        let paths = ["/data/a", "/data/a ", "/data/ a", "/data/A", "/data/dir/x.txt", "/data/dir /x.txt"]
        for path in paths { server.put(path, path) }
        for run in 0..<2 {
            let result = try ftp.downloadFolder("/data", local, operation, skipComplete: true)
            XCTAssertEqual([result.files, result.skipped], run == 0 ? [6, 0] : [0, 6])
            XCTAssertEqual(try local.walk().compactMap { try ($0.entry as? StorageFile)?.readAll().text() }.sorted(), paths.sorted())
        }
    }

    func testAcceptsARenameWhoseAnswerWasLost() throws {
        server.put("/data/a.txt", "new")
        _ = try ftp.exists("/", operation)
        let isFirst = Atomic(true)
        server.onCommand = { [server] in
            if !$0.hasPrefix("RNTO") || !isFirst.value { return }
            isFirst.value = false
            // The server renames, but its answer does not arrive.
            server!.move("/data/a.txt", "/data/b.txt")
            server!.disconnectAll()
        }
        try ftp.rename("/data/a.txt", "/data/b.txt", operation)
        XCTAssertEqual(server.text("/data/b.txt"), "new")
    }

    func testAcceptsDeletionsWhoseAnswerWasLost() throws {
        server.put("/data/a/b.txt", "1").put("/data/a/c.txt", "1").put("/data/d.txt", "1")
        _ = try ftp.exists("/", operation)
        // The server loses the connection after every single deletion.
        server.onDeleted = { [server] in server!.disconnectAll() }
        try ftp.deleteFile("/data/d.txt", operation)
        try ftp.deleteFolder("/data/a", operation)
        XCTAssertEqual(server.paths, ["/data"])
    }

    func testListsAFolderBetweenTwoFilesOfATransfer() throws {
        for i in 0..<60 { server.put("/data/\(i).txt", "1") }
        server.delay = 30
        let ftp = try ftp
        let long = Operation()
        let isDone = CountDown()
        startThread("Transfer") { [local] in
            quietly { try ftp.downloadFolder("/data", local!, long) }
            isDone.countDown()
        }
        Thread.sleep(forTimeInterval: 0.3)
        for _ in 0..<3 { XCTAssertEqual(try ftp.list("/data", operation).count, 60) }
        XCTAssertFalse(isDone.wait(milliseconds: 0), "The lists had to wait for the complete folder.")
        long.cancel()
        XCTAssertTrue(isDone.wait(milliseconds: 5000))
    }

    /// A folder that cannot take one of the files.
    private final class PickyFolder: StorageFolder {
        private let folder: DiskFolder
        private let limit: Int?

        init(_ folder: DiskFolder, free: Int? = nil) {
            self.folder = folder
            limit = free
        }

        var name: String { folder.name }
        var modified: Int { folder.modified }
        var location: String { folder.location }
        var identity: String { folder.identity }
        var free: Int? { limit ?? folder.free }

        func rename(_ name: String) throws -> StorageEntry { try folder.rename(name) }

        func delete() throws { try folder.delete() }

        func list() throws -> [StorageEntry] { try folder.list() }

        func folder(_ name: String) throws -> StorageFolder { try folder.folder(name) }

        func create(_ name: String) throws -> PendingFile {
            if name == "b" { throw IOException("Not allowed here.") }
            return try folder.create(name)
        }
    }

    func testGoesOnWhenAFileCannotBeSaved() throws {
        server.put("/data/a", "1").put("/data/b", "22").put("/data/c", "333")
        let result = try ftp.downloadFolder("/data", PickyFolder(local), operation, keepGoing: true)
        XCTAssertEqual(result.files, 2)
        XCTAssertEqual(result.failures, [FtpFailure(path: "/data/b", reason: "The file could not be saved. Not allowed here.")])
    }

    func testContinuingAFolderOnlyNeedsSpaceForTheRest() throws {
        server.put("/data/A.bin", noise(3000)).put("/data/c/d.bin", noise(2000))
        XCTAssertTrue(userMessage { try ftp.downloadFolder("/data", PickyFolder(local, free: 4000), operation) }.hasPrefix("Not enough space in "))
        XCTAssertEqual(try localPaths(), [])
        // The name can be written in another way on a drive that comes from somewhere else.
        try local.write("a.bin", noise(3000))
        XCTAssertEqual(try ftp.downloadFolder("/data", PickyFolder(local, free: 4000), operation, skipComplete: true), FtpFolderResult(files: 1, bytes: 2000, skipped: 1, failures: []))
        XCTAssertEqual(try contentOf("c/d.bin"), noise(2000))
    }

    func testDoesNotWaitLongForAConsoleThatHangsAfterACancel() throws {
        server.folder("/data").delay = 50
        let job = Operation()
        later(400) { [server] in
            server!.isSilent = true
            job.cancel()
        }
        let start = uptime
        assertThrows(CancellationException.self) { try ftp.uploadFile(MemorySource(noise(20_000_000)), "/data/game.pkg", job) }
        XCTAssertLessThan(uptime - start, 8000, "The page waits for a dead console.")
    }

    func testCancelsAJobThatWaitsForAnotherOne() throws {
        server.put("/data/game.pkg", noise(8_000_000)).delay = 100
        let ftp = try ftp
        let long = Operation()
        let isDone = CountDown()
        startThread("Transfer") { [local] in
            quietly { try ftp.downloadFile("/data/game.pkg", local!, "game.pkg", long) }
            isDone.countDown()
        }
        Thread.sleep(forTimeInterval: 0.3)
        let waiting = Operation()
        later(300) { waiting.cancel() }
        let start = uptime
        assertThrows(CancellationException.self) { try ftp.list("/data", waiting) }
        XCTAssertLessThan(uptime - start, 1500)
        long.cancel()
        XCTAssertTrue(isDone.wait(milliseconds: 5000))
    }
}
