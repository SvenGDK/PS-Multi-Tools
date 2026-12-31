import XCTest
@testable import Core

final class NetServerTests: XCTestCase {
    private let operation = Operation()
    private let log = TestLog()
    private var base: DiskFolder!
    private var root: DiskFolder!
    private var server: NetServer!

    override func setUpWithError() throws {
        base = try temporaryFolder()
        root = try base.testFolder("share")
        _ = try NetServerFolders.createStructure(root)
        server = try start()
    }

    override func tearDown() {
        server.close()
        server.waitForEnd()
    }

    private func start(_ share: NetServerShare? = nil, allowedHost: String? = nil, allowsWriting: Bool = false) throws -> NetServer {
        try NetServer.start(NetServerOptions(share: share ?? NetServerShare(folder: root), port: 0, allowedHost: allowedHost, allowsWriting: allowsWriting), log: log.add)
    }

    /// The console side of the protocol, for commands that the client of the app does not use.
    private final class Raw: Closeable {
        let socket: TcpSocket
        let input: BufferedInput

        init(_ port: Int) throws {
            socket = try TcpSocket(for: SocketAddress(IPv4("127.0.0.1")!, port: port))
            input = BufferedInput(socket.input)
            socket.timeout = 10_000
            try socket.connect(timeout: 5000)
        }

        @discardableResult
        func send(_ number: Int, _ path: String? = nil, _ prepare: (inout [UInt8]) -> Void = { _ in }) throws -> Raw {
            var command = bytes(16)
            command.putU16be(0, number)
            prepare(&command)
            let name = path?.utf8Bytes ?? []
            if path != nil { command.putU16be(2, name.count) }
            try socket.write(command + name)
            return self
        }

        func short() throws -> Int { try input.readExactly(2).u16be(0) }

        func int() throws -> Int { try input.readExactly(4).i32be(0) }

        func long() throws -> Int { try input.readExactly(8).i64be(0) }

        func open(_ path: String) throws -> Int {
            try send(0x1224, path)
            let size = try long()
            _ = try long()
            return size
        }

        func read(_ position: Int, _ count: Int, isCritical: Bool = false) throws -> [UInt8]? {
            try send(isCritical ? 0x1225 : 0x1227) {
                $0.putI32be(4, count)
                $0.putI64be(8, position)
            }
            let size = isCritical ? count : try int()
            return size < 0 ? nil : try input.readExactly(size)
        }

        func number(_ command: Int, _ path: String) throws -> Int { try send(command, path).int() }

        func write(_ part: [UInt8]) throws -> Int {
            try send(0x1229) { $0.putI32be(4, part.count) }
            try socket.write(part)
            return try int()
        }

        var isEnded: Bool { ((try? input.read()) ?? -1) < 0 }

        func close() { socket.close() }
    }

    private func raw<R>(_ other: NetServer? = nil, _ block: (Raw) throws -> R) throws -> R { try use(Raw((other ?? server).port), block) }

    private func client<R>(_ block: (NetIsoClient) throws -> R) throws -> R { try use(NetIsoClient.connect("127.0.0.1", server.port, operation), block) }

    @discardableResult
    private func file(_ path: String, _ data: [UInt8]) throws -> [UInt8] {
        try root.testFile(path, data)
        return data
    }

    private func waitFor(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) {
        let end = uptime + 5000
        while !condition() {
            if uptime > end { return XCTFail("The expected state did not come.", file: file, line: line) }
            Thread.sleep(forTimeInterval: 0.01)
        }
    }

