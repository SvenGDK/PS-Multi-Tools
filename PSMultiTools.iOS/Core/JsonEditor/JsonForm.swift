import Foundation

/// Everything that a page of the editor shows.
struct JsonFormState {
    let hasFile: Bool
    /// The plain text of the file.
    let text: String
    /// The rows with the values. While the text has a problem they show the last readable one, and nobody can change them.
    let groups: [JsonRowGroup]
    let issues: [JsonIssue]
    /// Why the text cannot be read.
    let problem: JsonProblem?
    /// True when the text has comments or a comma behind the last value, which are lost when it is saved.
    let hasExtras: Bool
    /// The name of the application and its id.
    let title: String
    /// Compares with the saved file.
    let isChanged: Bool
    let canUndo: Bool
    let canRedo: Bool
    /// Also true for values that are typed only in part.
    let hasUnsavedChanges: Bool

    init(hasFile: Bool = false, text: String = "", groups: [JsonRowGroup] = [], issues: [JsonIssue] = [], problem: JsonProblem? = nil, hasExtras: Bool = false,
         title: String = "", isChanged: Bool = false, canUndo: Bool = false, canRedo: Bool = false) {
        self.hasFile = hasFile
        self.text = text
        self.groups = groups
        self.issues = issues
        self.problem = problem
        self.hasExtras = hasExtras
        self.title = title
        self.isChanged = isChanged
        self.canUndo = canUndo
        self.canRedo = canRedo
        hasUnsavedChanges = isChanged || groups.contains { $0.rows.contains(where: \.isInvalid) }
    }

    var canEditRows: Bool { hasFile && problem == nil }
}

/// What has to be told before a file is saved.
enum JsonSaveCheck {
    /// Nothing is wrong.
    case ready

    /// The file cannot be saved now. `path` is the key of the row with the error, nil when the error is in the text.
    case refused(title: String, message: String, path: String?)

    /// The user has to agree first. `details` has one line for each value that looks wrong.
    case question(title: String, message: String, details: [String])
}

/// The editor for param.json and manifest.json: one row per value, or the plain text. The text is what gets saved.
/// A changed row replaces only its own part of the text, so everything the app does not know stays.
///
/// A page observes `state` and draws it. The rows have functions to change them. All functions belong on one thread and return at once.
final class JsonForm {
    /// What the user has typed into one row. The file can have it in another form, for example 256 instead of 0x100.
    private struct Draft {
        let row: String
        /// The length up to which the value is filled with blanks.
        let length: Int
        var texts: [String: String] = [:]
        var error: String?
    }

    private static let unknown = mark("Unknown")

    let type: JsonFileType
    let state = StateValue(JsonFormState())
    /// Gets the message when a change is not possible.
    private let onError: (String) -> Void
    private let history = TextHistory()
    private var file: JsonFile?
    private var hasFile = false
    private var text = ""
    private var problem: JsonProblem?
    private var savedText = ""
    private var savedData: [UInt8] = []
    private var isUnread = false
    private var draft: Draft?

    init(type: JsonFileType, onError: @escaping (String) -> Void = { _ in }) {
        self.type = type
        self.onError = onError
    }

    // Opening

    /// Shows the content of a file. Fails with a message when it is no text. A text with errors is shown, too, then the state has a problem and no rows with values.
    func open(_ data: [UInt8], _ name: String) throws {
        let text = try JsonFile.decode(data, name)
        show(text, text, data)
    }

    /// Starts a new file. It counts as changed only after the user edited it.
    func create(template: JsonTemplate? = nil) {
        let text = (template ?? type.templates[0]).createText()
        show(text, text, [])
    }

    /// Shows changes from an earlier run of the app again. `saved` is the content that the file had then, nil for a new file. A changed text with an error has
    /// no rows with values.
    func restore(_ changed: String, _ saved: [UInt8]?, _ name: String) throws {
        let before = try saved.map { try JsonFile.decode($0, name) }
        show(changed, before ?? "", saved ?? [], undoTo: before)
    }

