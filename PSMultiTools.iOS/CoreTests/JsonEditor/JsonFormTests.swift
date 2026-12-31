import XCTest
@testable import Core

final class JsonFormTests: XCTestCase {
    private var errors: [String] = []
    private var form: JsonForm!
    private var real = ""

    override func setUpWithError() throws {
        form = JsonForm(type: .param) { [unowned self] in errors.append($0) }
        real = try XCTUnwrap(try Expected.read("json/texts.json").textAt("real"))
    }

    private var state: JsonFormState { form.state.value }

    private func row<R: JsonRow>(_ key: String, _ type: R.Type = R.self, file: StaticString = #filePath, line: UInt = #line) throws -> R {
        try XCTUnwrap(state.groups.flatMap(\.rows).first { $0.keyName == key } as? R, "There is no row \(key).", file: file, line: line)
    }

    private func text(_ key: String) throws -> JsonTextRow { try row(key) }

    private func open(_ text: String) throws { try form.open(text.utf8Bytes, "param.json") }

    func testShowsTheRowsOfAFile() throws {
        try open(real)
        XCTAssertTrue(state.canEditRows)
        XCTAssertEqual(state.title, "Game ü\u{1F600}  PPSA01234")
        let names = ["General", "Versions", "Titles", "Age limits", "Attributes", "Memory", "Sharing", "Activities", "Creation", "Other values"]
        XCTAssertEqual(state.groups.map(\.name), names)
        XCTAssertEqual(state.groups.map(\.count), [4, 1, 2, 2, 1, 0, 1, 0, 0, 1])
        let title = try text("titleId")
        XCTAssertEqual([title.label, title.text, title.help, title.error], ["Title ID", "PPSA01234", nil, nil])
        XCTAssertEqual(try text("attribute").meaning, "0x30000000")
        XCTAssertEqual(try row("applicationCategoryType", JsonChoiceRow.self).selected?.label, "Game")
        XCTAssertFalse(try text("masterVersion").isSet)
        XCTAssertEqual(try row("newKey", JsonRawRow.self).text, "1.50e+3")
        XCTAssertEqual(try row("ageLevel", JsonAgesRow.self).entries.map { [$0.country.code, $0.text] }, [["default", "0"], ["US", "17"]])
        XCTAssertEqual(try row("addcont.serviceIdForSharing", JsonListRow.self).entries.map(\.text), ["UP9000-PPSA01234_00", ""])
        XCTAssertFalse(state.isChanged || state.hasUnsavedChanges || state.canUndo || state.canRedo)
        XCTAssertEqual(form.toBytes(), real.utf8Bytes)
    }

    func testChangesOnlyThePartOfTheTextThatBelongsToARow() throws {
        try open(real)
        try text("titleId").set("PPSA99999")
        XCTAssertEqual(state.text, real.replacingOccurrences(of: "\"titleId\": \"PPSA01234\"", with: "\"titleId\": \"PPSA99999\""))
        XCTAssertEqual(state.issues.map(\.path), ["contentId"])
        XCTAssertEqual(form.groupOf("contentId")?.name, "General")
        XCTAssertTrue(state.isChanged)
        form.undo()
        XCTAssertEqual(state.text, real)
        XCTAssertFalse(state.isChanged)
        form.redo()
        XCTAssertEqual(try text("titleId").text, "PPSA99999")
    }

    func testShowsTheChangesOfAnEarlierRunAgain() throws {
        let changed = real.replacingOccurrences(of: "PPSA01234", with: "PPSA99999")
        try form.restore(changed, real.utf8Bytes, "param.json")
        XCTAssertEqual(try text("titleId").text, "PPSA99999")
        XCTAssertTrue(state.isChanged && state.hasUnsavedChanges)
        XCTAssertTrue(form.isUntouched(real.utf8Bytes))
        form.undo()
        XCTAssertEqual(state.text, real)
        XCTAssertFalse(state.hasUnsavedChanges)
    }

