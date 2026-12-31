import XCTest
@testable import Core

/// system.rco has every kind of value and file. The lists and XML files next to it were written by the desktop version.
final class ResourceFilesTests: XCTestCase {
    private var data: [UInt8] = []
    private let everything = RcoOptions(texturesAsPng: true, textAsXml: true)

    override func setUpWithError() throws { data = try FormatSamples.resource("system.rco") }

    private func system(_ name: String = "system.rco") -> FormatSamples.File { FormatSamples.File(name, data) }

    /// The files of the desktop version have the names of the kinds with a capital letter.
    private func name(_ kind: RcoKind) -> String { "\(kind)".capitalizedFirst }

    func testListsAndExtractsFilesLikeTheDesktopVersion() throws {
        let file = try RcoFile.open(system())
        let rows = try file.entries.map { entry -> String in
            let hash = FormatSamples.shortHash(try file.read(entry))
            return "\(entry.path)|\(name(entry.kind))|\(entry.offset)|\(entry.storedSize)|\(entry.size)|\(entry.isPacked ? "packed" : "plain")|\(hash)"
        }
        XCTAssertEqual(rows, try FormatSamples.table("system-files.txt").map { $0.joined(separator: "|") })
        XCTAssertEqual(file.entries[0].folder, "texturetable")
        XCTAssertEqual(file.entries[0].name, "icon_ok.png")
    }

    func testWritesTheSameXmlAsTheDesktopVersion() throws {
        let file = try RcoFile.open(system())
        XCTAssertEqual(file.toXml(), try FormatSamples.text("system-entries.xml"))
        let strings = try RcoDocument.parse(file.read(XCTUnwrap(file.entries.first { $0.name == "en.cxml" })))
        XCTAssertEqual(strings.toXml(), try FormatSamples.text("strings.xml"))
        XCTAssertEqual(strings.root.children[0].children[1]["text"], "Delete \"{0}\" & more?\nThis cannot be undone.")
        XCTAssertEqual(strings.root["missing"], "")
    }

    func testWritesFractionsWithAsFewDigitsAsTheDesktopVersion() throws {
        let rows = try FormatSamples.table("fractions.txt")
        XCTAssertEqual(rows.count, 240)
        for row in rows { XCTAssertEqual(RcoDocument.fraction(Float(bitPattern: try XCTUnwrap(UInt32(row[0], radix: 16)))), row[1], row[0]) }
    }

    func testExtractsEverythingWithPicturesAndTextsInCommonFormats() throws {
        let output = FormatSamples.Folder()
        var log: [String] = []
        let files = ResourceFiles.of([system("home.rco"), FormatSamples.File("bad.rco", bytes(100)), system("home.rco")])
        XCTAssertEqual(files.map(\.path), ["bad.rco", "home.rco", "home (2).rco"])
        XCTAssertFalse(try ResourceFiles.isExtracted(files, output))
        let result = try ResourceFiles.extract(files, output, everything, Operation { log.append($0) })
        XCTAssertEqual(result.message, "40 files were extracted. 1 resource file could not be read. See the log.")
        XCTAssertEqual(result.state, .warning)
        XCTAssertTrue(try ResourceFiles.isExtracted(files, output))
        XCTAssertEqual(log[0], "bad.rco is not a PS Vita, PS4 or PS5 resource file.")
        XCTAssertEqual(log[1], "texturetable/broken.dds: The DDS picture is incomplete.")
        XCTAssertEqual(log[2], "home.rco: 20 files")

        let file = try RcoFile.open(system())
        let folder = "Converted/home"
        for entry in file.entries { XCTAssertEqual(try output.bytes("\(folder)/\(entry.path)"), try file.read(entry), entry.path) }
        XCTAssertEqual(try output.bytes("\(folder)/entries.xml").text(), try FormatSamples.text("system-entries.xml"))
        XCTAssertEqual(try output.bytes("\(folder)/stringtable/de.cxml.xml").text(), try FormatSamples.text("strings.xml"))
        XCTAssertFalse(try output.bytes("\(folder)/texturetable/background.dds.png").isEmpty)
        XCTAssertEqual(try XCTUnwrap(output.at(folder) as? FormatSamples.Folder).count(), 20 + 2 + 2 + 1)

        let plain = FormatSamples.Folder()
        let good = try ResourceFiles.extract([files[1]], plain, RcoOptions(), Operation())
        XCTAssertEqual(good.message, "20 files were extracted.")
        XCTAssertEqual(good.state, .good)
        XCTAssertEqual(good.files.map(\.name), ["Converted"])
        XCTAssertEqual(try plain.count(), 20)
        XCTAssertEqual(try ResourceFiles.extract([files[0]], plain, RcoOptions(), Operation()).state, .bad)
    }