    func testListsFoldersAndReadsFilesAsTheClientOfTheAppDoes() throws {
        let game = try file("PS3ISO/Big Game [BLES01234].iso", noise(3_000_000))
        try file("PS3ISO/Größe 日本.iso", bytes(5))
        try root.testFolder("PS3ISO/Sport")
        DiskFile(root.path + "/PS3ISO/Big Game [BLES01234].iso").setModified(1_600_000_000_000)
        try client { client in
            XCTAssertEqual(try client.list("/")?.filter(\.isFolder).count, 14)
            let entries = try XCTUnwrap(client.list("/PS3ISO"))
            XCTAssertEqual(entries.map(\.name), ["Big Game [BLES01234].iso", "Größe 日本.iso", "Sport"])
            XCTAssertEqual(entries.map(\.size), [3_000_000, 5, 0])
            XCTAssertEqual(entries[0].modified, 1_600_000_000_000)
            XCTAssertTrue(entries[2].isFolder)
            XCTAssertNil(try client.list("/PS3ISO/None"))
            XCTAssertNil(try client.list("/PS3ISO/Größe 日本.iso"))
            XCTAssertEqual(try client.sizeOfFolder("/".utf8Bytes), 3_000_005)

            let source = try XCTUnwrap(client.open(entries[0].path))
            XCTAssertEqual(try source.readAll(), game)
            XCTAssertEqual(try source.readAt(1234, 66), game.part(1234, 66))
            // Two files at the same time share one connection.
            let other = try XCTUnwrap(client.open(entries[1].path))
            XCTAssertEqual(try other.readAll().count, 5)
            XCTAssertEqual(try source.readAt(2_000_000, 900_000), game.part(2_000_000, 900_000))
            XCTAssertNil(try client.open("/PS3ISO/none.iso"))
            XCTAssertNil(try client.readFile("/PS3ISO/Größe 日本.iso".utf8Bytes, 4))
            XCTAssertEqual(try client.readFile("/ps3iso/GRÖßE 日本.ISO".utf8Bytes, 5)?.count, 5)
        }
        waitFor { self.log.lines.contains { $0.contains("/PS3ISO/Big Game [BLES01234].iso (2.86 MB)") } }
    }

    func testAnswersAllReadCommandsAsPs3netsrvDoes() throws {
        let data = try file("PSXISO/Game.bin", noise(100_000, seed: 2))
        DiskFile(root.path + "/PSXISO/Game.bin").setModified(1_600_000_000_000)
        try file("PSXISO/Sub/b.bin", bytes(3))
        try file("PSXISO/Sub/Deep/c.bin", bytes(4))
        try raw { raw in
            XCTAssertEqual(try raw.send(0x1224, "/PSXISO/Game.bin").long(), 100_000)
            XCTAssertEqual(try raw.long(), 1_600_000_000)
            XCTAssertEqual(try raw.read(500, 1000), data.part(500, 1000))
            XCTAssertEqual(try raw.read(500, 1000, isCritical: true), data.part(500, 1000))
            XCTAssertEqual(try raw.read(99_990, 1000), data.part(99_990, 10))
            XCTAssertEqual(try raw.read(100_000, 1000), [])
            XCTAssertEqual(try raw.read(1 << 40, 1000), [])
            XCTAssertEqual(try raw.read(Int.max, 1000), [])
            XCTAssertNil(try raw.read(-1, 1000))
            XCTAssertNil(try raw.read(Int.min, 1000))
            XCTAssertNil(try raw.read(0, (4 << 20) + 1))

            // The state of a file and of a folder.
            let state = try raw.send(0x1230, "/PSXISO/Game.bin").input.readExactly(33)
            XCTAssertEqual(state.i64be(0), 100_000)
            for i in 1...3 { XCTAssertEqual(state.i64be(i * 8), 1_600_000_000) }
            XCTAssertEqual(state[32], 0)
            XCTAssertEqual(try raw.send(0x1230, "/PSXISO/Sub").input.readExactly(33)[32], 1)
            XCTAssertEqual(try raw.send(0x1230, "/PSXISO/None").input.readExactly(33).i64be(0), -1)
            XCTAssertEqual(try raw.send(0x1231, "/PSXISO").long(), 100_007)
            XCTAssertEqual(try raw.send(0x1231, "/None").long(), -1)

            // Entries one after the other, in both forms.
            XCTAssertEqual(try raw.number(0x122A, "/PSXISO"), 0)
            XCTAssertEqual(try raw.send(0x122B).long(), 100_000)
            XCTAssertEqual(try raw.short(), 8)
            XCTAssertEqual(try raw.input.read(), 0)
            XCTAssertEqual(try raw.input.readExactly(8).text(), "Game.bin")
            XCTAssertEqual(try raw.send(0x122F).input.readExactly(24).i64be(0), 0)
            _ = try raw.long()
            XCTAssertEqual(try raw.short(), 3)
            XCTAssertEqual(try raw.input.read(), 1)
            XCTAssertEqual(try raw.input.readExactly(3).text(), "Sub")
            XCTAssertEqual(try raw.send(0x122F).input.readExactly(35).i64be(0), -1)
            XCTAssertEqual(try raw.send(0x122B).input.readExactly(11).i64be(0), -1)
            // Without an open folder the list is empty.
            XCTAssertEqual(try raw.send(0x1232).long(), 0)
            XCTAssertEqual(try raw.number(0x122A, "/PSXISO/Game.bin"), -1)

            // Two slashes give the files of the folder and of its subfolders.
            XCTAssertEqual(try raw.number(0x122A, "/PSXISO//"), 0)
            XCTAssertEqual(try raw.send(0x1232).long(), 2)
            let list = try (0..<2).map { _ in try raw.input.readExactly(529) }.map { "\($0.zeroTerminated(17, 512)) \($0.i64be(0))" }
            XCTAssertEqual(list, ["/Game.bin 100000", "/Sub/b.bin 3"])

            XCTAssertEqual(try raw.open("/CLOSEFILE"), -1)
            XCTAssertNil(try raw.read(0, 10))
            // Line ends and zeros behind a path do not belong to it.
            XCTAssertEqual(try raw.open("/PSXISO/Game.bin\n"), 100_000)
            XCTAssertEqual(try raw.open("/PSXISO/Game.bin\r\n\0"), 100_000)
        }
        // The critical form has no way to report an error, so the connection ends.
        try raw { raw in
            _ = try raw.open("/PSXISO/Game.bin")
            assertThrows(IOException.self) { try raw.read(99_990, 1000, isCritical: true) }
        }
        try raw { raw in assertThrows(IOException.self) { try raw.read(0, 10, isCritical: true) } }
        // An unknown command also ends it.
        try raw { XCTAssertTrue(try $0.send(0x2412).isEnded) }
    }