    func testShowsNoValuesForARestoredTextWithAnError() throws {
        form.create()
        try form.restore(real.replacingOccurrences(of: "PPSA01234\"", with: "PPSA01234"), nil, "param.json")
        XCTAssertNotNil(state.problem)
        XCTAssertEqual(state.title, "")
        XCTAssertEqual(state.groups.reduce(0) { $0 + $1.count }, 0)
        XCTAssertTrue(state.hasUnsavedChanges)
        XCTAssertFalse(state.canEditRows || state.canUndo)
        form.typeText(real)
        form.read()
        XCTAssertEqual(try text("titleId").text, "PPSA01234")
    }

    func testTakesTypingInOneRowBackInOneStep() throws {
        try open(real)
        for id in ["PPSA0123", "PPSA012", "PPSA0129", "PPSA01299"] { try text("titleId").set(id) }
        try text("contentVersion").set("01.005.000")
        try text("titleId").set("PPSA00000")
        form.undo()
        XCTAssertEqual(try text("titleId").text, "PPSA01299")
        form.undo()
        XCTAssertEqual(try text("contentVersion").text, "01.004.000")
        form.undo()
        XCTAssertEqual(state.text, real)
        XCTAssertFalse(state.canUndo)
        for _ in 0..<4 { form.redo() }
        XCTAssertEqual(try text("titleId").text, "PPSA00000")
    }

    func testKeepsTheTypedFormOfANumberUntilAnotherRowChanges() throws {
        try open(real)
        try text("attribute").set("0x100")
        XCTAssertEqual(try text("attribute").text, "0x100")
        XCTAssertEqual(try text("attribute").meaning, "0x100")
        XCTAssertTrue(state.text.contains("\"attribute\": 256,"))
        try text("attribute").set("0x1g")
        let wrong = try text("attribute")
        XCTAssertEqual([wrong.text, wrong.error], ["0x1g", "Enter a whole number."])
        XCTAssertTrue(wrong.isInvalid)
        XCTAssertTrue(state.text.contains("\"attribute\": 256,"))
        guard case let .refused(title, message, path) = form.checkBeforeSaving() else { return XCTFail("The value is not complete.") }
        XCTAssertEqual([title, message, path], ["A value is not complete", "Correct \"Attribute 1\" first.", "attribute"])
        try text("contentVersion").set("01.005.000")
        XCTAssertEqual(try text("attribute").text, "256")
        XCTAssertNil(try text("attribute").error)
        guard case .ready = form.checkBeforeSaving() else { return XCTFail("Nothing is wrong.") }
        try text("attribute").set("5000000000")
        XCTAssertEqual(try text("attribute").error, "Use a number from 0 to 4294967295.")
        XCTAssertFalse(try text("attribute").isInvalid)
        guard case let .question(_, _, details) = form.checkBeforeSaving() else { return XCTFail("The value looks wrong.") }
        XCTAssertEqual(details, ["Attribute 1: Use a number from 0 to 4294967295."])
    }

    func testAcceptsFirmwareAsPeopleWriteIt() throws {
        try open("{}")
        try text("requiredSystemSoftwareVersion").add()
        XCTAssertEqual(try text("requiredSystemSoftwareVersion").meaning, "Firmware 01.00")
        try text("requiredSystemSoftwareVersion").set("4.51")
        let row = try text("requiredSystemSoftwareVersion")
        XCTAssertEqual([row.text, row.meaning, row.error], ["4.51", "Firmware 04.51", nil])
        XCTAssertEqual(state.text, "{\n  \"requiredSystemSoftwareVersion\": \"0x0451000000000000\"\n}")
        row.set("4.5")
        XCTAssertEqual(try text("requiredSystemSoftwareVersion").error, "Use 0x and 16 digits, for example 0x0451000000000000.")
        XCTAssertTrue(state.text.contains("\"4.5\""))
    }

    func testKeepsTheLengthOfValuesThatAreFilledWithBlanks() throws {
        try open("{\"deeplinkUri\":\"abc       \",\"titleId\":\"PPSA00001\"}")
        XCTAssertEqual(try text("deeplinkUri").text, "abc")
        for value in ["abcdefghij", "abcdefghi", "ab "] { try text("deeplinkUri").set(value) }
        XCTAssertEqual(try text("deeplinkUri").text, "ab ")
        XCTAssertEqual(state.text, "{\"deeplinkUri\":\"ab        \",\"titleId\":\"PPSA00001\"}")
    }

