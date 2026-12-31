import XCTest
@testable import Core

/// Does the same steps as in the desktop program and compares everything that the page shows.
final class JsonFormReplayTests: XCTestCase {
    private var messages: [String] = []

    func testShowsAndChangesTheSameRowsAsTheDesktopProgram() throws {
        var differences: [String] = []
        let cases = try Expected.read("json/form.json").items
        XCTAssertEqual(cases.count, 4)
        for item in cases {
            let form = JsonForm(type: item.textAt("type") == "param.json" ? .param : .manifest) { self.messages.append($0) }
            let name = try XCTUnwrap(item.textAt("name"))
            try form.open(XCTUnwrap(item.textAt("text")).utf8Bytes, "file.json")
            var before = linesOf(form)
            let steps = try item.at("steps").items
            XCTAssertEqual(before, try steps[0].at("lines").strings, name)
            for step in steps.dropFirst() {
                let action = try XCTUnwrap(step.textAt("action"))
                messages = []
                try play(form, action)
                let now = linesOf(form)
                let expected = try step.at("lines").strings
                let fresh = now.filter { !before.contains($0) }.distinct()
                if expected != fresh {
                    let missing = expected.filter { !fresh.contains($0) }, added = fresh.filter { !expected.contains($0) }
                    differences.append("\(name), \(action):\n  expected \(missing)\n  but was  \(added)")
                }
                let gone = Set(before).subtracting(now).count
                if try step.at("gone").int != gone { differences.append("\(name), \(action): \(try step.at("gone").int) lines gone expected, but was \(gone)") }
                if try step.at("messages").strings != messages { differences.append("\(name), \(action): \(try step.at("messages").strings) expected, but was \(messages)") }
                before = now
            }
        }
        XCTAssertEqual(differences.joined(separator: "\n"), "")
    }

    private func play(_ form: JsonForm, _ action: String) throws {
        let rest = action.substringAfter(" ", "")
        let key = rest.substringBefore(" ")
        let value = rest.substringAfter(" ", "")
        let rows = form.state.value.groups.flatMap(\.rows)
        let row = rows.first { $0.keyName == key }
        let index = Int(value.substringBefore(" ")) ?? 0
        let text = value.substringAfter(" ", "")
        let titles = rows.lazy.compactMap { $0 as? JsonLanguagesRow }.first
        let ages = rows.lazy.compactMap { $0 as? JsonAgesRow }.first
        switch action.substringBefore(" ") {
        case "text": try XCTUnwrap(row as? JsonTextRow).set(value)
        case "raw": try XCTUnwrap(row as? JsonRawRow).set(value)
        case "choose":
            let row = try XCTUnwrap(row as? JsonChoiceRow)
            row.choose(try XCTUnwrap(row.choices.first { $0.json == value }))
        case "switch": try XCTUnwrap(row as? JsonSwitchRow).set(value == "on")
        case "add": try XCTUnwrap(row).add()
        case "remove": try XCTUnwrap(row).remove()
        case "entry":
            let row = try XCTUnwrap(row as? JsonListRow)
            row.set(row.entries[index], text)
        case "addEntry": if let row = row as? JsonListRow { row.addEntry() } else { try XCTUnwrap(row as? JsonIntentsRow).addEntry() }
        case "removeEntry":
            switch row {
            case let row as JsonListRow: row.removeEntry(row.entries[index])
            case let row as JsonIntentsRow: row.removeEntry(row.entries[index])
            default: XCTFail(action)
            }
        case "intent":
            let row = try XCTUnwrap(row as? JsonIntentsRow)
            row.choose(row.entries[index], try XCTUnwrap(row.entries[index].choices.first { $0.json == text }))
        case "title": titles?.set(try XCTUnwrap(titles?.entries.first { $0.language.code == key }), value)
        case "default": titles?.setDefault(try XCTUnwrap(titles?.languages.first { $0.code == key }))
        case "language": titles?.addLanguage(try XCTUnwrap(titles?.free.first { $0.code == key }))
        case "allLanguages": titles?.addAll()
        case "renameAll":
            let titles = try XCTUnwrap(titles)
            messages.append("One title for all languages|\(titles.setAllText)|\(titles.mainTitle)")
            if !rest.isEmpty { titles.setAll(rest) }
        case "removeLanguage": titles?.removeLanguage(try XCTUnwrap(titles?.entries.first { $0.language.code == key }))
        case "country": ages?.addCountry(try XCTUnwrap(ages?.free.first { $0.code == key }))
        case "age": ages?.set(try XCTUnwrap(ages?.entries.first { $0.country.code == key }), value)
        case "ageAll":
            let ages = try XCTUnwrap(ages)
            messages.append("One age for all countries|\(ages.setAllText)|\(ages.defaultAge)")
            if let error = ages.setAll(rest) { messages.append(error) }
        case "allCountries": ages?.addAll()
        case "removeCountry": ages?.removeCountry(try XCTUnwrap(ages?.entries.first { $0.country.code == key }))
        case "value": _ = form.addValue(rest.substringBefore("|"), rest.substringAfter("|"))
        case "type":
            form.typeText(rest)
            form.read()
        default: XCTFail("Unknown action \(action)")
        }
    }

    private func shown(_ value: Bool) -> String { value ? "True" : "False" }

    private func linesOf(_ form: JsonForm) -> [String] {
        let state = form.state.value
        let place = "\(state.problem.map { String($0.line) } ?? ""):\(state.problem.map { String($0.column) } ?? "")"
        var lines = ["text \(state.text)", "state \(state.title)|\(shown(state.isChanged))|\(shown(state.hasExtras))|\(shown(state.hasUnsavedChanges))|\(place)"]
        for group in state.groups {
            lines.append("group \(group.name) \(group.count)")
            for row in group.rows {
                let value = row.isSet ? "\(valueOf(row))|\(row.error ?? "")|\(shown(row.isInvalid))" : "-"
                lines.append("\(group.name): \(row.keyName)|\(row.label)|\(value)")
            }
        }
        for issue in state.issues { lines.append("issue \(issue.path)|\(issue.text)") }
        return lines
    }

    private func valueOf(_ row: JsonRow) -> String {
        switch row {
        case let row as JsonTextRow: return "\(row.text)|\(row.meaning)"
        case let row as JsonChoiceRow: return "\(row.selected?.label ?? "")|\(row.selected?.text ?? "")"
        case let row as JsonSwitchRow: return shown(row.isOn)
        case let row as JsonListRow: return row.entries.map { "[\($0.text)] \($0.error ?? "")" }.joined(separator: ", ")
        case let row as JsonIntentsRow: return row.entries.map { "\($0.selected.label) \(shown($0.choices.contains($0.selected)))" }.joined(separator: ", ")
        case let row as JsonLanguagesRow:
            let entries = row.entries.map { "\($0.language.name) [\($0.text)]" }.joined(separator: ", ")
            return "\(row.default?.description ?? "")|\(entries)|\(row.languages.count)|\(row.free.count)|\(row.free.first?.name ?? "")"
        case let row as JsonAgesRow:
            let entries = row.entries.map { "\($0.country.name) [\($0.text)] \($0.error ?? "")" }.joined(separator: ", ")
            return "\(entries)|\(row.free.count)|\(row.free.first?.name ?? "")"
        case let row as JsonRawRow: return row.text
        default: return "?"
        }
    }
}