    /// Forgets the file.
    func close() {
        start("", "", [])
        hasFile = false
        state.value = JsonFormState()
    }

    private func show(_ newText: String, _ newSavedText: String, _ newSavedData: [UInt8], undoTo before: String? = nil) {
        start(newText, newSavedText, newSavedData)
        if let before { history.add(before, newText, nil) }
        read()
    }

    private func start(_ newText: String, _ newSavedText: String, _ newSavedData: [UInt8]) {
        text = newText
        savedText = newSavedText
        savedData = newSavedData
        file = nil
        problem = nil
        draft = nil
        isUnread = false
        hasFile = true
        history.clear()
    }

    // Editing the text

    /// Takes over the text while the user types in it. Call ``read()`` when the user stops, about 300 ms after the last letter.
    func typeText(_ newText: String) {
        if !hasFile || newText.isExactly(text) { return }
        history.add(text, newText, TextHistory.typing)
        text = newText
        isUnread = true
        let last = state.value
        state.value = JsonFormState(
            hasFile: true, text: text, groups: last.groups, issues: last.issues, problem: last.problem, hasExtras: last.hasExtras, title: last.title,
            isChanged: !text.isExactly(savedText), canUndo: history.canUndo, canRedo: history.canRedo
        )
    }

    /// Reads the text again after it was typed.
    func read() {
        isUnread = false
        if !hasFile { return }
        let result = JsonFile.tryParse(text)
        problem = result.problem
        // While the user is typing the last valid state stays. A damaged file that was just opened has none.
        if let read = result.file {
            file = read
            draft = nil
        }
        refresh()
    }

    func undo() { take(history.undo(text)) }

    func redo() { take(history.redo(text)) }

    private func take(_ other: String?) {
        guard let other else { return }
        text = other
        read()
    }

    // Editing the values

    /// Adds a value that has no own row, for example of a newer firmware. Dots in the name separate groups. Returns an error text for the name, or nil.
    func addValue(_ name: String, _ value: String) -> String? {
        let path = name.trim().components(separatedBy: ".")
        if path.contains("") || path.count >= JsonReader.maxDepth { return t("Enter a name such as newKey or group.newKey.") }
        let node = (try? JsonNode.parse(value)) ?? JsonValue.of(value)
        change(nil) { try $0.put(path, node) }
        return nil
    }

    /// The group that shows a key, for example of a ``JsonIssue``.
    func groupOf(_ path: String) -> JsonRowGroup? { state.value.groups.first { $0.rows.contains { $0.keyName == path } } }

    /// The number of the group that shows a value, and its row. A value in a group that the app does not know is a part of the row for the whole group.
    func placeOf(_ keyName: String) -> (index: Int, row: JsonRow)? {
        func find(_ fits: (JsonRow) -> Bool) -> (index: Int, row: JsonRow)? {
            for (i, group) in state.value.groups.enumerated() { if let row = group.rows.first(where: fits) { return (i, row) } }
            return nil
        }
        return find { $0.keyName == keyName } ?? find { keyName.hasPrefix($0.keyName + ".") }
    }

    /// Changes the file for a row, whose text stays as it was typed. The other rows are read again. Without a row all of them are read again.
    func change(_ row: JsonRow?, _ edit: (JsonGroup) throws -> Void) {
        if isUnread { read() }
        guard let file, problem == nil else { return }
        if draft?.row != row?.id { draft = nil }
        do {
            try edit(file.root)
        } catch {
            onError(describe(error))
            // The tree may be changed in parts, the text is still complete.
            read()
            return
        }
        let changed = file.toText()
        history.add(text, changed, row?.id)
        text = changed
        refresh()
    }

    func startOf(_ row: JsonRow) -> JsonNode { type.key(row.keyName)?.createStart() ?? JsonValue.of("") }