    func testSendsTheFilesOfCdWithoutChecksums() throws {
        let data = Ps3DiscSamples.disc(60, seed: 3)
        try file("PSXISO/Game.bin", Ps3DiscSamples.cdImage(data, 2352, 24))
        func sectors(_ raw: Raw, _ first: Int, _ count: Int) throws -> Raw {
            try raw.send(0x1226) {
                $0.putI32be(4, first)
                $0.putI32be(8, count)
            }
        }
        try raw { raw in
            _ = try raw.open("/PSXISO/Game.bin")
            XCTAssertEqual(try sectors(raw, 16, 40).input.readExactly(40 * 2048), data.part(16 * 2048, 40 * 2048))
            XCTAssertEqual(try sectors(raw, 0, 1).input.readExactly(2048), data.part(0, 2048))
            XCTAssertTrue(try sectors(raw, 59, 2).isEnded)
        }
        try raw { raw in
            _ = try raw.open("/PSXISO/Game.bin")
            XCTAssertTrue(try sectors(raw, 0, 3000).isEnded)
        }
    }

    func testSharesSplitAndEncryptedImagesAndGameFolders() throws {
        let parts = try (0..<3).map { try file("PS3ISO/Split.iso.\($0)", noise(10_000, seed: UInt64($0 + 1))) }
        let key = noise(16, seed: 7)
        let plain = Ps3DiscSamples.discWithProgram(sectors: 80, program: 45)
        let encrypted = try file("PS3ISO/Locked.iso", Ps3DiscSamples.encrypt(plain, key, [0...30, 70...79]))
        for part in 0...1 { try file("PS3ISO/Cut.iso.\(part)", encrypted) }
        for name in ["Locked", "Cut"] { try file("REDKEY/\(name).key", key) }
        var image = plain
        image.put(0, encrypted, count: 2048)
        _ = try Ps3DiscSamples.createGame(root.testFolder("GAMES"))
        try raw { raw in
            XCTAssertEqual(try raw.open("/PS3ISO/Split.iso.0"), 30_000)
            XCTAssertEqual(try raw.read(9000, 12_000), parts.flatMap { $0 }.part(9000, 12_000))
            XCTAssertEqual(try raw.open("/PS3ISO/Locked.iso"), image.count)
            XCTAssertEqual(try raw.read(0, image.count), image)
            // The list of the encrypted areas is at the start of an image, so a later part is sent as it is.
            XCTAssertEqual(try raw.open("/PS3ISO/Cut.iso.0"), 2 * image.count)
            XCTAssertEqual(try raw.read(0, image.count), image)
            XCTAssertEqual(try raw.open("/PS3ISO/Cut.iso.1"), image.count)
            XCTAssertEqual(try raw.read(0, image.count), encrypted)
            try FileManager.default.removeItem(atPath: root.path + "/REDKEY/Locked.key")
        }
        // Without the key the image stays as it is.
        let other = try start()
        try raw(other) { raw in
            XCTAssertEqual(try raw.open("/PS3ISO/Locked.iso"), image.count)
            XCTAssertEqual(try raw.read(0, image.count), encrypted)
        }
        other.close()
        let disc = try Ps3DiscSamples.image()
        try raw { raw in
            for path in ["/***PS3***/GAMES/Game", "/GAMES/Game"] {
                XCTAssertEqual(try raw.open(path), disc.count)
                XCTAssertEqual(try raw.read(100_000, disc.count), Array(disc.dropFirst(100_000)))
            }
            XCTAssertEqual(try raw.open("/***PS3***/GAMES"), -1)
            XCTAssertEqual(try raw.open("/***PS3***/None"), -1)
            XCTAssertEqual(try raw.open("/***PS3***/PS3ISO/Locked.iso"), -1)
            // A plain data disc has no header of the PS3.
            XCTAssertEqual(try raw.open("/***DVD***/GAMES/Game"), disc.count + 8192)
            XCTAssertEqual(try raw.read(0, 2048), bytes(2048))
        }
    }

