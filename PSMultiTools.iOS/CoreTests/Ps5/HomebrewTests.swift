import XCTest
@testable import Core

final class HomebrewTests: XCTestCase {
    private static let script = "const PAYLOAD = window.workingDir + '/eboot.elf';\nconst ROMDIR = window.workingDir + '/roms/';\n"
        + "return { mainText: \"Emulator One\", secondaryText: text(), imgPath: '/icon.png' };\n"
    private static let folder = "/data/homebrew/Emulator"
    private static let inside = "Path inside the homebrew folder."

    private var server: TestFtpServer!
    private let operation = Operation()
    private let manager = HomebrewManager()

    override func setUpWithError() throws { server = try TestFtpServer() }

    override func tearDown() {
        manager.close()
        server.close()
    }

    private func putHomebrew() {
        let folder = Self.folder
        server.put(folder + "/homebrew.js", Self.script).put(folder + "/sce_sys/icon0.png", "icon").put(folder + "/eboot.elf", "elf")
        server.put(folder + "/roms/a.zip", "1").put(folder + "/roms/sub/B.zip", "22").put(folder + "/roms/a.png", "picture").put(folder + "/roms/a.jpg", "other")
        server.put("/mnt/usb0/homebrew/Program/eboot.elf", "elf").put("/mnt/usb0/homebrew/Other/readme.txt", "x").put("/mnt/ext1/homebrew/Third/homebrew.js", "return { mainText: '' };")
        server.put("/mnt/usb12/homebrew/No/eboot.elf", "x").put("/mnt/disc/homebrew/No/eboot.elf", "x").folder("/mnt/usb1")
    }

    private var entries: [HomebrewEntry] { manager.state.value.entries ?? [] }

    private func entry(_ name: String) throws -> HomebrewEntry { try XCTUnwrap(entries.first { $0.name == name }, name) }

    func testListsHomebrewOnAllDrives() throws {
        putHomebrew()
        try manager.connect(server.address, operation)
        XCTAssertEqual(manager.state.value.text, "Connected to 127.0.0.1:\(server.port)")
        XCTAssertEqual(entries[0].name, "Emulator One")
        XCTAssertEqual(entries.map(\.name).sorted(), ["Emulator One", "Program", "Third"])
        let first = try entry("Emulator One")
        XCTAssertEqual(first.icon?.text(), "icon")
        XCTAssertEqual(first.pictureExtension, ".png")
        XCTAssertEqual(first.values, [.name: "Emulator One", .program: "/eboot.elf", .romFolder: "/roms/"])
        XCTAssertEqual(first.folderOf(.roms)?.trimEnd("/"), "/data/homebrew/Emulator/roms")
        XCTAssertNil(first.folderOf(.media))
        let player = HomebrewScript.parse("const MEDIADIR = `${window.workingDir}/media`;")
        XCTAssertEqual(Homebrew.contentFolder(first.item, try XCTUnwrap(player.mediaFolder), player.isMediaFolderComplete), "/data/homebrew/Emulator/media")
        let program = try entry("Program")
        XCTAssertEqual(program.item.path, "/mnt/usb0/homebrew/Program")
        XCTAssertTrue(program.values.isEmpty && program.icon == nil)
        XCTAssertEqual(program.command?.program, "/mnt/usb0/homebrew/Program/eboot.elf")
        XCTAssertNil(first.command)
        XCTAssertFalse(userMessage { try manager.save(program, [.name: "x"], operation) }.isEmpty)
        manager.close()
        XCTAssertFalse(manager.state.value.isConnected)
        XCTAssertEqual(userMessage { try manager.delete(program, operation) }, "Connect to the PS5 first.")
    }