    func setText(_ row: JsonTextRow, _ typed: String) {
        guard isNew(row, "", typed), startDraft(row, "", typed) else { return }
        let value: JsonValue
        switch row.type {
        case .number:
            guard let number = JsonRules.parseNumber(typed) else { return refuse(t("Enter a whole number.")) }
            value = JsonValue.of(number)
        case .firmware: value = JsonValue.of(JsonRules.toFirmware(typed) ?? typed.trim())
        // Some values are filled with blanks up to a fixed length. A new value keeps this length.
        default: value = JsonValue.of(Self.filled(typed, draft?.length ?? 0))
        }
        change(row) { try $0.put(row.path, value) }
    }

    func setRaw(_ row: JsonRawRow, _ typed: String) {
        guard isNew(row, "", typed), startDraft(row, "", typed) else { return }
        guard let value = try? JsonNode.parse(typed) else { return refuse(t("Enter a JSON value: \"text\", 12, true, [ ... ] or { ... }.")) }
        change(row) { try $0.put(row.path, value) }
    }

    func setEntry(_ row: JsonRow, _ entry: String, _ typed: String, _ edit: (JsonGroup) throws -> Void) {
        if isNew(row, entry, typed) && startDraft(row, entry, typed) { change(row, edit) }
    }

    func setAge(_ row: JsonAgesRow, _ entry: JsonAgeEntry, _ typed: String) {
        guard isNew(row, entry.country.code, typed), startDraft(row, entry.country.code, typed) else { return }
        // Other entries can still have a wrong text.
        let texts = draft?.texts ?? [:]
        draft?.error = row.entries.lazy.compactMap { JsonRules.age(texts[$0.country.code] ?? $0.text) }.first
        guard JsonRules.age(typed) == nil, let age = JsonRules.parseNumber(typed) else { return refresh() }
        change(row) { try $0.put(row.path + [entry.country.code], JsonValue.of(age)) }
    }

    /// With blanks at the end up to a length.
    static func filled(_ text: String, _ length: Int) -> String { text + String(repeating: " ", count: max(0, length - text.utf16.count)) }

    /// False for a text that the page shows already, and for a field whose value was removed. Fields report both when the user leaves them.
    private func isNew(_ row: JsonRow, _ entry: String, _ typed: String) -> Bool {
        if isUnread { read() }
        let now = state.value.groups.lazy.flatMap(\.rows).first { $0.id == row.id }
        guard let shown = now?.textOf(entry) else { return row.textOf(entry) == nil }
        return !shown.isExactly(typed)
    }

    /// Keeps what was typed into a row. False while the rows cannot be changed.
    private func startDraft(_ row: JsonRow, _ entry: String, _ typed: String) -> Bool {
        guard let file, problem == nil else { return false }
        if draft?.row != row.id {
            let value = file.root.text(row.path)
            draft = Draft(row: row.id, length: value.hasSuffix(" ") ? value.utf16.count : 0)
        }
        draft?.texts[entry] = typed
        draft?.error = nil
        return true
    }

    private func refuse(_ message: String) {
        draft?.error = message
        refresh()
    }

    // Saving

    /// Tells what speaks against saving. Texts with errors are not saved, values that look wrong need a confirmation.
    func checkBeforeSaving() -> JsonSaveCheck {
        if isUnread { read() }
        let state = state.value
        if let problem = state.problem {
            return .refused(title: t("The text has an error"), message: t("{0} The console would not be able to read the file.", problem), path: nil)
        }
        if let row = state.groups.lazy.flatMap(\.rows).first(where: \.isInvalid) {
            return .refused(title: t("A value is not complete"), message: t("Correct \"{0}\" first.", row.label), path: row.keyName)
        }
        if state.issues.isEmpty { return .ready }
        return .question(title: t("Save with warnings"), message: t("These values look wrong. The console may ignore the file."), details: state.issues.map(\.text))
    }