    func testNothingOutsideOfTheSharedFolderCanBeReadOrChanged() throws {
        let secret = try base.testFile("secret.txt", "secret".utf8Bytes)
        let writable = try start(allowsWriting: true)
        defer { writable.close() }
        let outside = secret.path
        for other in [server!, writable] {
            try raw(other) { raw in
                let paths = [
                    "/../secret.txt", "../secret.txt", "/PS3ISO/../../secret.txt", "/PS3ISO/..\\..\\secret.txt", "\\..\\secret.txt", outside, "/\(outside)",
                    "/***PS3***/../", "/PS3ISO/./../../secret.txt", "/secret.txt", "/..", "", "/share/../secret.txt",
                ]
                for path in paths {
                    XCTAssertEqual(try raw.open(path), -1, path)
                    let size = try raw.send(0x1230, path).input.readExactly(33).i64be(0)
                    if !path.isEmpty {
                        XCTAssertEqual(size, -1, path)
                        XCTAssertEqual(try raw.number(0x122A, path), -1, path)
                    }
                    // This one is a good name for a new file in the shared folder.
                    if path == "/secret.txt" { continue }
                    for command in [0x1228, 0x122C, 0x122D, 0x122E] { XCTAssertEqual(try raw.number(command, path), -1, "\(path), \(command)") }
                }
                XCTAssertEqual(try raw.number(0x122D, "/PS3ISO/a:b"), -1)
            }
        }
        XCTAssertEqual(try secret.readAll(), "secret".utf8Bytes)
        XCTAssertEqual(base.testNames, ["secret.txt", "share"])
        waitFor { self.log.lines.contains { $0.contains("is outside of the shared folders") } }
    }

    func testRefusesChangesUnlessTheyAreAllowed() throws {
        try file("PKG/a.pkg", bytes(10))
        try raw { raw in
            XCTAssertEqual(try raw.number(0x1228, "/PKG/b.pkg"), -1)
            XCTAssertEqual(try raw.write(bytes(200_000)), -1)
            XCTAssertEqual(try raw.number(0x122C, "/PKG/a.pkg"), -1)
            XCTAssertEqual(try raw.number(0x122D, "/PKG/new"), -1)
            XCTAssertEqual(try raw.number(0x122E, "/MUSIC"), -1)
            // The connection still works.
            XCTAssertEqual(try raw.open("/PKG/a.pkg"), 10)
        }
        XCTAssertEqual(try root.testFolder("PKG").testNames, ["a.pkg"])
        XCTAssertTrue(root.testNames.contains("MUSIC"))
        waitFor { self.log.lines.contains("127.0.0.1: /PKG/a.pkg stays as it is, because the console may only read") }
    }