    func testFiltersByKindAndText() throws {
        let file = try RcoFile.open(system())
        XCTAssertEqual(file.filter(nil, "").count, 20)
        XCTAssertEqual(file.filter(.sound, " ").map(\.name), ["start.at9", "click.wav", "old.vag"])
        XCTAssertEqual(file.filter(.picture, "ICON").map(\.name), ["icon_ok.png", "Icon_OK (2).png"])
        XCTAssertEqual(RcoKind.allCases.map(\.label), ["Pictures", "Sounds", "Texts", "Other files"])
    }

    func testShowsPicturesSoundsAndTexts() throws {
        let file = try RcoFile.open(system())
        func preview(_ name: String) throws -> ResourcePreview { ResourceFiles.preview(file, try XCTUnwrap(file.entries.first { $0.name == name })) }
        XCTAssertEqual(try preview("icon_ok.png").note, "31 x 34")
        XCTAssertNotNil(try preview("icon_ok.png").pictureFile)
        XCTAssertEqual(try preview("background.dds").note, "31 x 34")
        XCTAssertEqual(try preview("background.dds").picture?.width, 31)
        XCTAssertEqual(try preview("broken.dds").note, "No preview. The DDS picture is incomplete.")
        XCTAssertTrue(try preview("photo.jpg").note.hasPrefix("No preview. "))
        XCTAssertEqual(try preview("en.cxml").text, try FormatSamples.text("strings.xml"))
        XCTAssertEqual(try preview("a-b-c_.svg").text, " <?xml?><svg/>")
        XCTAssertEqual(try preview("file3.xml").text, "  <xml/>")
        XCTAssertEqual(try preview("old.vag").note, "Sounds in this format can be saved, but not played here.")
        XCTAssertEqual(try preview("file4.bin").note, "There is no preview for this kind of file.")
        XCTAssertNil(try preview("file4.bin").picture)
        let sound = try XCTUnwrap(file.entries.first { $0.name == "start.at9" })
        XCTAssertTrue(ResourceFiles.preview(file, sound).canPlay)
        XCTAssertEqual(try use(PcmReader.open(MemorySource(file.read(sound)), sound.name)) { $0.channels }, 1)
    }

    func testFindsResourceFilesBelowAFolder() throws {
        let folder = FormatSamples.Folder()
        folder.put(FormatSamples.File("b.RCO", [1]))
        folder.put(FormatSamples.File("a.txt", [1]))
        try XCTUnwrap(folder.folder("Assets") as? FormatSamples.Folder).put(FormatSamples.File("c.rco", [1]))
        XCTAssertEqual(try ResourceFiles.find(folder, Operation()).map(\.path), ["Assets/c.rco", "b.RCO"])
        XCTAssertEqual(userMessage { try ResourceFiles.find(FormatSamples.Folder(), Operation()) }, "There are no resource files (*.rco) in this folder.")
    }

