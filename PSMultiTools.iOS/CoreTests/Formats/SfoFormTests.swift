import XCTest
@testable import Core

final class SfoFormTests: XCTestCase {
    private let form = SfoForm()

    private func rows() -> [SfoRow] { form.state.value.groups.flatMap(\.rows) + form.state.value.languages }

    private func row<R: SfoRow>(_ key: String, _ type: R.Type = R.self, file: StaticString = #filePath, line: UInt = #line) throws -> R {
        try XCTUnwrap(rows().first { $0.key == key } as? R, "There is no row \(key).", file: file, line: line)
    }

    private func text(_ key: String) throws -> SfoTextRow { try row(key) }

    private func preset(_ name: String) throws -> SfoFile { try XCTUnwrap(SfoPresets.all.first { $0.name == name }).create() }

    /// The names of the desktop program.
    private static let kinds: [(name: String, kind: SfoKind)] = [("Text", .text), ("Number", .number), ("TextUnterminated", .textUnterminated), ("Data", .data)]
    private static let consoles: [(name: String, console: ConsoleId)] = [("PS3", .ps3), ("PS4", .ps4), ("PSP", .psp), ("Vita", .vita)]

    func testShowsAndChangesTheSameRowsAsTheDesktopProgram() throws {
        var differences: [String] = []
        let cases = try Expected.read("formats/sfo-form.json").items
        XCTAssertEqual(cases.count, 12)
        for item in cases {
            let form = SfoForm()
            let name = try XCTUnwrap(item.textAt("name"))
            let sfo = try SfoFile.parse(XCTUnwrap(parseHex(XCTUnwrap(item.textAt("data")))))
            if item.textAt("isNew")?.lowercased() == "true" { form.create(sfo) } else { form.open(sfo) }
            var before = linesOf(form)
            let steps = try item.at("steps").items
            XCTAssertEqual(before, try steps[0].at("lines").strings, name)
            for step in steps.dropFirst() {
                let action = try XCTUnwrap(step.textAt("action"))
                let message = play(form, action)
                let now = linesOf(form)
                let expected = try step.at("lines").strings
                let fresh = now.filter { !before.contains($0) }.distinct()
                if expected != fresh {
                    let missing = expected.filter { !fresh.contains($0) }, added = fresh.filter { !expected.contains($0) }
                    differences.append("\(name), \(action):\n  expected \(missing)\n  but was  \(added)")
                }
                let gone = Set(before).subtracting(now).count
                if try step.at("gone").int != gone { differences.append("\(name), \(action): \(try step.at("gone").int) lines gone expected, but was \(gone)") }
                let wanted = step.textAt("message")
                if wanted != message { differences.append("\(name), \(action): \(wanted ?? "nothing") expected, but was \(message ?? "nothing")") }
                before = now
            }
            XCTAssertEqual(form.toBytes().toHex(), item.textAt("result"), name)
        }
        XCTAssertEqual(differences.joined(separator: "\n"), "")
    }

    func testCreatesTheSameNewFilesAsTheDesktopProgram() throws {
        let expected = try Expected.read("formats/sfo-presets.json").items
        XCTAssertEqual(SfoPresets.all.map(\.name), expected.map { $0.textAt("Name") })
        XCTAssertEqual(SfoPresets.all.map { preset in Self.consoles.first { $0.console == preset.console }?.name }, expected.map { $0.textAt("console") })
        XCTAssertEqual(SfoPresets.all.map { $0.create().toBytes().toHex() }, expected.map { $0.textAt("data") })
    }

