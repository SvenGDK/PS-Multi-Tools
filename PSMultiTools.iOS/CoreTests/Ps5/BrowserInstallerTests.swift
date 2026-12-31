import XCTest
@testable import Core

final class BrowserInstallerTests: XCTestCase {
    private var server: TestFtpServer!
    private var folder: DiskFolder!
    private var files: DiskFolder!
    private var backups: ConsoleBackups!
    private var operation: Core.Operation!
    private let log = Ps5Log()
    private let values = Ps5Samples.values

    override func setUpWithError() throws {
        server = try TestFtpServer()
        folder = try temporaryFolder()
        files = try folder.subfolder("files")
        backups = try ConsoleBackups(root: DiskFolder(folder.path + "/backups"), cache: folder.subfolder("cache"))
        operation = log.operation()
    }

    override func tearDown() { server.close() }

    private func installer(hasSystem: Bool = true, hasApp: Bool = true) -> BrowserInstaller {
        BrowserInstaller(address: server.address, backups: backups, systemFiles: hasSystem ? files : nil, appFiles: hasApp ? files : nil)
    }

    /// Creates all files of both kinds below one folder.
    private func putFiles() throws {
        for kind in BrowserFiles.allCases {
            while let name = try kind.missingIn(files.subfolder(kind.id)) { try files.put(kind.id + "/" + name, name.hasSuffix("param.json") ? values["browser.param.in"] : name) }
        }
    }

    func testAddsTheSameRowsAsTheDesktopProgram() throws {
        for name in ["browser.old", "browser.new"] { try Ps5Samples.compare(name, folder) { try BrowserInstaller.addRows($0, "https://start.example/", $1) } }
        for name in ["browser.unknown", "browser.missing"] { try Ps5Samples.compare(name, folder) { try BrowserInstaller.addRows($0, "x", $1) } }
        XCTAssertEqual(try BrowserInstaller.withStartPage(Array(values["browser.param.in"].utf8), "https://new.example/?a=1&b=ä").text(), values["browser.param.out"])
        for text in ["[]", "{", ""] { XCTAssertEqual(userMessage { try BrowserInstaller.withStartPage(Array(text.utf8), "x") }, "The param.json of the browser has an unknown format.") }
    }

    func testInstallsTheSystemApp() throws {
        try putFiles()
        server.folder("/system_ex/rnps/apps")
        server.answers["MTRW"] = "200 Done."
        let (message, backup) = try installer().install(.automatic, " https://new.example/?a=1&b=ä ", operation)
        XCTAssertEqual(message, "The web browser is installed. If it does not appear on the home screen, restart the PS5.")
        XCTAssertNil(backup)
        let root = "/system_ex/rnps/apps/NPXS40169"
        let expected = Set(BrowserFiles.system.names.map { root + "/" + $0 })
        XCTAssertEqual(Set(server.paths.filter { $0.hasPrefix(root) && server.data($0) != nil }), expected)
        XCTAssertEqual(server.text(root + "/appdb/NPXS40169/param.json"), values["browser.param.out"])
        XCTAssertEqual(server.text(root + "/manifest.json"), "manifest.json")
        XCTAssertTrue(log.lines.contains("/system_ex is writable."))

        let check = try installer().check(operation)
        XCTAssertTrue(check.isReady)
        XCTAssertEqual(check.message, "The system app is already installed. Installing it again replaces its files.")
    }

    func testAddsTheEntryToTheDatabase() throws {
        try putFiles()
        let original = try Ps5Samples.data("browser.new")
        server.put(UpdateBlocker.appPath, original)
        let (message, saved) = try installer().install(.automatic, "https://start.example/", operation)
        XCTAssertEqual(message, "The web browser was added to the home screen of all users. Restart the PS5 now: press the PS button, choose Power and Restart PS5.")
        XCTAssertTrue(log.lines.contains { $0.hasPrefix("/system_ex cannot be made writable: ") })
        try folder.put("result.db", XCTUnwrap(server.data(UpdateBlocker.appPath)))
        XCTAssertEqual(try Ps5Samples.rows(folder.path + "/result.db"), values["db.browser.new.rows"])
        XCTAssertEqual(server.text("/data/apps/NPXS20102/icon0.png"), "icon0.png")
        let backup = try XCTUnwrap(saved)
        XCTAssertEqual(backup.reason, "web browser added")
        XCTAssertTrue(BrowserInstaller.restoreQuestion(backup, "console").hasPrefix("The app.db from the backup"))
        _ = try BrowserInstaller.restore(server.address, backup, operation)
        XCTAssertEqual(server.data(UpdateBlocker.appPath), original)
    }

    func testChangesNothingWhenALayoutIsUnknown() throws {
        try putFiles()
        try server.put(UpdateBlocker.appPath, Ps5Samples.data("browser.unknown"))
        let error = userMessage { try installer().install(.database, "", operation) }
        XCTAssertTrue(error.hasPrefix("The firmware of this console uses a different layout of app.db: "), error)
        XCTAssertFalse(server.commands.contains { $0.hasPrefix("STOR") })
        XCTAssertEqual(userMessage { try installer().install(.system, "", operation) }, "The FTP server cannot make /system_ex writable. Use the ftpsrv payload, or add the browser to app.db.")
    }

    func testNamesMissingFilesBeforeItStarts() throws {
        XCTAssertEqual(installer().problem(.database), "The file icon0.png is missing. It is part of PS Multi Tools 16. Choose its folder NPXS20102.")
        XCTAssertEqual(installer().problem(.system)?.hasSuffix("Choose its folder NPXS40169."), true)
        XCTAssertEqual(installer(hasSystem: false, hasApp: false).problem(.automatic)?.hasSuffix("Choose its folder NPXS40169."), true)
        XCTAssertFalse(try installer().check(operation).isReady)
        XCTAssertTrue(log.lines.contains("The FTP server has no access to app.db."))
        try putFiles()
        for method in BrowserMethod.allCases { XCTAssertNil(installer().problem(method)) }
        XCTAssertNil(installer(hasSystem: false).problem(.automatic))
        XCTAssertEqual(userMessage { try installer().install(.automatic, "file:///x", operation) }, "Enter an address that starts with http:// or https://.")
        // The folder of the entry can also be chosen itself.
        XCTAssertNil(try BrowserInstaller(address: server.address, backups: backups, systemFiles: nil, appFiles: files.subfolder("NPXS20102")).problem(.database))
        XCTAssertEqual(try installer().check(operation).message, "The web browser cannot be installed yet. The log shows what is missing.")
        try server.put(UpdateBlocker.appPath, Ps5Samples.data("browser.new"))
        XCTAssertEqual(try installer().check(operation).message, "The web browser can be installed.")
    }
}