    /// A script can also have the complete path of a place on the console. In that case nothing stands in front of it, and it begins like one of these places.
    func testFindsFoldersOutsideOfTheHomebrew() throws {
        let item = HomebrewItem(path: "/data/homebrew/App", hasScript: true)
        let cases = [
            ("'/mnt/usb0/roms/'", "/mnt/usb0/roms"),
            ("\"/user/data/roms\"", "/user/data/roms"),
            ("`/system_data/roms`", "/system_data/roms"),
            ("/* the drive */ '/mnt/ext1//roms' // M.2", "/mnt/ext1/roms"),
            ("'/data/homebrew/Other/roms'", "/data/homebrew/Other/roms"),
            // Everything else is in the folder of the homebrew.
            ("window.workingDir + '/mnt/usb0/roms'", "/data/homebrew/App/mnt/usb0/roms"),
            ("`${window.workingDir}/mnt/usb0/roms`", "/data/homebrew/App/mnt/usb0/roms"),
            ("`${''}/mnt/usb0/roms`", "/data/homebrew/App/mnt/usb0/roms"),
            ("DRIVE + '/mnt/roms'", "/data/homebrew/App/mnt/roms"),
            ("'/mnt/usb0' + '/user/roms'", "/data/homebrew/App/user/roms"),
            ("'/roms'", "/data/homebrew/App/roms"),
            ("'/data/roms'", "/data/homebrew/App/data/roms"),
            ("'/data/homebrew'", "/data/homebrew/App/data/homebrew"),
            ("'mnt/usb0/roms'", "/data/homebrew/App/mnt/usb0/roms"),
        ]
        for (code, folder) in cases {
            let script = HomebrewScript.parse("const PAYLOAD = \(code);\nconst ROMDIR = \(code);\nlet MEDIADIR = \(code);")
            let entry = HomebrewEntry(item: item, script: script, icon: nil)
            XCTAssertEqual(HomebrewContent.allCases.map(entry.folderOf), [folder, folder], code)
            XCTAssertEqual(Homebrew.contentFolder(item, try XCTUnwrap(script.payload), script.isPayloadComplete), folder, code)
            let help = folder.hasPrefix("/data/homebrew/App/") ? Self.inside : ""
            for field in [ScriptField.program, .romFolder, .mediaFolder] { XCTAssertEqual(entry.helpOf(field, try XCTUnwrap(entry.values[field])), help, code) }
        }
        // The help follows what the user types.
        let script = HomebrewScript.parse("const ROMDIR = '/roms';\nconst MEDIADIR = window.workingDir + '/media';\nconst ARGS = [];")
        let entry = HomebrewEntry(item: item, script: script, icon: nil)
        XCTAssertEqual(["/roms", " /mnt/usb0/roms ", "/mnt"].map { entry.helpOf(.romFolder, $0) }, [Self.inside, "", Self.inside])
        XCTAssertEqual(entry.helpOf(.mediaFolder, "/mnt/usb0/media"), Self.inside)
        XCTAssertEqual(entry.helpOf(.arguments, "/mnt/usb0/roms"), ScriptField.arguments.help)
    }

    func testManagesRomsOnAUsbDrive() throws {
        server.put("/data/homebrew/Stick/homebrew.js", "const ROMDIR = '/mnt/usb0/roms/';\nreturn { mainText: 'Stick' };")
        server.put("/mnt/usb0/roms/a.zip", "1").put("/mnt/usb0/roms/a.jpg", "picture")
        try manager.connect(server.address, operation)
        let entry = try entry("Stick")
        let roms = try manager.files(entry, .roms, operation)
        XCTAssertEqual(roms.map(\.path), ["/mnt/usb0/roms/a.zip"])
        XCTAssertEqual(try manager.picture(entry, roms[0], operation)?.text(), "picture")
        let temporary = try temporaryFolder()
        let files = try ["a.zip", "b.zip"].map { try temporary.put($0, "content of " + $0) }
        XCTAssertEqual(manager.replaceQuestion(entry, .roms, roms, files), "Already on the console: a.zip. Files with the same name are replaced.")
        _ = try manager.upload(entry, .roms, files, operation)
        XCTAssertEqual(server.text("/mnt/usb0/roms/b.zip"), "content of b.zip")
        XCTAssertFalse(server.exists("/data/homebrew/Stick/mnt"))
    }

    func testInstallsChangesAndDeletesHomebrew() throws {
        putHomebrew()
        try manager.connect(server.address, operation)
        let folder = try temporaryFolder().subfolder("New App")
        XCTAssertEqual(userMessage { try manager.install(folder, operation) }, "New App is not homebrew for websrv: it has no homebrew.js and no eboot.elf.")
        try folder.put("homebrew.js", "return { mainText: 'New' };")
        try folder.put("data/file.bin", "content")
        XCTAssertNil(manager.updateQuestion(folder))
        XCTAssertEqual(try manager.install(folder, operation), "New App was installed.")
        XCTAssertEqual(server.text("/data/homebrew/New App/data/file.bin"), "content")
        XCTAssertEqual(manager.updateQuestion(folder), "New App is already on the PS5. Its files are replaced. Other files in the folder are kept.")
        XCTAssertEqual(try manager.install(folder, operation), "New App was updated.")
        XCTAssertEqual(entries.count, 4)

        let entry = try entry("New")
        XCTAssertEqual(try manager.save(entry, [.name: " New "], operation), "Nothing has changed.")
        XCTAssertEqual(try manager.save(entry, [.name: "Newer", .romFolder: "/not there"], operation), "Newer: homebrew.js was saved.")
        XCTAssertEqual(server.text("/data/homebrew/New App/homebrew.js"), "return { mainText: 'Newer' };")
        let changed = try self.entry("Newer")
        XCTAssertEqual(try manager.replaceIcon(changed, Array("png".utf8), operation), "The icon of Newer was replaced.")
        XCTAssertEqual(server.text("/data/homebrew/New App/sce_sys/icon0.png"), "png")
        XCTAssertEqual(try self.entry("Newer").icon, Array("png".utf8))

        XCTAssertEqual(manager.deleteQuestion(changed), "/data/homebrew/New App will be deleted from the PS5 with all its files, including ROMs and saved games.")
        XCTAssertEqual(try manager.delete(changed, operation), "Newer was deleted.")
        XCTAssertFalse(server.exists("/data/homebrew/New App"))
        XCTAssertEqual(entries.count, 3)
    }