    func testDownloadsTheResourceFilesOfTheConsole() throws {
        let folder = FormatSamples.Folder()
        let asset = "/system_ex/vsh_asset"
        var log: [String] = []
        let server = try SmallFtpServer([asset + "/a.rco": data, asset + "/b.txt": bytes(3), asset + "/c.RCO": bytes(10)])
        defer { server.close() }
        let result = try ResourceFiles.download(server.address, folder, Operation { log.append($0) })
        XCTAssertEqual(result.message, "2 resource files were downloaded.")
        XCTAssertEqual(log.at(1), "c.RCO, 10 B")
        XCTAssertEqual(folder.names, ["a.rco", "c.RCO"])
        XCTAssertEqual(try RcoFile.open(XCTUnwrap(folder.fileAt("a.rco"))).entries.count, 20)
        let empty = try SmallFtpServer([asset + "/b.txt": bytes(3)])
        defer { empty.close() }
        XCTAssertEqual(userMessage { try ResourceFiles.download(empty.address, folder, Operation()) }, "There are no resource files in /system_ex/vsh_asset on the console.")
    }

    func testNamesOtherKindsOfFiles() {
        XCTAssertEqual(
            userMessage { try RcoFile.open(FormatSamples.File("old.rco", "\0PRF".utf8Bytes + bytes(200))) },
            "old.rco is a PSP or PS3 resource file. Open it with the tool \"PS3 and PSP resource files\"."
        )
        XCTAssertEqual(userMessage { try RcoFile.open(FormatSamples.File("x.rco", bytes(2))) }, "x.rco is not a PS Vita, PS4 or PS5 resource file.")
        XCTAssertEqual(userMessage { try RcoDocument.parse("RCOF".utf8Bytes) }, "This is not a PS Vita, PS4 or PS5 resource file.")
    }

    /// A packed file that cannot be unpacked completely is named. Its packed bytes are no good to anybody, but all other files are.
    func testNamesDamagedEntriesAndExtractsTheOthers() throws {
        let text = ("{ \"list\": [" + (0..<400).map { String($0 * $0) }.joined(separator: ", ") + "] }").utf8Bytes
        for (damage, hasSize) in [("middle", true), ("middle", false), ("checksum", true), ("checksum", false), ("cut", true), ("cut", false), ("start", true)] {
            var packed = Zlib.pack(text)
            switch damage {
            case "middle": packed[packed.count / 2] ^= 0xFF
            case "checksum": packed[packed.count - 1] &+= 1
            case "cut": packed.removeLast(20)
            default: packed.replaceSubrange(0..<2, with: [0, 0])
            }
            let size: [(name: String, value: SampleRco.Value)] = hasSize ? [("compress", .text("on")), ("origsize", .number(text.count))] : []
            let data = SampleRco.build([
                [("src", .file(text)), ("id", .text("first"))],
                size + [("src", .file(packed)), ("id", .text("lost"))],
                [("src", .file(Zlib.pack(text))), ("id", .text("last"))],
            ])
            let home = FormatSamples.File("home.rco", data)
            let file = try RcoFile.open(home)
            // The kind of a file is in its first bytes.
            let name = damage == "start" ? "lost.bin" : "lost.json"
            XCTAssertEqual(file.entries.map(\.name), ["first.json", name, "last.json"], "\(damage) \(hasSize)")
            XCTAssertEqual(file.entries.map(\.isDamaged), [false, true, false])
            XCTAssertEqual(file.entries[1].size, hasSize ? text.count : packed.count)
            XCTAssertEqual(userMessage { try file.read(file.entries[1]) }, "\(name) is damaged or uses an unknown compression method.")
            XCTAssertEqual(ResourceFiles.preview(file, file.entries[1]).note, "No preview. \(name) is damaged or uses an unknown compression method.")
            XCTAssertEqual(ResourceFiles.damageOf(file), "1 part could not be read: filetable/\(name).")
            let some = try ResourceFiles.extract(file, Array(file.entries.prefix(2)), FormatSamples.Folder(), RcoOptions(), Operation())
            XCTAssertEqual(some.message, "1 file was extracted. 1 part could not be read: filetable/\(name).")
            XCTAssertEqual(some.state, .warning)

            let output = FormatSamples.Folder()
            var log: [String] = []
            let result = try ResourceFiles.extract(ResourceFiles.of([home, system()]), output, RcoOptions(), Operation { log.append($0) })
            XCTAssertEqual(result.message, "22 files were extracted. 1 part could not be read: home/filetable/\(name).")
            XCTAssertEqual(result.state, .warning)
            XCTAssertEqual(log, ["filetable/\(name) is damaged or uses an unknown compression method.", "home.rco: 2 files", "system.rco: 20 files"])
            for good in ["first", "last"] { XCTAssertEqual(try output.bytes("Converted/home/filetable/\(good).json"), text) }
            XCTAssertEqual(try output.count(), 22)
            let single = try ResourceFiles.extract(ResourceFiles.of([home]), FormatSamples.Folder(), RcoOptions(), Operation())
            XCTAssertEqual(single.message, "2 files were extracted. 1 part could not be read: filetable/\(name).")
        }
    }

