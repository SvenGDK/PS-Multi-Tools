import XCTest
@testable import Core

/// Release pages in memory: the version and the file of every project.
private final class ReleasesInMemory: ReleaseSource {
    var files: [String: (version: String, data: [UInt8])]
    var loads = 0
    /// Fails with this error when the newest version is looked up.
    var problem: Error?
    /// Ends the next download half way.
    var breaks = false

    init(_ files: [String: (version: String, data: [UInt8])]) { self.files = files }

    func find(_ repo: String, _ asset: String, _ operation: Core.Operation) throws -> ReleaseFile? {
        if let problem { throw problem }
        return files[repo].map { ReleaseFile(name: asset.replacingOccurrences(of: "*", with: "x"), url: "https://example.org/\(repo)", version: $0.version) }
    }

    func load(_ file: ReleaseFile, _ folder: StorageFolder, _ name: String, _ operation: Core.Operation) throws -> StorageFile {
        loads += 1
        let data = try XCTUnwrap(files[file.url.removePrefix("https://example.org/")]).data
        if !breaks { return try folder.write(name, data) }
        try folder.write("\(name).part", data.part(0, data.count / 2))
        throw IOException("connection lost")
    }
}

/// A ZIP archive with packed files, as the projects have it on their pages.
private func zip(_ entries: (name: String, text: String)...) -> [UInt8] {
    var output = [UInt8]()
    var list = [UInt8]()
    func add(_ target: inout [UInt8], _ values: [(value: Int, size: Int)]) {
        for (value, size) in values { for i in 0..<size { target.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
    }
    for entry in entries {
        let data = Array(entry.text.utf8)
        let packed = Zlib.pack(data, raw: true)
        let name = Array(entry.name.utf8)
        let common = [(20, 2), (0x800, 2), (8, 2), (0, 4), (crc32(data), 4), (packed.count, 4), (data.count, 4), (name.count, 2), (0, 2)]
        add(&list, [(0x0201_4B50, 4), (20, 2)] + common + [(0, 2), (0, 2), (0, 2), (0, 4), (output.count, 4)])
        list += name
        add(&output, [(0x0403_4B50, 4)] + common)
        output += name + packed
    }
    let start = output.count
    output += list
    add(&output, [(0x0605_4B50, 4), (0, 4), (entries.count, 2), (entries.count, 2), (list.count, 4), (start, 4), (0, 2)])
    return output
}

final class PayloadTests: XCTestCase {
    private var temporary: DiskFolder!
    private let log = Atomic<[String]>([])
    private var operation: Core.Operation!

    override func setUpWithError() throws {
        temporary = try temporaryFolder()
        operation = Operation { [log] line in log.run { $0.append(line) } }
    }

    @discardableResult
    private func file(_ name: String, _ data: [UInt8]? = nil) throws -> StorageFile { try FolderWriter(temporary).write(name, data ?? Array(name.utf8)) }

    /// The start of an ELF file for a processor.
    private func elf(_ machine: Int) -> [UInt8] {
        var data = bytes(64)
        data.put(0, [0x7F, 0x45, 0x4C, 0x46])
        data.putU16le(18, machine)
        return data
    }

    // MARK: Files

    func testKnowsPayloadsLikeTheDesktopProgram() throws {
        let values = try TestValues("ps5/reference.txt")
        let names = ["a.elf", "a.BIN", "a.jar", "a.Js", "a.lua", "a.txt", "elf"]
        let lines = names.map { "\($0):\(PayloadFiles.isPayload($0) ? "True" : "False"):\(PayloadFiles.defaultPort($0, 9021))" }
        XCTAssertEqual(lines.joined(separator: "|"), values["payloads.out"])
        XCTAssertEqual(PayloadFiles.mast1coreHeader(0x12_3456_789A).toHex(), values["payloads.header"])
    }

    func testFindsPayloadsAndWarnsAboutWrongOnes() throws {
        try file("files/a.elf").setModified(1_000_000)
        try file("files/sub/b.bin").setModified(3_000_000)
        try file("files/sub/c.txt")
        try file("files/d.lua").setModified(2_000_000)
        XCTAssertEqual(try PayloadFiles.find(temporary.folder("files"), operation).map(\.name), ["b.bin", "d.lua", "a.elf"])
        XCTAssertNil(try PayloadFiles.warning(file("good.elf", elf(0x3E)), .ps5))
        XCTAssertNil(try PayloadFiles.warning(file("any.bin"), .ps5))
        XCTAssertEqual(try PayloadFiles.warning(file("short.elf"), .ps5), "The file has the extension .elf but is not an ELF file.")
        XCTAssertEqual(try PayloadFiles.warning(file("ps2.elf", elf(8)), .ps5), "This is a program for the PS2. Send it to the mast1c0re loader on port 9045.")
        XCTAssertEqual(try PayloadFiles.warning(file("arm.elf", elf(0xB7)), .ps4), "This ELF file is not made for the PS4.")
    }

    // MARK: Queue

    func testSendsTheListInItsOrder() throws {
        let first = try TestTcpServer.receiver()
        defer { first.close() }
        let second = try TestTcpServer.receiver()
        defer { second.close() }
        let data = (0..<200_000).map { UInt8(truncatingIfNeeded: $0) }
        let files = try ["a.elf": file("a.elf", elf(0x3E)), "b.bin": file("b.bin", data), "game.elf": file("game.elf", elf(8))]
        let saved = Atomic("")
        let queue = PayloadQueue { files[$0] } onChange: { saved.value = $0 }
        XCTAssertEqual(try queue.add("x", file("a.txt"), .ps5), "a.txt is not a payload. ELF, BIN, JAR, JS and LUA files can be sent.")
        XCTAssertEqual(userMessage { try queue.run("127.0.0.1", first.port, .ps5, operation) }, "Add a payload first.")
        for name in ["a.elf", "b.bin", "game.elf"] { XCTAssertNil(queue.add(name, files[name]!, .ps5)) }
        let items = queue.items.value
        XCTAssertEqual(items.map(\.hint), [nil, nil, "This is a program for the PS2. Send it to the mast1c0re loader on port 9045."])
        queue.setPort(items[2].id, PayloadFiles.mast1corePort)
        XCTAssertTrue(queue.items.value[2].usesHeader)
        queue.setPort(items[2].id, second.port)
        queue.setDelay(items[1].id, 1)
        queue.move(items[1].id, false)
        queue.move(items[1].id, false)
        queue.move(items[2].id, true)
        func line(_ name: String, _ delay: Int, _ port: Int, _ header: Bool) -> String {
            "{\"Path\":\"\(name)\",\"Name\":\"\(name)\",\"Delay\":\(delay),\"Port\":\(port),\"Header\":\(header)}"
        }
        XCTAssertEqual(saved.value, "[\(line("b.bin", 1, 0, false)),\(line("a.elf", 0, 0, false)),\(line("game.elf", 0, second.port, true))]")

        XCTAssertEqual(try queue.run(" 127.0.0.1 ", first.port, .ps5, operation), "3 payloads were sent.")
        XCTAssertTrue(queue.items.value.allSatisfy { $0.state == .sent })
        XCTAssertTrue(first.awaitReceived(2) == [data, elf(0x3E)])
        XCTAssertEqual(second.awaitReceived(1), [PayloadFiles.mast1coreHeader(64) + elf(8)])
        XCTAssertTrue(log.value.contains("b.bin was sent to 127.0.0.1:\(first.port)."))

        let other = PayloadQueue {
            if $0 == "a.elf" { throw IOException("gone") }
            return files[$0]
        }
        other.load(saved.value, .ps5)
        XCTAssertEqual(other.items.value.map(\.name), ["b.bin", "a.elf", "game.elf"])
        XCTAssertEqual(other.items.value.map(\.delay), [1, 0, 0])
        XCTAssertEqual(other.items.value.map(\.port), [nil, nil, second.port])
        XCTAssertEqual(other.items.value[1].hint, "This file does not exist anymore.")
        XCTAssertEqual(
            userMessage { try other.run("127.0.0.1", first.port, .ps5, operation) }, "a.elf does not exist anymore. Remove the line or choose the file again.")
        XCTAssertEqual(first.connections.value, 2)
        other.remove(other.items.value[1].id)
        XCTAssertEqual(userMessage { try other.run("127.0.0.1", 0, .ps5, operation) }, "b.bin: enter a port from 1 to 65535.")
        try files["b.bin"]!.delete()
        other.check(.ps5)
        XCTAssertEqual(other.items.value[0].hint, "This file does not exist anymore.")
        for text in [nil, "", "{", "{}", "[1,{}]"] {
            other.load(text, .ps5)
            XCTAssertTrue(other.items.value.isEmpty)
        }
    }

    func testStopsAtTheFirstErrorAndAsksAgainForGoldHen() throws {
        let queue = PayloadQueue { _ in nil }
        for name in ["a.bin", "b.bin"] { XCTAssertNil(try queue.add(name, file(name), .ps4)) }
        let port = try TcpServer(port: 0).port
        XCTAssertEqual(
            userMessage { try queue.run("127.0.0.1", port, .ps4, operation) },
            "a.bin: No connection to 127.0.0.1:\(port). Check the address and that the service on the console is running. The payloads after it were not sent.")
        XCTAssertEqual(queue.items.value.map(\.state), [.failed, .waiting])

        var server: TestTcpServer?
        defer { server?.close() }
        var questions = 0
        let message = try queue.run("127.0.0.1", port, .ps4, operation) { question in
            questions += 1
            XCTAssertTrue(question.hasPrefix("The PS4 refuses the connection for a.bin. GoldHEN turns its BinLoader off"), question)
            server = try TestTcpServer.receiver(port: port)
            return true
        }
        XCTAssertEqual(message, "2 payloads were sent.")
        XCTAssertEqual(questions, 1)
        XCTAssertEqual(server?.awaitReceived(2).map { $0.text() }, ["a.bin", "b.bin"])
        server?.close()
        server = nil
        // The question is only for the PS4.
        let closed = try TcpServer(port: 0).port
        userMessage {
            try queue.run("127.0.0.1", closed, .ps5, operation) { _ in
                XCTFail("The question is only for the PS4.")
                return false
            }
        }
    }

    func testCanBeCancelledWhileItWaits() throws {
        let queue = PayloadQueue { _ in nil }
        XCTAssertNil(try queue.add("a.bin", file("a.bin"), .ps5))
        queue.setDelay(queue.items.value[0].id, 99_999)
        XCTAssertEqual(queue.items.value[0].delay, PayloadQueue.maxDelay)
        let job = Operation()
        startThread("Test") {
            Thread.sleep(forTimeInterval: 0.2)
            job.cancel()
        }
        let start = uptime
        assertThrows(CancellationException.self) { try queue.run("127.0.0.1", 1, .ps5, job) }
        XCTAssertLessThan(uptime - start, 2000)
        XCTAssertEqual(queue.items.value[0].state, .waiting)
        XCTAssertEqual(job.progress.value.status, "a.bin will be sent in 3600 s")
    }

    func testSendsPs2GamesWithAHeader() throws {
        let server = try TestTcpServer.receiver()
        defer { server.close() }
        let content = [UInt8](repeating: 5, count: 100_000)
        let game = try file("game.iso", content)
        XCTAssertEqual(
            Ps2GameSender.question(game, .ps5, "console"), "game.iso (97.7 KB) will be sent to the PS5 at console. The network game loader has to be running there.")
        XCTAssertEqual(try Ps2GameSender.sendGame(game, "127.0.0.1", operation, port: server.port), "The game was sent. Send the config file now if the game needs one.")
        XCTAssertEqual(try Ps2GameSender.sendConfig(file("game.conf"), "127.0.0.1", operation, port: server.port), "The config file was sent.")
        let received = server.awaitReceived(2)
        XCTAssertEqual(received.count, 2)
        XCTAssertTrue(received[0] == PayloadFiles.mast1coreHeader(100_000) + content)
        XCTAssertEqual(received[1].count, 12 + 9)
        XCTAssertFalse(Ps2GameSender.note.isEmpty)
    }

    // MARK: Store

    private func store(_ source: ReleaseSource) -> PayloadStore { PayloadStore(root: DiskFolder(temporary.path + "/store"), source: source) }

    private func get(_ store: PayloadStore, _ repo: String, _ asset: String) throws -> String { try store.get(repo, asset, operation).readAll().text() }

    func testKeepsTheNewestVersionOfAPayload() throws {
        let source = ReleasesInMemory(["a/b": ("v1", Array("one".utf8))])
        let store = store(source)
        XCTAssertEqual(try get(store, "a/b", "tool-*.bin"), "one")
        XCTAssertEqual(try get(store, "a/b", "tool-*.bin"), "one")
        XCTAssertEqual(source.loads, 1)
        source.files["a/b"] = ("v2/x", Array("two".utf8))
        XCTAssertEqual(try get(store, "a/b", "tool-*.bin"), "two")
        XCTAssertEqual(try DiskFolder(temporary.path + "/store/a b tool-").list().map { Pattern("[^0-9a-z]").replace($0.name, with: "_") }, ["v2_x"])

        // Without internet the last version is enough.
        source.problem = IOException("no internet")
        XCTAssertEqual(try get(store, "a/b", "tool-*.bin"), "two")
        XCTAssertTrue(log.value.contains { $0.hasPrefix("The newest version of a/b could not be looked up.") })
        XCTAssertTrue(log.value.last?.hasPrefix("Version v2") == true && log.value.last?.hasSuffix("from an earlier download is used.") == true)
        XCTAssertEqual(userMessage { try get(store, "c/d", "tool.bin") }, "tool.bin could not be downloaded from c/d on GitHub. Check the internet connection.")
        source.problem = CancellationException()
        assertThrows(CancellationException.self) { try get(store, "a/b", "tool-*.bin") }

        // A broken download does not replace the version that works.
        source.problem = nil
        source.files["a/b"] = ("v3", Array("three".utf8))
        source.breaks = true
        assertThrows(IOException.self) { try get(store, "a/b", "tool-*.bin") }
        source.problem = UserException("moved")
        XCTAssertEqual(try get(store, "a/b", "tool-*.bin"), "two")
        source.problem = nil
        source.breaks = false
        XCTAssertEqual(try get(store, "a/b", "tool-*.bin"), "three")
    }

    func testKeepsThePayloadsOfAReleaseApart() throws {
        let source = ReleasesInMemory(["a/b": ("v1", Array("game".utf8))])
        let store = store(source)
        XCTAssertEqual(try get(store, "a/b", "dump-game.elf"), "game")
        source.files["a/b"] = ("v1", Array("shell".utf8))
        XCTAssertEqual(try get(store, "a/b", "dump-shell.elf"), "shell")
        XCTAssertEqual(try get(store, "a/b", "dump-game.elf"), "game")
    }

    func testTakesThePayloadOutOfAnArchive() throws {
        let archive = zip(("readme.txt", "text"), ("other.elf", "other"), ("bin/", ""), ("bin/kstuff-toggle.elf", "payload"), ("download0.dat", "data"))
        let source = ReleasesInMemory(["a/b": ("v1", archive)])
        let store = store(source)
        XCTAssertEqual(try get(store, "a/b", "kstuff-toggle.zip"), "payload")
        XCTAssertEqual(try get(store, "a/b", "Y2JB_download0_*.zip"), "data")
        source.files["a/b"] = ("v2", zip(("readme.txt", "text")))
        XCTAssertEqual(userMessage { try get(store, "a/b", "kstuff-toggle.zip") }, "kstuff-toggle.zip contains no payload.")
        // Names that lead out of the folder are refused.
        source.files["a/b"] = ("v3", zip(("../../evil.elf", "x")))
        userMessage { try get(store, "a/b", "kstuff-toggle.zip") }
        XCTAssertNil(try DiskFolder(temporary.path + "/store").find("evil.elf"))
        XCTAssertNil(try temporary.find("evil.elf"))

        var damaged = zip(("a.elf", String(repeating: "x", count: 5000)))
        for i in 40..<60 { damaged[i] = 0x55 }
        var wrong = zip(("a.elf", "payload"))
        // The checksum stands in the list at the end of the archive.
        wrong[wrong.count - 22 - 46 - 5 + 16] ^= 1
        for data in [Array(zip(("a.elf", "payload")).prefix(40)), damaged, wrong] {
            source.files["a/b"] = ("v4", data)
            XCTAssertEqual(userMessage { try get(store, "a/b", "kstuff-toggle.zip") }, "kstuff-toggle.zip is not a readable archive.")
        }
    }

    // MARK: Actions

    func testRunsTheActionsOfTheStatusPage() throws {
        let store = store(ReleasesInMemory(["EchoStretch/kstuff-toggle": ("v1", zip(("kstuff-toggle.elf", "toggle")))]))
        let server = try TestTcpServer.receiver()
        defer { server.close() }
        XCTAssertEqual(
            try QuickAction.toggleKstuff.send(nil, "127.0.0.1", server.port, store, operation), "kstuff was turned off or on. Send the payload again to change back.")
        let message = try QuickAction.spoofFirmware.send(file("spoof.elf"), "127.0.0.1", server.port, store, operation)
        XCTAssertTrue(message.hasPrefix("The PS5 shows the highest firmware version now."), message)
        XCTAssertEqual(server.awaitReceived(2).map { $0.text() }, ["toggle", "spoof.elf"])
        XCTAssertEqual(
            userMessage { try QuickAction.spoofFirmware.send(nil, "127.0.0.1", 1, store, operation) }, "The file spoof.elf does not exist. It was part of PS Multi Tools 16.")
        XCTAssertEqual(BundledPayload.spoofer.missingTitle, "spoof.elf is missing")
        XCTAssertEqual(BundledPayload.spoofer.missingText, "The file spoof.elf does not exist. It was part of PS Multi Tools 16.")
        XCTAssertEqual(BundledPayload.kstuffToggle.missingText, "Download the newest version from github.com/EchoStretch/kstuff-toggle or choose the file.")
        XCTAssertEqual(BundledPayload.lapse.settingsKey, "payload.file.lapse.js")
        for action in QuickAction.allCases { XCTAssertFalse(action.title.isEmpty || action.help.isEmpty || action.button.isEmpty) }
        XCTAssertEqual(QuickAction.allCases.map { $0.page }, [nil, nil, nil, "/", "/fs/"])
    }
}