    func testOffersKnownValuesAndKeepsAnUnknownOne() throws {
        try open(#"{"applicationCategoryType":7,"applicationDrmType":"free","pubtools":{"submission":true}}"#)
        let type = try row("applicationCategoryType", JsonChoiceRow.self)
        XCTAssertEqual([type.selected?.text, type.selected?.label], ["7", "Unknown"])
        XCTAssertEqual(type.choices.count, 9)
        XCTAssertEqual(type.error, "Known values: 0, 65536, 65792, 131328, 131584, 16777216, 33554432, 67108864.")
        type.choose(type.choices[1])
        let license = try row("applicationDrmType", JsonChoiceRow.self)
        license.choose(try XCTUnwrap(license.choices.first { $0.label == "Demo" }))
        try row("pubtools.submission", JsonSwitchRow.self).set(false)
        XCTAssertEqual(state.text, #"{"applicationCategoryType":65536,"applicationDrmType":"demo","pubtools":{"submission":false}}"#)
        XCTAssertEqual(try row("applicationCategoryType", JsonChoiceRow.self).choices.count, 8)
        XCTAssertFalse(try row("pubtools.submission", JsonSwitchRow.self).isOn)
    }

    func testEditsLists() throws {
        try open(real)
        func ids() throws -> JsonListRow { try row("addcont.serviceIdForSharing") }
        try ids().set(ids().entries[1], "EP1")
        XCTAssertEqual(try ids().entries[1].error, "Use 19 characters in the form UP9000-PPSA12345_00.")
        XCTAssertNil(try ids().error)
        try ids().set(ids().entries[1], "EP9000-PPSA01234_00")
        try ids().addEntry()
        // The places of this list stay, only their texts are removed.
        try ids().removeEntry(ids().entries[0])
        XCTAssertEqual(try ids().entries.map(\.text), ["", "EP9000-PPSA01234_00", ""])
        XCTAssertTrue(state.text.contains("[\"                   \", \"EP9000-PPSA01234_00\", \"                   \"]"))
        func games() throws -> JsonListRow { try row("savedata.titleIdForTransferringPs4") }
        try games().add()
        try games().addEntry()
        try games().addEntry()
        try games().set(games().entries[1], " CUSA00001 ")
        XCTAssertEqual(try games().entries[1].text, " CUSA00001 ")
        try games().removeEntry(games().entries[0])
        XCTAssertEqual(try games().entries.map(\.text), ["CUSA00001"])
        // A button that was pressed twice.
        try games().removeEntry(JsonListEntry(index: 5, text: "", error: nil))
        XCTAssertEqual(try games().entries.count, 1)
    }

    func testEditsActivities() throws {
        try open(#"{"gameIntent":{"permittedIntents":[{"intentType":"launchActivity","x":1},{"intentType":"new"},5]}}"#)
        func kinds() throws -> JsonIntentsRow { try row("gameIntent.permittedIntents") }
        XCTAssertEqual(try kinds().entries.map(\.selected.label), ["Start an activity", "new", ""])
        XCTAssertEqual(try kinds().entries.map(\.choices.count), [4, 5, 5])
        try kinds().choose(kinds().entries[0], kinds().entries[0].choices[1])
        try kinds().choose(kinds().entries[2], kinds().entries[2].choices[3])
        try kinds().addEntry()
        try kinds().removeEntry(kinds().entries[1])
        let intents = #"{"intentType":"joinSession","x":1},{"intentType":"launchTournamentMatch"},{"intentType":"launchActivity"}"#
        XCTAssertEqual(state.text, #"{"gameIntent":{"permittedIntents":["# + intents + "]}}")
    }

    func testEditsTitles() throws {
        try open(real)
        func titles() throws -> JsonLanguagesRow { try row("localizedParameters") }
        XCTAssertEqual(try titles().mainTitle, "Game ü\u{1F600}")
        XCTAssertEqual(try titles().free.count, 28)
        XCTAssertEqual(try titles().free[0].name, "Arabic")
        XCTAssertEqual(try titles().setAllText, "The title will be set for all 2 languages of the file.")
        try titles().addLanguage(XCTUnwrap(titles().free.first { $0.code == "fr-FR" }))
        let wanted = [["de-DE", "Spiel ü\u{1F600}"], ["en-US", "Game ü\u{1F600}"], ["fr-FR", "Game ü\u{1F600}"]]
        XCTAssertEqual(try titles().entries.map { [$0.language.code, $0.text] }, wanted)
        try titles().set(titles().entries[2], "Jeu ")
        XCTAssertEqual(try titles().entries[2].text, "Jeu ")
        try titles().setDefault(XCTUnwrap(titles().languages.first { $0.code == "de-DE" }))
        XCTAssertEqual(state.title, "Spiel ü\u{1F600}  PPSA01234")
        try titles().removeLanguage(titles().entries[0])
        XCTAssertEqual(try titles().default?.code, "de-DE")
        XCTAssertEqual(state.issues.map(\.text), ["Titles: The default language German has no title."])
        try titles().setAll("One")
        try titles().addAll()
        XCTAssertEqual(try titles().count, 30)
        XCTAssertTrue(try titles().entries.allSatisfy { $0.text == "One" })
        XCTAssertTrue(try titles().free.isEmpty)
        // The keys were sorted before, so they still are.
        let names = try XCTUnwrap(JsonFile.parse(state.text).root.find("localizedParameters") as? JsonGroup).names
        XCTAssertEqual(names, names.sorted())
    }

    func testEditsAges() throws {
        try open(real)
        func ages() throws -> JsonAgesRow { try row("ageLevel") }
        XCTAssertEqual(try ages().free.count, 69)
        try ages().set(ages().entries[0], "x")
        try ages().set(ages().entries[1], "18")
        XCTAssertTrue(try ages().isInvalid)
        XCTAssertEqual(try ages().entries.map(\.error), ["Use an age from 0 to 99.", nil])
        XCTAssertTrue(state.text.contains("\"US\": 18"))
        try ages().set(ages().entries[0], "3")
        XCTAssertFalse(try ages().isInvalid)
        try ages().addCountry(XCTUnwrap(ages().free.first { $0.code == "DE" }))
        XCTAssertEqual(try ages().entries.map { [$0.country.code, $0.text] }, [["default", "3"], ["DE", "3"], ["US", "18"]])
        XCTAssertEqual(try ages().setAll("100"), "Use an age from 0 to 99.")
        XCTAssertNil(try ages().setAll("12"))
        XCTAssertEqual(try ages().setAllText, "The age will be set for all 3 entries.")
        try ages().addAll()
        XCTAssertEqual(try ages().count, 71)
        try ages().removeCountry(XCTUnwrap(ages().entries.first { $0.country.code == "US" }))
        try ages().remove()
        XCTAssertFalse(try ages().isSet)
        try ages().add()
        XCTAssertEqual(try ages().entries.map { [$0.country.name, $0.text] }, [["All other countries", "0"]])
    }

    func testEditsValuesWithoutAnOwnField() throws {
        try open(real)
        func new() throws -> JsonRawRow { try row("newKey") }
        try new().set("[1,")
        XCTAssertEqual(try [new().text, new().error], ["[1,", "Enter a JSON value: \"text\", 12, true, [ ... ] or { ... }."])
        try new().set("[1,{\"a\":2}]")
        XCTAssertTrue(state.text.contains("\"newKey\": [\r\n    1,\r\n    {\r\n      \"a\": 2\r\n    }\r\n  ],\r\n"))
        XCTAssertEqual(form.addValue("a..b", "1"), "Enter a name such as newKey or group.newKey.")
        XCTAssertNil(form.addValue("pubtools.x", "abc"))
        XCTAssertNil(form.addValue("y", "true"))
        XCTAssertEqual(state.groups.last?.rows.map(\.keyName), ["newKey", "pubtools.x", "y"])
        XCTAssertEqual(try row("pubtools.x", JsonRawRow.self).text, "\"abc\"")
        try row("pubtools.x", JsonRawRow.self).remove()
        XCTAssertFalse(state.text.contains("pubtools"))
        XCTAssertNil(form.addValue("titleId.x", "1"))
        XCTAssertEqual(errors, ["\"titleId\" holds a single value in this file. Remove it first."])
        XCTAssertEqual(try text("titleId").text, "PPSA01234")
    }

    func testFindsTheRowOfAValue() throws {
        try open(real)
        func placeOf(_ name: String) -> [String]? { form.placeOf(name).map { [state.groups[$0.index].name, $0.row.keyName] } }
        XCTAssertEqual(placeOf("contentId"), ["General", "contentId"])
        XCTAssertEqual(placeOf("savedata.titleIdForTransferringPs4"), ["Sharing", "savedata.titleIdForTransferringPs4"])
        XCTAssertNil(placeOf("missing"))
        // A new value in a group without a row of its own is a part of the row for the whole group.
        XCTAssertNil(form.addValue("own.group.value", "1"))
        XCTAssertEqual(form.placeOf("own.group.value")?.index, state.groups.count - 1)
        XCTAssertEqual(form.placeOf("own.group.value")?.row.keyName, "own")
        XCTAssertNil(form.placeOf("owner"))
    }

    func testKeepsNamesWithDotsApartFromGroups() throws {
        try open(#"{"a.b":1,"a":{"b":2}}"#)
        func others() -> [JsonRawRow] { state.groups.last?.rows.compactMap { $0 as? JsonRawRow } ?? [] }
        let rows = others()
        rows[0].set("5")
        XCTAssertEqual(others().map(\.text), ["5", "{\n  \"b\": 2\n}"])
        rows[1].set("6")
        XCTAssertEqual(state.text, #"{"a.b":5,"a":6}"#)
    }

    func testShowsThePlainTextAndItsFirstError() throws {
        try open(real)
        let broken = real.replacingOccurrences(of: "\"applicationCategoryType\": 0,", with: "\"applicationCategoryType\": 0")
        form.typeText(broken)
        XCTAssertNil(state.problem)
        XCTAssertTrue(state.isChanged)
        form.read()
        XCTAssertEqual(state.problem, JsonProblem(message: JsonReader.noComma, line: 7, column: 3))
        XCTAssertFalse(state.canEditRows)
        // The last readable values stay on the page, but nothing can change them.
        try text("titleId").set("PPSA99999")
        _ = try row("ageLevel", JsonAgesRow.self).setAll("5")
        XCTAssertEqual(state.text, broken)
        XCTAssertEqual(try text("titleId").text, "PPSA01234")
        guard case let .refused(_, message, path) = form.checkBeforeSaving() else { return XCTFail("The text has an error.") }
        XCTAssertEqual(message, "Line 7, column 3: Unexpected character. A comma may be missing before it. The console would not be able to read the file.")
        XCTAssertNil(path)
        form.undo()
        XCTAssertEqual(state.text, real)
        XCTAssertTrue(state.canEditRows)
    }

    func testDoesNotLoseTextThatWasTypedAMomentAgo() throws {
        try open("{\"titleId\":\"PPSA00001\"}")
        form.typeText("{\"titleId\":\"PPSA00002\"}")
        try text("contentVersion").add()
        // The keys of the file are in alphabetical order, so a new one gets its place there.
        XCTAssertEqual(state.text, "{\"contentVersion\":\"01.000.000\", \"titleId\":\"PPSA00002\"}")
    }

    func testOpensADamagedFileAsText() throws {
        try open("{\"titleId\":")
        XCTAssertEqual(state.text, "{\"titleId\":")
        XCTAssertEqual(state.problem?.line, 1)
        XCTAssertFalse(state.groups.flatMap(\.rows).contains { $0.isSet })
        XCTAssertTrue(state.issues.isEmpty)
        XCTAssertEqual(userMessage { try form.open([0x7B, 0xFC], "param.json") }, "param.json is not a text file.")
        XCTAssertEqual(state.text, "{\"titleId\":")
    }

    func testRemovesCommentsWhenItIsSaved() throws {
        try open("{\n  // id\n  \"titleId\": \"PPSA00001\",\n}")
        XCTAssertTrue(state.hasExtras)
        let data = form.toBytes()
        XCTAssertEqual(data.text(), "{\n  \"titleId\": \"PPSA00001\"\n}")
        XCTAssertFalse(state.hasExtras)
        XCTAssertTrue(state.isChanged)
        form.markSaved(data)
        XCTAssertFalse(state.isChanged)
        XCTAssertTrue(form.isUntouched(data))
        XCTAssertFalse(form.isUntouched("{}".utf8Bytes))
        form.undo()
        XCTAssertTrue(state.hasExtras && state.isChanged)
    }

    func testStartsNewFiles() throws {
        form.create()
        XCTAssertEqual(state.title, "Homebrew  PPSA99999")
        XCTAssertFalse(state.isChanged)
        XCTAssertEqual(form.placeText(nil), "New param.json, not saved yet")
        // Another program was faster and has written a file at the place of the new one.
        XCTAssertFalse(form.isUntouched("{}".utf8Bytes))
        try text("titleId").set("PPSA00001")
        XCTAssertEqual(form.placeText("/a/param.json", isReadOnly: true), "/a/param.json (read-only) (changed)")
        for type in [JsonFileType.param, .manifest] {
            for template in type.templates {
                let fresh = JsonForm(type: type)
                fresh.create(template: template)
                XCTAssertNil(fresh.state.value.problem, template.name)
                XCTAssertTrue(fresh.state.value.issues.isEmpty, template.name)
                XCTAssertEqual(fresh.state.value.groups.last?.rows.count, 0, template.name)
            }
        }
        let manifest = JsonForm(type: .manifest)
        manifest.create()
        XCTAssertEqual(manifest.state.value.title, "NPXS00000")
    }

    func testFindsTheFileOfABackupFolder() throws {
        let backup = try temporaryFolder()
        XCTAssertNil(try JsonFileType.param.findIn(backup))
        try backup.folder("SCE_SYS").write("Param.json", "{}".utf8Bytes)
        XCTAssertEqual(try JsonFile.bytesOf(XCTUnwrap(JsonFileType.param.findIn(backup))).text(), "{}")
        try backup.write("manifest.json", "{}".utf8Bytes)
        XCTAssertEqual(try JsonFileType.manifest.findIn(backup)?.name, "manifest.json")
    }

    func testKeepsTheObjectsOfRowsThatLookTheSame() throws {
        try open(real)
        let before = state.groups.flatMap(\.rows)
        try text("contentVersion").set("01.005.000")
        for (old, new) in zip(before, state.groups.flatMap(\.rows)) { XCTAssertEqual(old === new, old.keyName != "contentVersion", old.keyName) }
    }

    func testJoinsTypedLettersToSteps() throws {
        let history = TextHistory()
        var text = ""
        for letter in "ab\ncd" {
            history.add(text, text + String(letter), TextHistory.typing)
            text += String(letter)
        }
        for _ in 0..<2 {
            history.add(text, String(text.dropLast()), TextHistory.typing)
            text = String(text.dropLast())
        }
        XCTAssertEqual(text, "ab\n")
        text = try XCTUnwrap(history.undo(text))
        XCTAssertEqual(text, "ab\ncd")
        text = try XCTUnwrap(history.undo(text))
        XCTAssertEqual(text, "ab\n")
        text = try XCTUnwrap(history.undo(text))
        XCTAssertEqual(text, "ab")
        text = try XCTUnwrap(history.redo(text))
        history.add(text, "x" + text, TextHistory.typing)
        XCTAssertNil(history.redo("x" + text))
        XCTAssertEqual(history.undo("x" + text), text)
    }

    // Values of another kind than expected

    /// The desktop program ended with an unexpected error when a file has a text in the place of a list.
    func testAnswersAValueInThePlaceOfAListWithAClearMessage() throws {
        let cases: [(json: String, key: String)] = [
            (#"{"savedata":{"titleIdForTransferring":"PPSA00001"}}"#, "savedata.titleIdForTransferring"),
            (#"{"addcont":{"serviceIdForSharing":{"a":1}}}"#, "addcont.serviceIdForSharing"),
            (#"{"asa":{"sign":5}}"#, "asa.sign"), (#"{"asa":{"sign":null}}"#, "asa.sign"),
        ]
        for (json, key) in cases {
            errors = []
            try open(json)
            let list = try row(key, JsonListRow.self)
            XCTAssertEqual(list.error, "The value has to be a list.")
            XCTAssertTrue(list.isSet && list.entries.isEmpty)
            list.addEntry()
            list.set(JsonListEntry(index: 0, text: "", error: nil), "PPSA00002")
            list.removeEntry(JsonListEntry(index: 0, text: "", error: nil))
            XCTAssertEqual(Set(errors), ["\"\(key)\" holds a single value in this file. Remove it first."])
            XCTAssertEqual(state.text, json)
            XCTAssertTrue(state.canEditRows)
            // The way that the message names.
            list.remove()
            try row(key, JsonListRow.self).add()
            try row(key, JsonListRow.self).addEntry()
            XCTAssertNil(try row(key, JsonListRow.self).error)
        }
        for value in ["\"launchActivity\"", "{}", "1"] {
            errors = []
            let json = "{\"gameIntent\":{\"permittedIntents\":\(value)}}"
            try open(json)
            let intents = try row("gameIntent.permittedIntents", JsonIntentsRow.self)
            XCTAssertEqual(intents.error, "The value has to be a list.")
            intents.addEntry()
            XCTAssertEqual(errors, ["\"gameIntent.permittedIntents\" holds a single value in this file. Remove it first."])
            XCTAssertEqual(state.text, json)
        }
    }

    func testAnswersAValueInThePlaceOfAGroupWithAClearMessage() throws {
        for value in ["\"en-US\"", "[]", "7"] {
            errors = []
            let json = "{\"localizedParameters\":\(value),\"ageLevel\":\(value)}"
            try open(json)
            let titles = try row("localizedParameters", JsonLanguagesRow.self)
            let ages = try row("ageLevel", JsonAgesRow.self)
            XCTAssertEqual([titles.error, ages.error], ["The value has to be a group of values.", "The value has to be a group of values."])
            titles.addLanguage(JsonRegions.language("en-US"))
            titles.setDefault(JsonRegions.language("en-US"))
            titles.addAll()
            ages.addCountry(JsonRegions.country("US"))
            ages.addAll()
            XCTAssertEqual(errors.count, 5)
            XCTAssertEqual(Set(errors), Set(["localizedParameters", "ageLevel"].map { "\"\($0)\" holds a single value in this file. Remove it first." }))
            XCTAssertEqual(state.text, json)
        }
        // A title that is no group has no row, and adding the language says why.
        errors = []
        try open(#"{"localizedParameters":{"defaultLanguage":"en-US","en-US":"Title"}}"#)
        try row("localizedParameters", JsonLanguagesRow.self).addLanguage(JsonRegions.language("en-US"))
        XCTAssertEqual(errors, ["\"localizedParameters.en-US\" holds a single value in this file. Remove it first."])
    }

    func testAddsAnEntryToAListThatIsMissing() throws {
        try open("{}")
        // Two buttons that are pressed at the same time: the value is gone, but its button was still there.
        try row("asa.sign", JsonListRow.self).addEntry()
        XCTAssertEqual(errors, [])
        XCTAssertEqual(try JsonNode.parse(state.text).toReadableText(), "{\n  \"asa\": {\n    \"sign\": [\n      \"\"\n    ]\n  }\n}")
        try open("{}")
        try row("asa.sign", JsonListRow.self).removeEntry(JsonListEntry(index: 0, text: "", error: nil))
        XCTAssertEqual(state.text, "{}")
    }

    // Things that fields of iOS do

    func testIgnoresTextsThatAreNoChange() throws {
        try open(real)
        let title = try text("titleId")
        title.set("PPSA01234")
        let ids = try row("addcont.serviceIdForSharing", JsonListRow.self)
        ids.set(ids.entries[0], ids.entries[0].text)
        let titles = try row("localizedParameters", JsonLanguagesRow.self)
        titles.set(titles.entries[0], titles.entries[0].text)
        let ages = try row("ageLevel", JsonAgesRow.self)
        ages.set(ages.entries[1], "17")
        try row("newKey", JsonRawRow.self).set("1.50e+3")
        XCTAssertFalse(state.canUndo)
        XCTAssertEqual(state.text, real)
        // Two letters can come before the page has the row with the first one.
        title.set("P")
        title.set("PP")
        title.set("PPSA01234")
        XCTAssertEqual(state.text, real)
        // A field reports its text once more when it goes away together with its value.
        title.remove()
        title.set("PPSA01234")
        titles.removeLanguage(titles.entries[0])
        titles.set(titles.entries[0], "Again")
        ages.removeCountry(ages.entries[1])
        ages.set(ages.entries[1], "17")
        let raw = try row("newKey", JsonRawRow.self)
        raw.remove()
        raw.set("5")
        XCTAssertFalse(try text("titleId").isSet)
        XCTAssertEqual(try row("localizedParameters", JsonLanguagesRow.self).entries.map(\.language.code), ["en-US"])
        XCTAssertEqual(try row("ageLevel", JsonAgesRow.self).entries.map(\.country.code), ["default"])
        XCTAssertEqual(state.groups.last?.count, 0)
        // The same letters in another form are a change.
        try text("deeplinkUri").add()
        try text("deeplinkUri").set("\u{E9}")
        try text("deeplinkUri").set("e\u{301}")
        XCTAssertTrue(try JsonFile.parse(state.text).root.text("deeplinkUri").isExactly("e\u{301}"))
    }

    func testKeepsChangesOfThePlainTextThatLookTheSame() throws {
        try open("{\"a\":\"\u{E9}\"}")
        form.typeText("{\"a\":\"e\u{301}\"}")
        XCTAssertTrue(state.isChanged)
        XCTAssertEqual(form.toBytes(), "{\"a\":\"e\u{301}\"}".utf8Bytes)
        form.undo()
        XCTAssertFalse(state.isChanged)
        XCTAssertEqual(form.toBytes(), "{\"a\":\"\u{E9}\"}".utf8Bytes)
        // Only one half of an emoji is different.
        let history = TextHistory()
        history.add("a\u{1F600}b", "a\u{1F601}b", nil)
        XCTAssertEqual(history.undo("a\u{1F601}b"), "a\u{1F600}b")
        XCTAssertEqual(history.redo("a\u{1F600}b"), "a\u{1F601}b")
    }

    func testRefusesNamesWithTooManyGroups() throws {
        try open("{}")
        XCTAssertEqual(form.addValue([String](repeating: "a", count: 20_000).joined(separator: "."), "1"), "Enter a name such as newKey or group.newKey.")
        XCTAssertNil(form.addValue([String](repeating: "a", count: 60).joined(separator: "."), "1"))
        form.read()
        XCTAssertNil(state.problem)
    }

    func testGoesAwayWithItsPage() throws {
        weak var gone: JsonForm?
        let rows: [JsonRow]
        do {
            let form = JsonForm(type: .param)
            form.create()
            gone = form
            rows = form.state.value.groups.flatMap(\.rows)
        }
        XCTAssertNil(gone)
        // The page can still have the rows for a moment.
        rows.forEach { $0.remove() }
    }

    func testTellsItsObserversAboutEveryChange() throws {
        var texts: [String] = []
        let observer = form.state.observe { texts.append($0.text) }
        defer { observer.close() }
        try open("{\"titleId\":\"PPSA00001\"}")
        try text("titleId").set("PPSA00002")
        form.close()
        XCTAssertEqual(texts, ["", "{\"titleId\":\"PPSA00001\"}", "{\"titleId\":\"PPSA00002\"}", ""])
        XCTAssertFalse(state.hasFile || state.canEditRows)
    }
}