    func testTakesChangesBack() throws {
        form.open(try preset("PS4 game or app"))
        let start = form.toBytes()
        XCTAssertFalse(form.state.value.isChanged || form.state.value.canUndo)
        for name in ["N", "Na", "Name"] { try text("TITLE").set(name) }
        let flags: SfoFlagsRow = try row("ATTRIBUTE")
        flags.set(flags.switches[0], true)
        try text("APP_VER").remove()
        XCTAssertFalse(try text("APP_VER").isSet)
        form.undo()
        XCTAssertEqual(try text("APP_VER").text, "01.00")
        form.undo()
        XCTAssertEqual(try row("ATTRIBUTE", SfoFlagsRow.self).text, "0x00000000")
        XCTAssertEqual(try text("TITLE").text, "Name")
        form.undo()
        XCTAssertEqual(form.toBytes(), start)
        XCTAssertFalse(form.state.value.isChanged || form.state.value.canUndo)
        for _ in 0..<5 { form.redo() }
        XCTAssertFalse(try text("APP_VER").isSet)
        XCTAssertFalse(form.state.value.canRedo)
        form.undo()
        try text("TITLE").set("Other")
        XCTAssertFalse(form.state.value.canRedo)
        form.markSaved(form.toBytes())
        XCTAssertFalse(form.state.value.isChanged)
    }

    func testKeepsAWrongValueUntilItIsCorrected() throws {
        form.create(try preset("PSP UMD game"))
        XCTAssertTrue(form.state.value.isChanged)
        XCTAssertEqual(form.fileName, "PARAM.SFO")
        try row("DISC_NUMBER", SfoNumberRow.self).set("two")
        try text("DISC_ID").set(String(repeating: "x", count: 20))
        try text("DISC_VERSION").remove()
        // Other changes do not lose what was typed.
        XCTAssertEqual(try row("DISC_NUMBER", SfoNumberRow.self).text, "two")
        XCTAssertEqual(form.file.number("DISC_NUMBER"), 1)
        let problem = try XCTUnwrap(form.checkBeforeSaving())
        XCTAssertEqual(problem.message, "These values were not applied: Disc ID, Disc number. Correct them, then save again.")
        XCTAssertEqual(problem.key, "DISC_ID")
        try row("DISC_NUMBER", SfoNumberRow.self).set("2")
        try text("DISC_ID").set("ULES00001")
        XCTAssertNil(form.checkBeforeSaving())
        XCTAssertEqual(try SfoFile.parse(form.toBytes()).number("DISC_NUMBER"), 2)
        // An empty text of a missing parameter is no error and adds nothing.
        try text("DISC_VERSION").set("")
        XCTAssertFalse(try text("DISC_VERSION").isSet)
    }

    func testAppliesTheOpenEditorBeforeSaving() throws {
        form.open(try preset("PS Vita app"))
        XCTAssertEqual(form.fileName, "param.sfo")
        form.startNew()
        let editor = try XCTUnwrap(form.state.value.editor)
        XCTAssertTrue(editor.knownKeys.contains("PUBTOOLINFO") && !editor.knownKeys.contains("TITLE"))
        XCTAssertEqual(editor.knownKeys, editor.knownKeys.sorted())
        editor.setKey("NEW_KEY")
        form.state.value.editor?.setKind(.data)
        form.state.value.editor?.setValue("0")
        // The user does not see the table, so its input does not count.
        XCTAssertNil(form.checkBeforeSaving())
        let problem = try XCTUnwrap(form.checkBeforeSaving(isTableShown: true))
        XCTAssertTrue(problem.isInEditor)
        XCTAssertEqual(problem.message, "Enter pairs of hexadecimal digits, for example 01 A0 FF.")
        form.state.value.editor?.setValue("01")
        XCTAssertNil(form.checkBeforeSaving(isTableShown: true))
        XCTAssertEqual(form.file.find("NEW_KEY")?.data, [1])
        XCTAssertEqual(form.state.value.editor?.isDirty, false)
        form.state.value.editor?.remove()
        XCTAssertNil(form.state.value.editor)
        XCTAssertFalse(form.state.value.isChanged)
    }

    func testKeepsTheObjectsOfRowsThatLookTheSame() throws {
        form.open(try preset("PS3 disc game"))
        let before = rows()
        try text("TITLE").set("Name")
        for (old, new) in zip(before, rows()) { XCTAssertEqual(old === new, old.key != "TITLE", old.key) }
    }

