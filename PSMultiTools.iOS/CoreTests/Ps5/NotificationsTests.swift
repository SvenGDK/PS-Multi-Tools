import XCTest
@testable import Core

final class NotificationsTests: XCTestCase {
    private var server: TestFtpServer!
    private var folder: DiskFolder!
    private var editor: NotificationEditor!
    private var operation: Core.Operation!
    private let log = Ps5Log()
    private let values = Ps5Samples.values

    override func setUpWithError() throws {
        server = try TestFtpServer()
        folder = try temporaryFolder()
        operation = log.operation()
        let backups = try ConsoleBackups(root: DiskFolder(folder.path + "/backups"), cache: folder.subfolder("cache"))
        editor = NotificationEditor(backups: backups, host: NotificationBookmark(name: "Host", url: "http://192.168.1.2/"))
    }

    override func tearDown() { server.close() }

    private var state: NotificationState { editor.state.value }

    private func putSample(_ name: String = "notification.new", _ path: String = NotificationDatabase.remotePath) throws { try server.put(path, Ps5Samples.data(name)) }

    func testWritesTheSameTextAsTheDesktopProgram() {
        func page(_ name: String, _ url: String) -> NotificationBookmark { NotificationBookmark(name: name, url: url) }
        XCTAssertEqual(NotificationDatabase.notification("Debug settings", [page("Open", "pssettings:play?function=debug_settings")], false), values["notification.link"])
        XCTAssertEqual(NotificationDatabase.notification("Größe \"A\" \\ <b> 😀", [page("Öffnen", "https://example.org/?a=1&b='2'")], false), values["notification.special"])
        XCTAssertEqual(NotificationDatabase.notification("Web browser", [page("One", "https://one.example/"), page("Two", "https://two.example/")], true), values["notification.browser"])
    }

    func testChangesBothLayoutsLikeTheDesktopProgram() throws {
        for name in ["notification.old", "notification.new"] {
            let file = try Ps5Samples.compare(name, folder) { database, _ in
                try NotificationDatabase.addLink(database, [268_435_456, 268_435_457], "Debug", "pssettings:play")
                try NotificationDatabase.addBrowser(database, [268_435_456], [NotificationBookmark(name: "One", url: "https://one.example/")])
                try NotificationDatabase.remove(database, 9)
            }
            let lines = try ConsoleDatabase.read(file) { database in
                try NotificationDatabase.list(database).map { "\($0.id)|\($0.user)|\($0.text)|\($0.address)" } + [NotificationDatabase.users(database).map(String.init).joined(separator: "|")]
            }
            XCTAssertEqual(lines.joined(separator: "\n"), values["\(name).list"])
        }
    }

    func testRefusesUnknownLayouts() throws {
        func add(_ database: SqlDatabase, _ users: [Int] = [1]) throws { try NotificationDatabase.addLink(database, users, "a", "b:") }
        func problem(_ columns: String) throws -> String {
            let file = try TestDatabase.create(folder.path + "/\(UUID().uuidString).db", "CREATE TABLE notification (\(columns))")
            return userMessage { try ConsoleDatabase.change(file) { try add($0) } }
        }
        let known = "id, user_id, " + (2...15).map { "c\($0)" }.joined(separator: ", ")
        XCTAssertEqual(try problem("id, user_id"), "The firmware of this console stores notifications in an unknown way (2 columns). Nothing was changed.")
        XCTAssertEqual(try problem(known.replacingOccurrences(of: "user_id", with: "other")), "The firmware of this console stores notifications in an unknown way (16 columns). Nothing was changed.")
        XCTAssertEqual(try problem(known + ", title_icon, more NOT NULL"), "The firmware of this console needs a value in the unknown column more. Nothing was changed.")
        let file = try TestDatabase.create(folder.path + "/empty.db", "CREATE TABLE a (b)", "CREATE TABLE notification (\(known), more NOT NULL DEFAULT 1)")
        func message(_ change: (SqlDatabase) throws -> Void) -> String { userMessage { try ConsoleDatabase.change(file, change) } }
        XCTAssertEqual(message { try NotificationDatabase.remove($0, 5) }, "The notification does not exist anymore.")
        XCTAssertEqual(message { try add($0, []) }, "Choose a user first.")
        XCTAssertEqual(message { try NotificationDatabase.addBrowser($0, [1], []) }, "Add at least one page for the web browser.")
        try ConsoleDatabase.change(file) { try add($0) }
        let other = try TestDatabase.create(folder.path + "/other.db", "CREATE TABLE a (b)")
        XCTAssertEqual(userMessage { try ConsoleDatabase.read(other, NotificationDatabase.list) }, "The file contains no notifications. Choose the notification2.db of a PS5.")
    }

    func testHasAllLinksOfTheDesktopProgram() {
        XCTAssertEqual(NotificationDatabase.actions.count, 99)
        XCTAssertEqual(Set(NotificationDatabase.actions).count, 99)
        XCTAssertEqual(NotificationDatabase.actions.first, "pssettings:play?mode=settings&function=debug_settings")
        XCTAssertFalse(NotificationDatabase.actions.contains { $0.isEmpty || $0 != $0.trim() })
        XCTAssertFalse(NotificationDatabase.readyLinks.isEmpty)
        XCTAssertTrue(NotificationDatabase.readyLinks.allSatisfy { $0.url.contains(":") && !$0.url.contains(" ") && $0.name.isNotBlank })
    }