    func testCreatesChangesAndDeletesFilesWhenItIsAllowed() throws {
        let writable = try start(allowsWriting: true)
        defer {
            writable.close()
            writable.waitForEnd()
        }
        let data = noise(300_000, seed: 4)
        let packages = try root.testFolder("PKG")
        try raw(writable) { raw in
            XCTAssertEqual(try raw.write(bytes(5)), -1)
            XCTAssertEqual(try raw.number(0x122D, "/PKG/new"), 0)
            XCTAssertEqual(try raw.number(0x122D, "/PKG/new"), -1)
            XCTAssertEqual(try raw.number(0x1228, "/PKG/none/b.pkg"), -1)
            XCTAssertEqual(try raw.number(0x1228, "/PKG/new"), -1)
            XCTAssertEqual(try raw.number(0x1228, "/PKG/new/b.pkg"), 0)
            XCTAssertEqual(try raw.write(data.part(0, 200_000)), 200_000)
            XCTAssertEqual(try raw.write(data.part(200_000, 100_000)), 100_000)
            // The file is complete with the next command.
            XCTAssertEqual(try raw.open("/PKG/new/b.pkg"), 300_000)
            XCTAssertEqual(try raw.read(0, 300_000), data)
            XCTAssertEqual(try raw.open("/CLOSEFILE"), -1)
            XCTAssertEqual(try raw.number(0x1228, "/CLOSEFILE"), 0)
            XCTAssertEqual(try raw.number(0x122E, "/PKG/new"), -1)
            XCTAssertEqual(try raw.number(0x122C, "/PKG/new/b.pkg"), 0)
            XCTAssertEqual(try raw.number(0x122C, "/PKG/new/b.pkg"), -1)
            XCTAssertEqual(try raw.number(0x122E, "/PKG/new"), 0)
            XCTAssertEqual(try raw.number(0x1228, "/PKG/last.pkg"), 0)
            XCTAssertEqual(try raw.write(bytes(3)), 3)
        }
        waitFor { DiskFile(packages.path + "/last.pkg").size == 3 }
        // A connection that is lost in the middle of a file leaves nothing behind.
        try raw(writable) { raw in
            XCTAssertEqual(try raw.number(0x1228, "/PKG/lost.pkg"), 0)
            try raw.send(0x1229) { $0.putI32be(4, 1000) }
            try raw.socket.write(bytes(500))
        }
        waitFor { packages.testNames == ["last.pkg"] }
    }

    func testJoinsFoldersFromLists() throws {
        let first = try base.testFolder("one")
        let second = try base.testFolder("two")
        try first.testFile("a.iso", bytes(1))
        try second.testFile("A.iso", bytes(2))
        try second.testFile("b.iso", bytes(3))
        try first.testFile("RPG/x.iso", bytes(4))
        let game = try second.testFile("rpg/y.iso", bytes(5))
        let own = try root.testFile("PS3ISO/c.iso", bytes(6))
        let lists: [String: [StorageFolder]] = ["PS3ISO": [first, second], "MUSIC": []]
        for (share, names) in [(NetServerShare(lists: lists), ["a.iso", "b.iso", "RPG"]), (NetServerShare(folder: root, lists: lists), ["a.iso", "b.iso", "c.iso", "RPG"])] {
            try use(start(share)) { joined in
                try use(NetIsoClient.connect("127.0.0.1", joined.port, operation)) { client in
                    XCTAssertEqual(try client.list("/PS3ISO")?.map(\.name), names)
                    XCTAssertEqual(try client.open("/PS3ISO/b.iso")?.size, 3)
                    XCTAssertEqual(try client.list("/PS3ISO/rpg")?.map(\.name), ["x.iso", "y.iso"])
                    XCTAssertEqual(try client.open("/PS3ISO/RPG/y.iso")?.size, 5)
                    XCTAssertEqual(try client.list("/")?.count, share.folder == nil ? 1 : 14)
                }
                try raw(joined) { raw in
                    // The folders of the lists belong to the user.
                    XCTAssertEqual(try raw.number(0x122E, "/PS3ISO"), -1)
                    // The second "a.iso" is hidden, so its two bytes do not count.
                    XCTAssertEqual(try raw.send(0x1231, "/PS3ISO").long(), share.folder == nil ? 13 : 19)
                }
            }
            XCTAssertEqual(share.pathOf(game), "/PS3ISO/rpg/y.iso")
            XCTAssertNil(share.pathOf(DiskFile(base.path + "/y.iso")))
        }
        // A file hides a folder with the same name and everything in it.
        try first.testFile("Same", bytes(10))
        try second.testFile("same/inside.iso", bytes(100))
        try use(start(NetServerShare(lists: lists))) { joined in
            try raw(joined) { raw in for path in ["/PS3ISO", "/"] { XCTAssertEqual(try raw.send(0x1231, path).long(), 23, path) } }
        }
        XCTAssertEqual(NetServerShare(folder: root).pathOf(own), "/PS3ISO/c.iso")
        XCTAssertEqual(NetServerShare(lists: ["PS3ISO": [first], "GAMES": [second], "PKG": []]).location, "GAMES, PS3ISO")
    }