    /// Some files only look like packed ones, and some packed ones are fine although a value next to them is wrong.
    func testDoesNotCallFilesDamagedThatAreFine() throws {
        let text = "{ \"list\": [1, 2, 3] }".utf8Bytes
        let other = [0x08, 0x1D] + "nothing that is packed".utf8Bytes
        let same = [0x78, 0x9C] + "nothing that is packed".utf8Bytes
        let packed = Zlib.pack(text)
        let file = try RcoFile.open(FormatSamples.File("a.rco", SampleRco.build([
            [("src", .file(other)), ("id", .text("other"))],
            [("origsize", .number(same.count)), ("src", .file(same)), ("id", .text("same"))],
            [("origsize", .number(7)), ("src", .file(packed)), ("id", .text("size"))],
            [("src", .file(packed + bytes(20))), ("id", .text("filled"))],
            [("origsize", .number(0)), ("src", .file(Zlib.pack([]))), ("id", .text("empty"))],
            // Only the checksum is missing, but the size is right.
            [("origsize", .text(String(text.count))), ("src", .file(packed.dropLast(4))), ("id", .text("cut"))],
        ])))
        XCTAssertEqual(file.entries.map(\.name), ["other.bin", "same.bin", "size.json", "filled.json", "empty.bin", "cut.json"])
        XCTAssertEqual(try file.entries.map { try file.read($0) }, [other, same, text, text, [], text])
        XCTAssertEqual(file.entries.map(\.size), [other.count, same.count, text.count, text.count, 0, text.count])
        XCTAssertNil(ResourceFiles.damageOf(file))
        var log: [String] = []
        let result = try ResourceFiles.extract(file, file.entries, FormatSamples.Folder(), RcoOptions(), Operation { log.append($0) })
        XCTAssertEqual(result.message, "6 files were extracted.")
        XCTAssertEqual(result.state, .good)
        XCTAssertEqual(log, [])
    }

    /// The size of a damaged file comes from a value that can be damaged, too. Sums of such sizes must not be too large for a number.
    func testDoesNotTakeImpossibleSizes() throws {
        let content = "no zlib data".utf8Bytes
        let sizes: [SampleRco.Value] = [.number(-5), .text("9223372036854775807"), .text("-9223372036854775808"), .number(1000), .text("99999999999999999999")]
        let entries = sizes.enumerated().map { [("origsize", $1), ("src", .file(content)), ("id", .text("a\($0)"))] as [(name: String, value: SampleRco.Value)] }
        let file = try RcoFile.open(FormatSamples.File("a.rco", SampleRco.build(entries)))
        XCTAssertEqual(file.entries.map(\.size), [content.count, content.count, content.count, 1000, content.count])
        // The last one is not a number, so nothing tells that the file is packed.
        XCTAssertEqual(file.entries.map(\.isDamaged), [true, true, true, true, false])
        XCTAssertEqual(ResourceFiles.damageOf(file), "4 parts could not be read: filetable/a0.bin, filetable/a1.bin, filetable/a2.bin, filetable/a3.bin.")
    }

    func testAnswersDamagedResourceFilesWithAnError() throws {
        FormatSamples.checkDamaged(data, 1500) { data in
            let file = try RcoFile.open(FormatSamples.File("a.rco", data))
            _ = file.toXml()
            _ = try file.extract(FormatSamples.Folder(), file.entries, everything, Operation())
        }
        // A list that leads back to its start.
        data.putI32le(0x50 + 20, 0)
        assertThrows(FormatException.self) { try RcoFile.open(self.system()) }
    }