    func testAddsAndRemovesNotificationsOnAConsole() throws {
        try putSample()
        try editor.load(server.address, operation)
        let start = state
        XCTAssertEqual(start.users.map(\.label), ["All users", "User 10000000 (268435456)", "User 10000001 (268435457)"])
        XCTAssertEqual(start.countText, "3 notifications")
        XCTAssertEqual(start.entries.map(\.id), [10, 9, 7])
        XCTAssertEqual(start.entries.map(\.text), ["(no text)", "(unknown format)", "Astro: ready Now"])
        XCTAssertEqual(userMessage { try editor.save(server.address, operation) }, "Nothing was changed.")

        XCTAssertNil(editor.addLink(" Settings ", " pssettings:play "))
        editor.choose(start.users[2])
        editor.add(NotificationBookmark(name: "Second", url: "pshomeui:main"))
        editor.removePage(state.pages[1])
        XCTAssertNil(editor.addPage("Page", "https://page.example/"))
        editor.addBrowser()
        editor.remove(start.entries[1])
        editor.remove(start.entries[1])
        editor.remove(start.entries[2])
        editor.takeBack(state.changes.last!)
        XCTAssertEqual(state.changes.map(\.text), ["Settings", "Second", "Web browser", "(unknown format)"])
        XCTAssertEqual(state.changes[0].detail.replacingOccurrences(of: "All users.", with: "All users"), "pssettings:play. All users")
        XCTAssertEqual(editor.saveQuestion("console"), "4 changes will be written to the PS5 at console. Notifications that arrive at that moment can be lost.")
        log.clear()
        let done = try editor.save(server.address, operation)
        XCTAssertEqual(done.message, "The notifications were written. Open the notifications on the PS5. If they have not changed, restart the console.")
        XCTAssertEqual(log.lines.filter { $0.hasPrefix("Added") || $0.hasPrefix("Removed") }, ["Added: Settings", "Added: Second", "Added: Web browser", "Removed: (unknown format)"])
        XCTAssertTrue(state.changes.isEmpty)
        XCTAssertEqual(state.entries.map(\.text), ["Web browser", "Second", "Settings", "Settings", "(no text)", "Astro: ready Now"])
        XCTAssertEqual(state.entries.map(\.address), ["http://192.168.1.2/", "pshomeui:main", "pssettings:play", "pssettings:play", "", "psgm:play"])

        XCTAssertTrue(editor.restoreQuestion(done.backup, "console").contains(done.backup.title))
        XCTAssertEqual(
            try editor.restore(done.backup, server.address, operation),
            "The old notifications are back. Open the notifications on the PS5. If they have not changed, restart the console."
        )
        try editor.load(server.address, operation)
        XCTAssertEqual(state.entries.map(\.id), [10, 9, 7])
    }

    func testLeavesOutANotificationThatIsGoneAlready() throws {
        try putSample()
        try editor.load(server.address, operation)
        editor.remove(state.entries[0])
        editor.remove(state.entries[1])
        let file = folder.path + "/changed.db"
        try folder.put("changed.db", XCTUnwrap(server.data(NotificationDatabase.remotePath)))
        try ConsoleDatabase.change(file) { try NotificationDatabase.remove($0, 10) }
        try server.put(NotificationDatabase.remotePath, DiskFile(file).readAll())
        _ = try editor.save(server.address, operation)
        XCTAssertTrue(log.lines.contains("(no text): the notification is already gone."))
        XCTAssertEqual(state.entries.map(\.id), [7])
    }

    func testFindsTheUsersInTheOlderFile() throws {
        server.folder("/system_data")
        XCTAssertEqual(userMessage { try editor.load(server.address, operation) }, "The console has no \(NotificationDatabase.remotePath).")
        let empty = try TestDatabase.create(folder.path + "/empty.db", values.lines("db.notification.new.sql")[0])
        try server.put(NotificationDatabase.remotePath, DiskFile(empty).readAll())
        XCTAssertEqual(userMessage { try editor.load(server.address, operation) }, "No user has notifications yet. Take a screenshot on the console, which creates one, and load again.")
        try putSample("notification.old", NotificationDatabase.oldRemotePath)
        try editor.load(server.address, operation)
        XCTAssertEqual(state.users.map(\.id), [nil, 268_435_456, 268_435_457])
        XCTAssertEqual(state.countText, "0 notifications")
    }

    func testChecksOwnLinks() {
        XCTAssertEqual(editor.addLink("", "a:b"), "Enter a name and an address.")
        XCTAssertEqual(editor.addLink("a", "b"), "The address needs a scheme such as pssettings: or https:, and no spaces.")
        XCTAssertEqual(editor.addLink("a", "b: c"), "The address needs a scheme such as pssettings: or https:, and no spaces.")
        XCTAssertEqual(editor.addLink("a", "psgm:play?id="), "This address needs a value at its end, for example a title ID.")
        XCTAssertEqual(editor.addPage("a", "ftp://x"), "Enter a name and an address that starts with http:// or https://.")
        XCTAssertFalse(editor.addresses(filter: "PSSETTINGS").isEmpty)
        XCTAssertTrue(editor.addresses(filter: "PSSETTINGS").allSatisfy { $0.hasPrefix("pssettings") })
        XCTAssertEqual(editor.addresses().count, 99)
    }
}