    func testFindsFilesThatWereAddedAfterTheFirstListing() throws {
        try client { client in
            XCTAssertEqual(try client.list("/PS2ISO")?.count, 0)
            try file("PS2ISO/new.iso", bytes(8))
            XCTAssertEqual(try client.list("/PS2ISO")?.count, 1)
            XCTAssertEqual(try client.open("/PS2ISO/new.iso")?.size, 8)
        }
    }

    func testServesSeveralConsolesAtTheSameTime() throws {
        let games = try (0..<6).map { try file("PS3ISO/\($0).iso", noise(2_000_000 + $0, seed: UInt64($0 + 1))) }
        let problems = TestLog()
        // One address has up to four connections, so the oldest ones of the others would be closed.
        DispatchQueue.concurrentPerform(iterations: 4) { i in
            do {
                try client { client in
                    for round in 0..<3 {
                        let number = (i + round) % 6
                        if try client.open("/PS3ISO/\(number).iso")?.readAll() != games[number] { problems.add("Game \(number) is wrong.") }
                    }
                }
            } catch {
                problems.add("\(error)")
            }
        }
        XCTAssertEqual(problems.lines, [])
        waitFor { self.server.clients.value.isEmpty }
        XCTAssertGreaterThan(server.bytesSent, 4 * 3 * 2_000_000)
    }

    func testConsoleThatLeftWithoutFarewellMakesRoomForItself() throws {
        try file("PS3ISO/a.iso", bytes(10))
        let old = try (0..<4).map { _ in try Raw(server.port) }
        for raw in old { XCTAssertEqual(try raw.open("/PS3ISO/a.iso"), 10) }
        XCTAssertEqual(server.clients.value, ["127.0.0.1"])
        _ = try old[0].open("/PS3ISO/a.iso")
        try raw { fresh in
            XCTAssertEqual(try fresh.open("/PS3ISO/a.iso"), 10)
            // The second one was silent for the longest time.
            XCTAssertTrue(old[1].isEnded)
            for i in [0, 2, 3] { XCTAssertEqual(try old[i].open("/PS3ISO/a.iso"), 10) }
        }
        old.forEach { $0.close() }
        waitFor { self.server.clients.value.isEmpty }
        XCTAssertEqual(log.lines.filter { $0 == "127.0.0.1 has connected." }.count, 1)
        waitFor { self.log.lines.contains("127.0.0.1 has disconnected.") }
    }

    func testOnlyTheChosenConsoleMayConnect() throws {
        try use(start(allowedHost: "192.0.2.7")) { other in try raw(other) { XCTAssertTrue($0.isEnded) } }
        waitFor { self.log.lines.contains("127.0.0.1 tried to connect, but has no permission.") }
        try use(start(allowedHost: "127.0.0.1")) { other in try raw(other) { XCTAssertEqual(try $0.number(0x122A, "/"), 0) } }
        XCTAssertEqual(userMessage { try start(allowedHost: "192.168.0") }, "192.168.0 is not a valid IP address.")
    }

    func testStopsAtOnceAndClosesAllFiles() throws {
        try file("PS3ISO/a.iso", bytes(1000))
        let job = Operation()
        let running = Atomic<NetServer?>(nil)
        let outcome = Atomic<Error?>(nil)
        let ended = CountDown()
        let options = NetServerOptions(share: NetServerShare(folder: root), port: 0)
        startThread("job") {
            do { try NetServer.run(options, job) { running.value = $0 } } catch { outcome.value = error }
            ended.countDown()
        }
        waitFor { running.value != nil }
        XCTAssertEqual(job.progress.value.status, "Sharing \(root.path)")
        let port = try XCTUnwrap(running.value?.port)
        let raw = try Raw(port)
        XCTAssertEqual(try raw.open("/PS3ISO/a.iso"), 1000)
        let start = uptime
        job.cancel()
        XCTAssertTrue(ended.wait(milliseconds: 5000))
        XCTAssertLessThan(uptime - start, 2000)
        XCTAssertTrue(outcome.value is CancellationException)
        XCTAssertTrue(raw.isEnded)
        // The port is free again, also while somebody still knows the server.
        XCTAssertNotNil(running.value)
        assertThrows(IOException.self) { try Raw(port) }
        try use(NetServer.start(NetServerOptions(share: NetServerShare(folder: root), port: port))) { XCTAssertEqual($0.port, port) }
    }

