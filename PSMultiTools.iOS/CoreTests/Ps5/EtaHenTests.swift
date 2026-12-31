import XCTest
@testable import Core

final class EtaHenTests: XCTestCase {
    private var server: TestFtpServer!
    private var folder: DiskFolder!
    private var editor: EtaHenEditor!
    private let log = Ps5Log()
    private let values = Ps5Samples.values

    override func setUpWithError() throws {
        server = try TestFtpServer()
        folder = try temporaryFolder()
        editor = newEditor()
    }

    override func tearDown() { server.close() }

    private func newEditor() -> EtaHenEditor {
        EtaHenEditor(backups: ConsoleBackups(root: DiskFolder(folder.path + "/backups"), cache: folder), copies: DiskFolder(folder.path + "/copies"))
    }

    private func option(_ key: String) -> EtaHenOption { EtaHenConfig.options.first { $0.key == key }! }

    private func item(_ key: String) -> EtaHenItem { editor.state.value.items.first { $0.option.key == key }! }

    func testChangesTheFileLikeTheDesktopProgram() throws {
        for i in values.samples("etahen") {
            let config = EtaHenConfig.parse(Array(values["etahen.\(i).in"].utf8))
            XCTAssertEqual(["FTP", "Klog", "StartOption", "last", "unknown"].map { config[$0] ?? "null" }.joined(separator: "|"), values["etahen.\(i).values"])
            for change in values["etahen.\(i).changes"].components(separatedBy: "|") { try config.set(change.substringBefore("="), change.substringAfter("=")) }
            XCTAssertEqual(config.toBytes(), Array(values["etahen.\(i).out"].utf8), "\(i)")
        }
    }

    func testHasTheOptionsOfTheDesktopProgram() {
        let lines = EtaHenConfig.options.sorted { $0.key < $1.key }.map { option in
            let parts: [String] = [
                option.group, option.key, option.label, "\(option.kind)".capitalizedFirst, option.fallback, option.choices.joined(separator: ","), String(option.minimum), String(option.maximum),
                option.help,
            ]
            return parts.joined(separator: "|")
        }
        XCTAssertEqual(lines.joined(separator: "\n"), values["etahen.options"])
        XCTAssertEqual(EtaHenConfig.options.count, 36)
    }

    func testKeepsTextInOtherCharacterSets() throws {
        let start = Array("; gr".utf8) + [0xF6, 0xDF] + Array("e\r\n[Settings]\r\nFTP=".utf8)
        let config = EtaHenConfig.parse(start + Array("1\r\n".utf8))
        try config.set("FTP", "0")
        XCTAssertEqual(config.toBytes(), start + Array("0\r\n".utf8))
        XCTAssertEqual(userMessage { try config.set("FTP", "0\nKlog=1") }, "The value of FTP contains a line break.")
    }

    func testChecksNumbers() {
        for option in EtaHenConfig.options where option.kind == .number {
            XCTAssertNil(EtaHenConfig.check(option, String(option.minimum)))
            XCTAssertNil(EtaHenConfig.check(option, String(option.maximum)))
            for text in ["", "x", "-1", "1.5", String(option.maximum + 1), "99999999999", "٣"] { XCTAssertNotNil(EtaHenConfig.check(option, text), option.key + " " + text) }
        }
    }

    func testLoadsChangesAndSavesSettings() throws {
        let operation = log.operation()
        XCTAssertEqual(userMessage { try editor.load(server.address, operation) }, "The console has no /data/etaHEN/config.ini. Start etaHEN once to create the file.")
        let number = EtaHenConfig.options.first { $0.kind == .number }!
        let choice = EtaHenConfig.options.first { $0.kind == .choice }!
        let text = "[Settings]\nFTP=1\nKlog=0\n\(number.key)=0\(number.minimum)\n\(choice.key)=77\nown=x\n"
        server.put(EtaHenConfig.remotePath, text)
        try editor.load(server.address, operation)
        XCTAssertTrue(editor.state.value.isLoaded && editor.state.value.source.hasPrefix("Loaded from 127.0.0.1 at "))
        XCTAssertEqual(editor.state.value.changeText, "No changes")
        XCTAssertNil(editor.loadQuestion())
        XCTAssertEqual(userMessage { try editor.save(server.address, operation) }, "Nothing was changed.")
        XCTAssertEqual(item(choice.key).choices.last, "Other value (77)")
        XCTAssertEqual(item(choice.key).index, choice.choices.count)

        editor.setSwitch(option("FTP"), true)
        editor.setNumber(number, "")
        editor.choose(choice, choice.choices.count)
        XCTAssertEqual(editor.state.value.changes, 0)
        editor.setSwitch(option("FTP"), false)
        editor.setNumber(number, "abc")
        editor.choose(choice, 1)
        XCTAssertEqual(editor.state.value.changeText, "3 changes")
        XCTAssertEqual(editor.loadQuestion(), "3 changes on this page will be lost.")
        XCTAssertEqual(userMessage { try editor.save(server.address, operation) }, item(number.key).problem)
        editor.undo(number)
        editor.setSwitch(option("Klog"), true)

        // etaHEN has written something since the file was loaded.
        server.put(EtaHenConfig.remotePath, text + "new=1\n")
        let (message, saved) = try editor.save(server.address, operation)
        XCTAssertEqual(message, "The settings were saved on the console. etaHEN uses them the next time it starts.")
        XCTAssertEqual(server.text(EtaHenConfig.remotePath), "[Settings]\nFTP=0\nKlog=1\n\(number.key)=0\(number.minimum)\n\(choice.key)=1\nown=x\nnew=1\n")
        let backup = try XCTUnwrap(saved)
        XCTAssertEqual(backup.reason, "3 etaHEN settings changed")
        XCTAssertTrue(log.lines.contains("FTP: 1 -> 0"))
        XCTAssertEqual(editor.state.value.changes, 0)
        XCTAssertTrue(editor.state.value.source.hasPrefix("Saved on 127.0.0.1 at "))

        let other = newEditor()
        other.loadCopy("other")
        XCTAssertFalse(other.state.value.isLoaded)
        other.loadCopy(" 127.0.0.1 ")
        XCTAssertTrue(other.state.value.isLoaded && other.state.value.source.hasPrefix("Safety copy from "))
        XCTAssertEqual(other.state.value.items.first { $0.option.key == "FTP" }?.isOn, false)

        XCTAssertTrue(editor.restoreQuestion(backup, "console").hasSuffix("will be written to the PS5 at console."))
        XCTAssertEqual(try editor.restore(backup, server.address, operation), "The old settings are back on the console. etaHEN uses them the next time it starts.")
        XCTAssertEqual(server.text(EtaHenConfig.remotePath), text + "new=1\n")
        XCTAssertTrue(item("FTP").isOn)
    }

    func testCreatesTheFileOfANewConsole() throws {
        editor.setSwitch(option("Klog"), true)
        XCTAssertNil(try editor.save(server.address, log.operation()).backup)
        XCTAssertEqual(server.text(EtaHenConfig.remotePath), "[Settings]\nKlog=1\n")
        XCTAssertEqual(log.lines, ["The console has no settings file yet. It will be created.", "Klog: not set -> 1"])
        XCTAssertEqual(editor.state.value.groups.first?.group, "Startup")
        XCTAssertEqual(editor.state.value.groups.reduce(0) { $0 + $1.items.count }, 36)
        editor.setSwitch(option("Klog"), false)
        editor.setSwitch(option("FTP"), false)
        editor.undoAll()
        XCTAssertEqual(editor.state.value.changes, 0)
    }
}