    func testFindsTheFileOfAGame() throws {
        let game = try temporaryFolder()
        XCTAssertEqual(userMessage { try SfoForm.findIn(game) }, "\(game.name) contains no PARAM.SFO.")
        try game.write("PARAM.SFO", [1])
        XCTAssertEqual(try SfoForm.findIn(game).size, 1)
        try game.folder("sce_sys").write("param.sfo", [1, 2])
        XCTAssertEqual(try SfoForm.findIn(game).size, 2)
        try game.folder("PS3_GAME").write("PARAM.SFO", [1, 2, 3])
        XCTAssertEqual(try SfoForm.findIn(game).size, 3)
    }

    func testWritesAnUnchangedFileBackByteForByte() throws {
        for preset in SfoPresets.all {
            // One of the parameters has a format that nobody knows.
            var data = preset.create().toBytes()
            data.putU16le(20 + 16 + 2, 0x0808)
            let sfo = try SfoFile.parse(data)
            XCTAssertEqual(sfo.toBytes(), data, preset.description)
            form.open(sfo)
            XCTAssertEqual(form.toBytes(), data)
            // A changed value and a new name keep the format, too.
            let key = sfo.entries[1].key
            try sfo.set(key, "x")
            try sfo.rename(key, key + "_")
            let copy = try XCTUnwrap(SfoFile.parse(sfo.toBytes()).find(key + "_"))
            XCTAssertEqual(copy.type, .textUnterminated)
            XCTAssertEqual(copy.text, "x")
            XCTAssertTrue(sfo.toBytes().part(20, 16 * sfo.entries.count).chunked(16).contains { $0.u16le(2) == 0x0808 })
        }
    }

    // Things that fields of iOS do

    func testIgnoresTextsThatAreNoChange() throws {
        form.open(try preset("PS4 game or app"))
        let title = try text("TITLE")
        title.set("New title")
        XCTAssertFalse(form.state.value.canUndo)
        // Two letters can come before the page has the row with the first one.
        title.set("N")
        title.set("Na")
        title.set("New title")
        XCTAssertEqual(try text("TITLE").text, "New title")
        // A field reports its text once more when it goes away together with its value.
        title.remove()
        title.set("New title")
        XCTAssertFalse(try text("TITLE").isSet)
        try text("TITLE").set("New title")
        XCTAssertTrue(try text("TITLE").isSet)
        // The same letters in another form are a change: one sign, or a letter with an accent behind it.
        try text("TITLE").set("\u{E9}")
        try text("TITLE").set("e\u{301}")
        XCTAssertEqual(form.file.find("TITLE")?.data, [0x65, 0xCC, 0x81, 0])
    }

    func testAddsATitleThatIsTooLongForItsField() throws {
        let sfo = try preset("PS Vita app")
        try sfo.set("TITLE", String(repeating: "ä", count: 80), maxLength: 256)
        form.open(sfo)
        form.addLanguage(try XCTUnwrap(form.state.value.missingLanguages.first { $0.key == "TITLE_04" }))
        XCTAssertEqual(form.file.text("TITLE_04"), String(repeating: "ä", count: 63))
        XCTAssertEqual(form.file.find("TITLE_04")?.maxLength, 128)
    }

    func testGoesAwayWithItsPage() throws {
        weak var gone: SfoForm?
        let row: SfoRow
        do {
            let form = SfoForm()
            form.open(try preset("PS4 update"))
            form.select("TITLE")
            gone = form
            row = form.state.value.groups[0].rows[0]
        }
        XCTAssertNil(gone)
        // The page can still have a row for a moment.
        row.remove()
    }

    // The steps of the desktop program