    /// The bytes to save. Comments are no valid JSON, so they are left out and also disappear from the page.
    func toBytes() -> [UInt8] {
        if isUnread { read() }
        if let file, file.hasExtras, problem == nil {
            let clean = file.toText()
            history.add(text, clean, nil)
            text = clean
            read()
        }
        return text.utf8Bytes
    }

    /// Call it with the result of ``toBytes()`` after the file was written.
    func markSaved(_ data: [UInt8]) {
        savedData = data
        savedText = data.text()
        refresh()
    }

    /// False when another program changed the file since it was opened or saved here, or created it where a new one belongs. `present` is its content now.
    func isUntouched(_ present: [UInt8]) -> Bool { present == savedData }

    /// The line below the title. `place` is where the file is stored, nil for a new one.
    func placeText(_ place: String?, isReadOnly: Bool = false) -> String {
        let notes = [isReadOnly ? t("read-only") : nil, place != nil && state.value.isChanged ? t("changed") : nil]
        return notes.reduce(place ?? t("New {0}, not saved yet", type.fileName)) { $1 == nil ? $0 : $0 + " (" + $1! + ")" }
    }

    // Showing

    private func refresh() {
        // Nothing was readable yet, so all rows are empty.
        let root = file?.root ?? JsonGroup()
        var known: [String: JsonRow] = [:]
        for group in state.value.groups { for row in group.rows { known[row.id] = row } }
        func reuse(_ row: JsonRow) -> JsonRow {
            if let old = known[row.id], old == row { return old }
            return row
        }
        var groups = type.groups.map { JsonRowGroup(name: $0.name, rows: $0.keys.map { reuse(rowOf($0, root)) }, isOthers: false) }
        groups.append(JsonRowGroup(name: t("Other values"), rows: type.findUnknown(root).map { reuse(rawRowOf($0, root)) }, isOthers: true))
        state.value = JsonFormState(
            hasFile: true, text: text, groups: groups, issues: file == nil || problem != nil ? [] : type.check(root), problem: problem, hasExtras: file?.hasExtras == true,
            title: titleOf(root), isChanged: !text.isExactly(savedText), canUndo: history.canUndo, canRedo: history.canRedo
        )
    }

    private func titleOf(_ root: JsonGroup) -> String {
        let titles = "localizedParameters"
        let title = type === JsonFileType.param ? root.text(titles, root.text(titles, JsonRegions.defaultLanguage), JsonRegions.titleName) : root.text("applicationName")
        return [title.trim(), root.text("titleId").trim()].filter { !$0.isEmpty }.joined(separator: "  ")
    }

    private func typedIn(_ path: [String]) -> Draft? { draft?.row == JsonRow.idOf(path) ? draft : nil }

    private func rawRowOf(_ path: [String], _ root: JsonGroup) -> JsonRow {
        let typed = typedIn(path)
        let info = JsonRowInfo(path: path, label: path.joined(separator: "."), help: nil, isSet: true, error: typed?.error, isInvalid: typed?.error != nil)
        return JsonRawRow(self, info, typed?.texts[""] ?? root.find(path)?.toReadableText() ?? "")
    }