    /// The backup needs the file that the console has at this moment. The list can show an older icon, or none because it could not be read.
    func testSavesTheOriginalOfTheConsoleBeforeAChange() throws {
        putHomebrew()
        let icon = Self.folder + "/sce_sys/icon0.png"
        server.refused.insert(icon)
        try manager.connect(server.address, operation)
        let entry = try XCTUnwrap(entries.first { $0.item.folderName == "Emulator" })
        XCTAssertNil(entry.icon)
        server.refused = []
        server.put(entry.item.iconPath, "newer icon")
        let backups = try ConsoleBackups(root: temporaryFolder(), cache: temporaryFolder())
        try manager.keepOriginal(entry.item.iconPath, "test", "icon replaced", backups, operation)
        _ = try manager.replaceIcon(entry, Array("png".utf8), operation)
        XCTAssertEqual(server.text(icon), "png")
        let backup = try XCTUnwrap(backups.list("test").first)
        XCTAssertEqual(backup.files, [BackupFile(name: "icon0.png", remotePath: icon)])
        XCTAssertEqual(backup.reason, "icon replaced")
        try use(ConsoleFtp.connect(server.address, operation)) { try backup.restore($0, operation) }
        XCTAssertEqual(server.text(icon), "newer icon")
        // A new file has no original, so there is no empty backup.
        try manager.keepOriginal(Self.folder + "/roms/sub/B.png", "test", "picture replaced", backups, operation)
        XCTAssertEqual(backups.list("test").count, 1)
    }

    func testManagesRomsAndTheirPictures() throws {
        putHomebrew()
        try manager.connect(server.address, operation)
        let entry = try entry("Emulator One")
        let roms = try manager.files(entry, .roms, operation)
        XCTAssertEqual(roms.map(\.name), ["a.zip", "B.zip"])
        XCTAssertEqual(try manager.files(entry, .media, operation).count, 0)
        XCTAssertEqual(try manager.picture(entry, roms[0], operation)?.text(), "picture")
        XCTAssertNil(try manager.picture(entry, roms[1], operation))
        try manager.replacePicture(entry, roms[1], Array("new".utf8), operation)
        XCTAssertEqual(server.text("/data/homebrew/Emulator/roms/sub/B.png"), "new")

        let temporary = try temporaryFolder()
        let files = try ["a.zip", "c.zip"].map { try temporary.put($0, "content of " + $0) }
        XCTAssertEqual(manager.replaceQuestion(entry, .roms, roms, files), "Already on the console: a.zip. Files with the same name are replaced.")
        XCTAssertNil(manager.replaceQuestion(entry, .roms, roms, [files[1]]))
        XCTAssertEqual(try manager.upload(entry, .roms, files, operation), "2 files were uploaded to the console.")
        XCTAssertEqual(try manager.upload(entry, .roms, [files[1]], operation), "c.zip was uploaded to the console.")
        XCTAssertEqual(server.text("/data/homebrew/Emulator/roms/a.zip"), "content of a.zip")

        XCTAssertEqual(manager.deleteQuestion(roms[0], .roms), "\(roms[0].path) will be deleted from the PS5 together with its picture.")
        try manager.delete(roms[0], .roms, operation)
        let folder = "/data/homebrew/Emulator/roms/"
        XCTAssertEqual(server.paths.filter { $0.hasPrefix(folder) }.map { $0.removePrefix(folder) }, ["c.zip", "sub", "sub/B.png", "sub/B.zip"])
    }