    func testStopsWhenTheJobIsCancelled() throws {
        let output = FormatSamples.Folder()
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try ResourceFiles.extract([ResourceFile(file: self.system(), path: "a.rco")], output, self.everything, operation) }
        assertThrows(CancellationException.self) {
            let file = try RcoFile.open(self.system())
            return try file.extract(output, file.entries, self.everything, operation)
        }
        XCTAssertEqual(try output.count(), 0)
    }

    /// Thousands of values can point to the same long text. The memory of a phone would not be enough for that.
    func testRefusesFilesWhoseTextsNeedTooMuchMemory() {
        let count = 5000
        let text = [UInt8](repeating: 65, count: 100_000) + [0]
        var tree = bytes(28 + count * 16)
        tree.putI32le(4, count)
        tree.putI32le(16, -1)
        tree.putI32le(20, -1)
        for i in 0..<count {
            tree.putI32le(28 + i * 16, 100_000)
            tree.putI32le(28 + i * 16 + 4, RcoValue.text.rawValue)
        }
        var file = "RCOF".utf8Bytes + bytes(0x4C)
        file.putI32le(8, 0x50)
        file.putI32le(12, tree.count)
        file.putI32le(8 + 3 * 8, 0x50 + tree.count)
        file.putI32le(12 + 3 * 8, text.count)
        XCTAssertEqual(userMessage { try RcoDocument.parse(file + tree + text) }, "The file is too large.")
    }
}

/// An FTP server that only reads: files by their complete path.
private final class SmallFtpServer: Closeable, @unchecked Sendable {
    private let server: TcpServer
    private let files: [String: [UInt8]]

    init(_ files: [String: [UInt8]]) throws {
        self.files = files
        server = try TcpServer(port: 0, address: XCTUnwrap(IPv4("127.0.0.1")))
        startThread("FTP server") { [self] in
            while let client = try? server.accept() {
                startThread("FTP client") { [self] in
                    quietly { try serve(client) }
                    client.close()
                }
            }
        }
    }

    var address: FtpAddress { FtpAddress(host: "127.0.0.1", port: server.port) }

    func close() { server.close() }

    private func serve(_ client: TcpSocket) throws {
        var folder = "/"
        var data: TcpServer?
        defer { data?.close() }
        func say(_ text: String) throws { try client.output.write(text + "\r\n") }
        func send(_ content: [UInt8]) throws {
            try say("150 Opening data connection")
            if let target = try data?.accept() {
                try target.output.write(content)
                target.close()
            }
            try say("226 Done")
        }
        try say("220 Ready")
        let input = BufferedInput(client.input)
        while true {
            var signs: [UInt8] = []
            while true {
                let next = try input.read()
                if next < 0 { return }
                if next == 10 { break }
                if next != 13 { signs.append(UInt8(next)) }
            }
            let line = signs.text()
            let argument = line.substringAfter(" ", "")
            switch line.substringBefore(" ") {
            case "FEAT": try say("211-Features\r\n MLSD\r\n211 End")
            case "CWD":
                if files.keys.contains(where: { $0.hasPrefix(argument + "/") }) {
                    folder = argument
                    try say("250 OK")
                } else {
                    try say("550 No such folder")
                }
            case "PASV":
                data?.close()
                let next = try TcpServer(port: 0, address: XCTUnwrap(IPv4("127.0.0.1")))
                data = next
                try say("227 Entering passive mode (127,0,0,1,\(next.port >> 8),\(next.port & 255))")
            case "MLSD":
                let here = files.filter { $0.key.substringBeforeLast("/") == folder }.sorted { $0.key < $1.key }
                try send(here.map { "type=file;size=\($0.value.count); \($0.key.substringAfterLast("/"))\r\n" }.joined().utf8Bytes)
            case "RETR": if let content = files[argument] { try send(content) } else { try say("550 Not allowed") }
            default: try say("200 OK")
            }
        }
    }
}