    func testReportsWrongOptionsAndPortThatIsInUse() {
        let share = NetServerShare(folder: root)
        func message(_ options: NetServerOptions) -> String { userMessage { try NetServer.start(options) } }
        XCTAssertEqual(message(NetServerOptions(share: share, port: server.port)), "Port \(server.port) is in use by another program. Choose another port.")
        XCTAssertEqual(message(NetServerOptions(share: share, port: 80)), "Enter a port from 1024 to 65535.")
        XCTAssertEqual(message(NetServerOptions(share: NetServerShare())), "The folder lists are empty. Add folders to them first.")
        XCTAssertEqual(message(NetServerOptions(share: NetServerShare(lists: ["PS3ISO": []]))), "The folder lists are empty. Add folders to them first.")
    }

    func testSurvivesNonsense() throws {
        var random = JavaRandom(11)
        for _ in 0..<60 {
            try raw { raw in
                var data = random.nextBytes(1 + random.nextInt(199))
                data[0] = 0x12
                if data.count > 1 { data[1] = UInt8(0x24 + random.nextInt(20)) }
                try raw.socket.write(data)
                try raw.socket.finishWriting()
                raw.socket.timeout = 3000
                // The server may also reset the connection.
                quietly { _ = try raw.input.readAll() }
            }
        }
        try client { XCTAssertEqual(try $0.list("/")?.count, 14) }
    }

    func testErrorsOfTheStorageDoNotEndTheConnection() throws {
        try use(start(NetServerShare(folder: BrokenFolder()), allowsWriting: true)) { other in
            try raw(other) { raw in
                XCTAssertEqual(try raw.open("/a.iso"), 100)
                XCTAssertNil(try raw.read(0, 50))
                XCTAssertEqual(try raw.number(0x122C, "/a.iso"), -1)
                XCTAssertEqual(try raw.number(0x122D, "/b"), -1)
                XCTAssertEqual(try raw.open("/a.iso"), 100)
                assertThrows(EOFException.self) { try raw.read(0, 50, isCritical: true) }
            }
        }
        waitFor { self.log.lines.contains { $0.contains("Drive is gone") } }
    }

    private final class BrokenFolder: StorageFolder {
        let name = "broken"
        let modified = 0
        let location = "broken"
        let identity = "broken"
        let free: Int? = nil

        func list() -> [StorageEntry] { [BrokenFile()] }

        func folder(_ name: String) throws -> StorageFolder { throw UserException("no") }

        func create(_ name: String) throws -> PendingFile { throw UserException("no") }

        func rename(_ name: String) throws -> StorageEntry { throw UserException("no") }

        func delete() throws { throw UserException("no") }
    }

    private final class BrokenFile: StorageFile, RandomSource {
        let name = "a.iso"
        let modified = 0
        let location = "a.iso"
        let identity = "a.iso"
        let size = 100

        func open() -> RandomSource { self }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { throw IOException("Drive is gone") }

        func edit() throws -> RandomTarget { throw UserException("no") }

        func replace(_ data: [UInt8]) throws { throw UserException("no") }

        func rename(_ name: String) throws -> StorageEntry { throw UserException("no") }

        func delete() throws { throw UserException("no") }
    }