    private func rowOf(_ key: JsonKey, _ root: JsonGroup) -> JsonRow {
        let value = root.find(key.parts)
        let typed = typedIn(key.parts)
        // These rows show the problems next to their entries.
        let hasOwnErrors = (key.type == .list && value is JsonList) || (key.type == .ages && value is JsonGroup)
        let error = value == nil || hasOwnErrors ? nil : typed?.error ?? key.problemOf(value)
        let info = JsonRowInfo(path: key.parts, label: key.label, help: key.help, isSet: value != nil, error: error, isInvalid: value != nil && typed?.error != nil)
        let texts = typed?.texts ?? [:]
        switch key.type {
        case .text, .number, .firmware: return JsonTextRow(self, info, key.type, texts[""] ?? (value?.asText ?? "").trimEnd(), meaningOf(key, value))
        case .choice:
            guard let value else { return JsonChoiceRow(self, info, key.choices, nil) }
            if let selected = key.choiceOf(value) { return JsonChoiceRow(self, info, key.choices, selected) }
            let own = JsonChoice(json: (value as? JsonValue)?.json ?? "", name: Self.unknown)
            return JsonChoiceRow(self, info, key.choices + [own], own)
        case .switch: return JsonSwitchRow(self, info, (value as? JsonValue)?.isOn == true)
        case .list:
            let items = (value as? JsonList)?.items ?? []
            return JsonListRow(self, info, key, items.enumerated().map { i, item in
                let text = texts[String(i)] ?? item.asText.trim()
                return JsonListEntry(index: i, text: text, error: text.isBlank ? nil : key.problemOf(text.trim()))
            })
        case .intents:
            let items = (value as? JsonList)?.items ?? []
            return JsonIntentsRow(self, info, key, items.enumerated().map { i, item in
                let kind = (item as? JsonGroup)?[JsonIntentsRow.name] as? JsonValue
                if let selected = key.choiceOf(kind) { return JsonIntentEntry(index: i, choices: key.choices, selected: selected) }
                let own = JsonChoice(json: kind?.json ?? "\"\"", name: kind?.asText ?? "")
                return JsonIntentEntry(index: i, choices: key.choices + [own], selected: own)
            })
        case .languages: return languagesRowOf(info, value as? JsonGroup ?? JsonGroup(), texts)
        case .ages: return agesRowOf(info, value as? JsonGroup ?? JsonGroup(), texts)
        }
    }

    private func languagesRowOf(_ info: JsonRowInfo, _ titles: JsonGroup, _ texts: [String: String]) -> JsonRow {
        let entries = titles.entries.compactMap { code, entry in
            (entry as? JsonGroup).map { JsonTitleEntry(language: JsonRegions.language(code), text: texts[code] ?? $0.text(JsonRegions.titleName)) }
        }
        let used = entries.map(\.language)
        let wanted = titles.text(JsonRegions.defaultLanguage)
        let languages = wanted.isEmpty || used.contains { $0.code == wanted } ? used : used + [JsonRegions.language(wanted)]
        return JsonLanguagesRow(self, info, entries, languages, languages.first { $0.code == wanted }, Self.sorted(JsonRegions.languages.filter { !used.contains($0) }))
    }

    private func agesRowOf(_ info: JsonRowInfo, _ ages: JsonGroup, _ texts: [String: String]) -> JsonRow {
        let used = ages.names.map(JsonRegions.country)
        // The value for all other countries comes first, because most files have only this one.
        let entries = (used.filter { $0 == JsonRegions.otherCountries } + Self.sorted(used.filter { $0 != JsonRegions.otherCountries })).map { country in
            let text = texts[country.code] ?? ages.text(country.code)
            return JsonAgeEntry(country: country, text: text, error: JsonRules.age(text))
        }
        return JsonAgesRow(self, info, entries, Self.sorted(([JsonRegions.otherCountries] + JsonRegions.countries).filter { !used.contains($0) }))
    }

    private static func sorted(_ regions: [JsonRegion]) -> [JsonRegion] {
        let names = regions.map(\.name)
        return regions.indices.sorted { a, b in
            let order = Texts.compare(names[a], names[b])
            return order == .orderedSame ? a < b : order == .orderedAscending
        }.map { regions[$0] }
    }

    private func meaningOf(_ key: JsonKey, _ value: JsonNode?) -> String {
        if key.type == .firmware {
            let version = JsonRules.firmwareText(value?.asText ?? "")
            return version.isEmpty ? "" : t("Firmware {0}", version)
        }
        let number = (value as? JsonValue)?.asNumber ?? 0
        if key.path.hasPrefix("attribute") && number > 9 { return "0x" + hex(number) }
        return key.path.hasPrefix("kernel.") && number > 1023 ? ByteSize.format(number) : ""
    }
}