    func testManagesFilesBelowACalculatedPath() throws {
        let folder = "/data/homebrew/Player"
        let script = "\u{FEFF}const PAYLOAD = `${window.workingDir}/player.elf`;\r\nconst MEDIADIR = `${window.workingDir}/media`;\r\nreturn { mainText: `Player`, secondaryText: `${PAYLOAD}` };\r\n"
        server.put(folder + "/homebrew.js", script).put(folder + "/media/a.mp4", "1").put(folder + "/media/sub/b.png", "2").put(folder + "/films/c.mp4", "3")
        try manager.connect(server.address, operation)
        let entry = try entry("Player")
        XCTAssertEqual(entry.values, [.name: "Player", .program: "/player.elf", .mediaFolder: "/media"])
        XCTAssertEqual(entry.folderOf(.media), folder + "/media")
        XCTAssertEqual(try manager.files(entry, .media, operation).map(\.path), [folder + "/media/a.mp4", folder + "/media/sub/b.png"])

        // Saving without a change leaves the file alone, byte for byte.
        XCTAssertEqual(try manager.save(entry, entry.values, operation), "Nothing has changed.")
        XCTAssertEqual(server.data(folder + "/homebrew.js"), Array(script.utf8))
        XCTAssertFalse(server.commands.contains { $0.hasPrefix("STOR") })

        XCTAssertEqual(try manager.save(entry, [.mediaFolder: "/films", .program: "/new $player.elf"], operation), "Player: homebrew.js was saved.")
        let expected = script.replacingOccurrences(of: "}/media`", with: "}/films`").replacingOccurrences(of: "}/player.elf`", with: "}/new \\$player.elf`")
        XCTAssertEqual(server.data(folder + "/homebrew.js"), Array(expected.utf8))
        let changed = try self.entry("Player")
        XCTAssertEqual(changed.values[.program], "/new $player.elf")
        XCTAssertEqual(try manager.files(changed, .media, operation).map(\.name), ["c.mp4"])
        let file = try temporaryFolder().put("d.mp4", "4")
        _ = try manager.upload(changed, .media, [file], operation)
        XCTAssertEqual(server.text(folder + "/films/d.mp4"), "4")
    }

    func testSkipsAFileThatCannotBeRead() throws {
        putHomebrew()
        server.refused.insert("/data/homebrew/Emulator/homebrew.js")
        try manager.connect(server.address, operation)
        XCTAssertEqual(Set(entries.map(\.name)), ["Emulator", "Third", "Program"])
        server.password = "other"
        let address = FtpAddress(host: "127.0.0.1", port: server.port)
        XCTAssertEqual(userMessage { try manager.connect(address, operation) }, "The FTP server at 127.0.0.1:\(server.port) refused the user name or password.")
        XCTAssertFalse(manager.state.value.isConnected)
    }

    func testStartsProgramsThroughWebsrv() throws {
        let values = Ps5Samples.values
        let status = Atomic(200)
        let web = try TestHttpServer { _ in TestAnswer(status.value, "") }
        defer { web.close() }
        let host = "127.0.0.1"
        let program = "/data/homebrew/My App/eboot.elf"
        let arguments = [program, "/roms/a b.zip", "back\\slash", "ä&=+*~()'!"]
        try WebSrv.start(host, HomebrewCommand(program: program, arguments: arguments, folder: "/data/homebrew/My App", isBackground: true), operation, port: web.port)
        XCTAssertEqual(web.requests.last?.path, values["websrv.start"])
        try WebSrv.launch(" 127.0.0.1 ", "PPSA01650", operation, port: web.port)
        XCTAssertEqual(web.requests.last?.path, values["websrv.launch"])
        XCTAssertEqual(try WebSrv.pageAddress(host, WebSrv.fileBrowser, port: web.port), "http://127.0.0.1:\(web.port)/fs/")
        func launchMessage(_ host: String, port: Int) -> String { userMessage { try WebSrv.launch(host, "PPSA01650", operation, port: port) } }
        status.value = 503
        XCTAssertEqual(userMessage { try WebSrv.start(host, HomebrewCommand(program: "/a/eboot.elf"), operation, port: web.port) }, "eboot.elf could not be started. Check that the file is on the console and not already running.")
        XCTAssertEqual(launchMessage(host, port: web.port), "The console could not start PPSA01650. Check that it is installed.")
        status.value = 404
        XCTAssertEqual(launchMessage(host, port: web.port), "The program that answers is not websrv, or its version is too old.")
        status.value = 500
        XCTAssertEqual(launchMessage(host, port: web.port), "websrv answered with error 500.")
        XCTAssertEqual(launchMessage("a b", port: web.port), "a b is not a valid IP address.")
        let missing = "websrv does not answer at 127.0.0.1:1. Send the websrv payload to the PS5 first."
        XCTAssertEqual(launchMessage(host, port: 1), missing)
        XCTAssertEqual(userMessage { try WebSrv.pageAddress(host, WebSrv.startPage, port: 1) }, missing)
        let cancelled = Operation()
        cancelled.cancel()
        assertThrows(CancellationException.self) { try WebSrv.launch(host, "PPSA01650", cancelled, port: 1) }
    }
}