    func testIsFastEnoughForGames() throws {
        let size = 64 << 20
        try file("PS3ISO/large.iso", noise(size))
        try raw { raw in
            _ = try raw.open("/PS3ISO/large.iso")
            let part = 256 << 10
            var read = 0
            let start = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<4 { for position in stride(from: 0, to: size, by: part) { read += try raw.read(position, part, isCritical: true)!.count } }
            let speed = Double(read) / 1e6 / (Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
            print("NetServer: \(Int(speed)) MB/s with blocks of 256 KB")
            XCTAssertGreaterThan(speed, 60)
        }
    }

    func testTellsTheUserWhatIsShared() throws {
        let stopped = NetServerState.of(nil)
        XCTAssertEqual(stopped.title, "Nothing is shared")
        XCTAssertEqual(NetServerState.of(nil, problem: "The drive is gone").text, "The drive is gone")
        let state = NetServerState.of(server)
        XCTAssertEqual(state.title, "The PS3 can use the shared folders")
        XCTAssertEqual(state.text, "\(root.path) on port \(server.port). No console is connected at the moment.")
        try raw { raw in
            XCTAssertEqual(try raw.number(0x122A, "/"), 0)
            XCTAssertTrue(NetServerState.of(server).text.hasSuffix("Connected: 127.0.0.1"))
        }
        let networks = ["10.0.0.5", "192.168.1.7"].map { LocalNetwork(name: "test", address: IPv4($0)!, prefix: 24) }
        XCTAssertEqual(NetServer.choose(networks, "192.168.1.30"), ["192.168.1.7"])
        XCTAssertEqual(NetServer.choose(networks, "172.16.0.1"), ["10.0.0.5", "192.168.1.7"])
        XCTAssertEqual(NetServer.choose(networks, ""), ["10.0.0.5", "192.168.1.7"])
    }

    func testKeepsTheFolderLists() throws {
        let lists = try NetServerLists().plus("PS3ISO", "content://a").plus("PS3ISO", "content://b").plus("MUSIC", "/music")
        XCTAssertEqual(lists.summary(), "These folders are on the lists: PS3ISO (2), MUSIC (1).")
        XCTAssertEqual(userMessage { try lists.plus("PS3ISO", "content://a", shown: "Drive A") }, "Drive A is already on the list.")
        XCTAssertEqual(lists.toJson(), "{\"PS3ISO\":[\"content://a\",\"content://b\"],\"MUSIC\":[\"/music\"]}")
        let copy = NetServerLists.parse(lists.toJson())
        XCTAssertEqual(copy, lists)
        XCTAssertEqual(copy.minus("PS3ISO", "content://a").of("PS3ISO"), ["content://b"])
        for wrong in [nil, "", "nonsense", "[1]", "{\"PS3ISO\":5,\"OTHER\":[\"a\"]}"] { XCTAssertTrue(NetServerLists.parse(wrong).isEmpty) }
        XCTAssertEqual(NetServerLists().summary(), "The lists are empty. With them, folders from different drives appear as one folder on the PS3.")
        var missing: [String] = []
        let share = try lists.open({ if $0 == "content://b" { throw UserException("gone") } else { return self.root } }, missing: { name, _ in missing.append(name) })
        XCTAssertEqual(missing, ["content://b"])
        XCTAssertEqual(share.lists.keys.sorted(), ["MUSIC", "PS3ISO"])
        XCTAssertEqual(userMessage { try lists.open { _ in throw UserException("gone") } }, "gone")
        XCTAssertEqual(userMessage { try NetServerLists().open { _ in self.root } }, "The folder lists are empty. Add folders to them first.")
    }

    func testCreatesTheUsualFolders() throws {
        let target = try base.testFolder("new")
        try target.testFolder("games")
        let created = try NetServerFolders.createStructure(target)
        XCTAssertEqual(created.count, 13)
        XCTAssertEqual(NetServerFolders.structureText(created), "13 subfolders were created.")
        XCTAssertEqual(NetServerFolders.structureText(try NetServerFolders.createStructure(target)), "All subfolders already exist.")
        XCTAssertEqual(NetServerFolders.contents[0].description, "PS3 games as folders")
        let blocked = try base.testFolder("blocked")
        try blocked.testFile("PKG", [])
        XCTAssertEqual(userMessage { try NetServerFolders.createStructure(blocked) }, "PKG is a file, not a folder.")
    }

    /// Takes the sockets of this process away, exactly as iOS does with an app that it suspends.
    private func loseSockets() throws {
        let symbol = try XCTUnwrap(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "pid_shutdown_sockets"), "This system cannot do that.")
        let shutDown = unsafeBitCast(symbol, to: (@convention(c) (Int32, Int32) -> Int32).self)
        XCTAssertEqual(shutDown(getpid(), 2), 0)
    }

    func testOpensThePortAgainAfterTheSystemHasTakenItAway() throws {
        try file("PS3ISO/a.iso", bytes(10))
        let port = server.port
        let old = try Raw(port)
        XCTAssertEqual(try old.open("/PS3ISO/a.iso"), 10)
        // Without a reason nothing changes.
        server.restartIfNeeded()
        XCTAssertEqual(try old.open("/PS3ISO/a.iso"), 10)

        try loseSockets()
        assertThrows(IOException.self) { try Raw(port) }
        server.restartIfNeeded()
        XCTAssertEqual(server.port, port)
        try raw { XCTAssertEqual(try $0.open("/PS3ISO/a.iso"), 10) }
        XCTAssertTrue(old.isEnded)
        waitFor { self.server.clients.value.isEmpty }

        // It also works again and again, and the port is free at the end.
        for _ in 0..<3 {
            try loseSockets()
            server.restartIfNeeded()
            try raw { XCTAssertEqual(try $0.open("/PS3ISO/a.iso"), 10) }
        }
        server.close()
        server.waitForEnd()
        server.restartIfNeeded()
        assertThrows(IOException.self) { try Raw(port) }
    }
}