    /// Does what the user would do on the page. Returns the message that is shown.
    private func play(_ form: SfoForm, _ action: String) -> String? {
        let parts = action.components(separatedBy: " ")
        let key = parts.at(1) ?? ""
        let value = parts.dropFirst(2).joined(separator: " ")
        let state = form.state.value
        let row = (state.groups.flatMap(\.rows) + state.languages).first { $0.key == key }
        let editor = state.editor
        switch parts[0] {
        case "text": (row as? SfoTextRow)?.set(value)
        case "number": (row as? SfoNumberRow)?.set(value)
        case "version": (row as? SfoVersionRow)?.set(value)
        case "choose":
            let row = row as? SfoChoiceRow
            row?.choices.first { $0.value == value }.map { row?.choose($0) }
        case "flags": (row as? SfoFlagsRow)?.set(value)
        case "flag":
            let row = row as? SfoFlagsRow
            row?.switches.first { $0.tip == "0x" + value.substringBefore(" ") }.map { row?.set($0, value.hasSuffix("on")) }
        case "remove": form.remove(key)
        case "console": Self.consoles.first { $0.name == key }.map { form.showConsole($0.console) }
        case "language":
            state.missingLanguages.first { $0.key == key }.map { form.addLanguage($0) }
            form.closeEditor()
        case "select": form.select(key)
        case "new": form.startNew()
        case "apply": editor?.apply()
        case "save": return form.checkBeforeSaving().map { "\($0.title)|\($0.message)" }
        case "editor":
            switch key {
            case "key": editor?.setKey(value)
            case "kind": Self.kinds.first { $0.name == value }.map { editor?.setKind($0.kind) }
            case "value": editor?.setValue(value)
            default: editor?.setSize(Int(value))
            }
        default: XCTFail("Unknown action \(action)")
        }
        return nil
    }

    private func shown(_ value: Bool) -> String { value ? "True" : "False" }

    private func linesOf(_ form: SfoForm) -> [String] {
        let state = form.state.value
        var lines: [String] = []
        lines.append("console \(Self.consoles.first { $0.console == state.console }!.name)")
        let some = state.missingLanguages.enumerated().filter { $0.offset % 13 == 0 }.map(\.element.label).joined(separator: ", ")
        lines.append("missing \(state.missingLanguages.count) \(some)")
        for group in state.groups { for row in group.rows { lines.append("\(group.name): \(lineOf(row))") } }
        for row in state.languages { lines.append("language \(lineOf(row))") }
        for row in state.table { lines.append("row \(row.key)|\(row.value)|\(row.label)|\(row.kind)|\(row.size)") }
        if let editor = state.editor {
            let size = editor.hasSize ? editor.size.map { String($0) } ?? "" : ""
            let known = editor.key.isEmpty ? editor.knownKeys.count : 0
            let start = "editor \(editor.heading)|\(editor.applyLabel)|\(editor.key)|\(editor.kind.label)|\(editor.value)|\(size)"
            lines.append("\(start)|\(editor.valueLabel)|\(editor.description)|\(editor.meaning)|\(editor.error ?? "")|\(known)")
        }
        return lines
    }

    private func lineOf(_ row: SfoRow) -> String {
        let value: String
        switch row {
        case let row as SfoTextRow: value = "text \(row.text)|\(row.size)|\(shown(row.isMultiline))|\(row.example)"
        case let row as SfoNumberRow: value = "number \(row.text)"
        case let row as SfoVersionRow: value = "version \(row.text)|\(row.meaning)|\(row.example)"
        case let row as SfoChoiceRow:
            let known = row.choices.filter { !$0.isUnknown }
            value = "choice \(row.selected?.value ?? "")|\(row.selected?.label ?? "")|\(known.count)|\(known.prefix(2).map(\.label).joined(separator: ", "))"
        case let row as SfoFlagsRow:
            value = "flags \(row.text)|\(row.switches.count)|\(row.switches.filter(\.isOn).map { "\($0.tip) \($0.label)" }.joined(separator: ", "))"
        default: value = "?"
        }
        return "\(row.key)|\(row.label)|\(shown(row.isSet))|\(value)|\(row.error ?? "")|\(row.hint ?? "")"
    }
}
