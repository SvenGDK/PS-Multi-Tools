import Foundation

/// What all rows of the form have in common.
struct JsonRowInfo: Hashable {
    /// Leads to the value, for example "pubtools", "toolVersion".
    let path: [String]
    let label: String
    let help: String?
    /// False when the file does not have the value.
    let isSet: Bool
    /// What is wrong with the value.
    let error: String?
    /// True while the typed text cannot be taken over, for example letters in a number. The file keeps the last good value until then.
    let isInvalid: Bool
}

/// One value of the file with everything that a page shows of it. Each kind of value has an own class.
/// A row does not change. After every change the form has new rows, and those that look the same are still the same objects.
class JsonRow: Hashable {
    let info: JsonRowInfo
    /// The names of the path with dots, as the console documents them.
    let keyName: String
    /// A name can have dots itself, so rows are told apart by this.
    let id: String
    fileprivate weak var form: JsonForm?

    fileprivate init(_ form: JsonForm, _ info: JsonRowInfo) {
        self.form = form
        self.info = info
        keyName = info.path.joined(separator: ".")
        id = Self.idOf(info.path)
    }

    static func idOf(_ path: [String]) -> String { path.joined(separator: "\n") }

    final var path: [String] { info.path }

    final var label: String { info.label }

    /// False for unknown values, whose name is the key itself.
    final var hasOwnLabel: Bool { label != keyName }

    final var help: String? { info.help }

    final var isSet: Bool { info.isSet }

    final var error: String? { info.error }

    final var isInvalid: Bool { info.isInvalid }

    /// Number of values, shown next to the name of the group.
    var count: Int { isSet ? 1 : 0 }

    /// Adds the value with something to start with.
    final func add() {
        guard let form else { return }
        form.change(nil) { try $0.put(path, form.startOf(self)) }
    }

    /// Removes the value from the file.
    final func remove() { form?.change(nil) { $0.take(path) } }

    /// The text of the field for an entry, or of the only field for "". Nil when there is no such field.
    func textOf(_ entry: String) -> String? { nil }

    /// True when everything that is shown besides `info` is the same.
    fileprivate func hasSameContent(_ other: JsonRow) -> Bool { true }

    static func == (a: JsonRow, b: JsonRow) -> Bool { a === b || type(of: a) == type(of: b) && a.form === b.form && a.info == b.info && a.hasSameContent(b) }

    final func hash(into hasher: inout Hasher) { hasher.combine(info) }
}

/// A text, number or firmware version.
final class JsonTextRow: JsonRow {
    let type: JsonKeyType
    let text: String
    /// The value in another form, "" when there is none: firmware as 04.51, attributes hexadecimal, memory in MB.
    let meaning: String

    init(_ form: JsonForm, _ info: JsonRowInfo, _ type: JsonKeyType, _ text: String, _ meaning: String) {
        self.type = type
        self.text = text
        self.meaning = meaning
        super.init(form, info)
    }

    /// Takes over what the user types. Numbers can be hexadecimal with 0x, firmware can be written as 4.51.
    func set(_ text: String) { form?.setText(self, text) }

    override func textOf(_ entry: String) -> String? { isSet ? text : nil }

    fileprivate override func hasSameContent(_ other: JsonRow) -> Bool {
        guard let other = other as? JsonTextRow else { return false }
        return other.text.isExactly(text) && other.meaning == meaning
    }
}

/// One of several known values.
final class JsonChoiceRow: JsonRow {
    /// A value that is not known is the last one.
    let choices: [JsonChoice]
    let selected: JsonChoice?

    init(_ form: JsonForm, _ info: JsonRowInfo, _ choices: [JsonChoice], _ selected: JsonChoice?) {
        self.choices = choices
        self.selected = selected
        super.init(form, info)
    }

    func choose(_ choice: JsonChoice) {
        if choice != selected { form?.change(self) { try $0.put(path, JsonNode.parse(choice.json)) } }
    }

    fileprivate override func hasSameContent(_ other: JsonRow) -> Bool {
        guard let other = other as? JsonChoiceRow else { return false }
        return other.choices == choices && other.selected == selected
    }
}

/// true or false.
final class JsonSwitchRow: JsonRow {
    let isOn: Bool

    init(_ form: JsonForm, _ info: JsonRowInfo, _ isOn: Bool) {
        self.isOn = isOn
        super.init(form, info)
    }

    func set(_ isOn: Bool) { form?.change(self) { try $0.put(path, JsonValue.of(isOn)) } }

    fileprivate override func hasSameContent(_ other: JsonRow) -> Bool { (other as? JsonSwitchRow)?.isOn == isOn }
}

/// One text of a list.
struct JsonListEntry: Hashable {
    let index: Int
    let text: String
    let error: String?
}

/// A list of texts.
final class JsonListRow: JsonRow {
    let entries: [JsonListEntry]
    private let key: JsonKey

    init(_ form: JsonForm, _ info: JsonRowInfo, _ key: JsonKey, _ entries: [JsonListEntry]) {
        self.key = key
        self.entries = entries
        super.init(form, info)
    }

    func set(_ entry: JsonListEntry, _ text: String) {
        form?.setEntry(self, String(entry.index), text) { try $0.change(path, entry.index) { _ in JsonValue.of(JsonForm.filled(text.trim(), key.entryLength)) } }
    }

    func addEntry() { form?.change(nil) { try $0.add(path, JsonValue.of(JsonForm.filled("", key.entryLength))) } }

    /// Lists with a fixed number of places keep the place, only its text is removed.
    func removeEntry(_ entry: JsonListEntry) {
        if key.entryLength > 0 { set(entry, "") } else { form?.change(nil) { try $0.change(path, entry.index) { _ in nil } } }
    }

    override func textOf(_ entry: String) -> String? { Int(entry).flatMap { entries.at($0) }?.text }

    fileprivate override func hasSameContent(_ other: JsonRow) -> Bool {
        guard let other = other as? JsonListRow else { return false }
        return other.entries == entries && zip(other.entries, entries).allSatisfy { $0.text.isExactly($1.text) }
    }
}

/// One allowed activity.
struct JsonIntentEntry: Hashable {
    let index: Int
    let choices: [JsonChoice]
    let selected: JsonChoice
}

/// The list gameIntent.permittedIntents.
final class JsonIntentsRow: JsonRow {
    static let name = "intentType"

    let entries: [JsonIntentEntry]
    private let key: JsonKey

    init(_ form: JsonForm, _ info: JsonRowInfo, _ key: JsonKey, _ entries: [JsonIntentEntry]) {
        self.key = key
        self.entries = entries
        super.init(form, info)
    }

    func choose(_ entry: JsonIntentEntry, _ choice: JsonChoice) {
        if choice != entry.selected { form?.change(self) { try $0.change(path, entry.index) { try intentOf(choice, $0 as? JsonGroup ?? JsonGroup()) } } }
    }

    func addEntry() { form?.change(nil) { try $0.add(path, intentOf(key.choices[0], JsonGroup())) } }

    func removeEntry(_ entry: JsonIntentEntry) { form?.change(nil) { try $0.change(path, entry.index) { _ in nil } } }

    private func intentOf(_ choice: JsonChoice, _ group: JsonGroup) throws -> JsonGroup {
        group[Self.name] = try JsonNode.parse(choice.json)
        return group
    }

    fileprivate override func hasSameContent(_ other: JsonRow) -> Bool { (other as? JsonIntentsRow)?.entries == entries }
}

/// The title in one language.
struct JsonTitleEntry: Hashable {
    let language: JsonRegion
    let text: String
}

/// localizedParameters: the default language and a title per language.
final class JsonLanguagesRow: JsonRow {
    let entries: [JsonTitleEntry]
    /// The languages of the file, for the choice of the default language.
    let languages: [JsonRegion]
    let `default`: JsonRegion?
    /// The languages that can be added.
    let free: [JsonRegion]

    init(_ form: JsonForm, _ info: JsonRowInfo, _ entries: [JsonTitleEntry], _ languages: [JsonRegion], _ default: JsonRegion?, _ free: [JsonRegion]) {
        self.entries = entries
        self.languages = languages
        self.default = `default`
        self.free = free
        super.init(form, info)
    }

    override var count: Int { isSet ? entries.count : 0 }

    /// The title of the default language.
    var mainTitle: String { (entries.first { $0.language.code == self.default?.code } ?? entries.first)?.text ?? t("Title") }

    /// Text for the question before ``setAll(_:)``.
    var setAllText: String {
        t(entries.count, "The title will be set for {0} language of the file.", "The title will be set for all {0} languages of the file.", entries.count)
    }

    func setDefault(_ language: JsonRegion) {
        if language != self.default { form?.change(self) { try $0.put(path + [JsonRegions.defaultLanguage], JsonValue.of(language.code)) } }
    }

    func set(_ entry: JsonTitleEntry, _ text: String) { form?.setEntry(self, entry.language.code, text) { try put($0, entry.language, text) } }

    /// Adds a language with the title of the default language.
    func addLanguage(_ language: JsonRegion) { form?.change(nil) { try put($0, language, mainTitle) } }

    func addAll() {
        let title = mainTitle
        form?.change(nil) { root in try free.forEach { try put(root, $0, title) } }
    }

    /// Sets one title in all languages of the file.
    func setAll(_ title: String) { form?.change(nil) { root in try entries.forEach { try put(root, $0.language, title) } } }

    func removeLanguage(_ entry: JsonTitleEntry) { form?.change(nil) { $0.take(path + [entry.language.code]) } }

    private func put(_ root: JsonGroup, _ language: JsonRegion, _ title: String) throws { try root.put(path + [language.code, JsonRegions.titleName], JsonValue.of(title)) }

    override func textOf(_ entry: String) -> String? { entries.first { $0.language.code == entry }?.text }

    fileprivate override func hasSameContent(_ other: JsonRow) -> Bool {
        guard let other = other as? JsonLanguagesRow else { return false }
        return other.entries == entries && other.default == self.default && zip(other.entries, entries).allSatisfy { $0.text.isExactly($1.text) }
    }
}

/// The age limit of one country, or of all countries without an own one.
struct JsonAgeEntry: Hashable {
    let country: JsonRegion
    let text: String
    let error: String?
}

/// ageLevel: an age per country and one for all others.
final class JsonAgesRow: JsonRow {
    let entries: [JsonAgeEntry]
    /// The countries that can be added.
    let free: [JsonRegion]

    init(_ form: JsonForm, _ info: JsonRowInfo, _ entries: [JsonAgeEntry], _ free: [JsonRegion]) {
        self.entries = entries
        self.free = free
        super.init(form, info)
    }

    override var count: Int { isSet ? entries.count : 0 }

    var defaultAge: Int { entries.first { $0.country.code == JsonRegions.defaultAge }.flatMap { JsonRules.parseNumber($0.text) } ?? 0 }

    /// Text for the question before ``setAll(_:)``.
    var setAllText: String { t(entries.count, "The age will be set for {0} entry.", "The age will be set for all {0} entries.", entries.count) }

    func set(_ entry: JsonAgeEntry, _ text: String) { form?.setAge(self, entry, text) }

    /// Adds a country with the age of all other countries.
    func addCountry(_ country: JsonRegion) { form?.change(nil) { try $0.put(path + [country.code], JsonValue.of(defaultAge)) } }

    func addAll() { form?.change(nil) { root in try free.forEach { try root.put(path + [$0.code], JsonValue.of(defaultAge)) } } }

    /// Sets one age for all entries. Returns an error text when it is no age, otherwise nil.
    func setAll(_ text: String) -> String? {
        if let error = JsonRules.age(text) { return error }
        guard let age = JsonRules.parseNumber(text) else { return nil }
        form?.change(nil) { root in try entries.forEach { try root.put(path + [$0.country.code], JsonValue.of(age)) } }
        return nil
    }

    func removeCountry(_ entry: JsonAgeEntry) { form?.change(nil) { $0.take(path + [entry.country.code]) } }

    override func textOf(_ entry: String) -> String? { entries.first { $0.country.code == entry }?.text }

    fileprivate override func hasSameContent(_ other: JsonRow) -> Bool { (other as? JsonAgesRow)?.entries == entries }
}

/// A value the app does not know, edited as JSON text.
final class JsonRawRow: JsonRow {
    let text: String

    init(_ form: JsonForm, _ info: JsonRowInfo, _ text: String) {
        self.text = text
        super.init(form, info)
    }

    func set(_ text: String) { form?.setRaw(self, text) }

    override func textOf(_ entry: String) -> String? { isSet ? text : nil }

    fileprivate override func hasSameContent(_ other: JsonRow) -> Bool { (other as? JsonRawRow)?.text.isExactly(text) == true }
}

/// Rows that belong together.
struct JsonRowGroup {
    let name: String
    let rows: [JsonRow]
    /// True for the values that have no own editor.
    let isOthers: Bool
    /// Number of values that are set.
    let count: Int

    init(name: String, rows: [JsonRow], isOthers: Bool) {
        self.name = name
        self.rows = rows
        self.isOthers = isOthers
        count = rows.reduce(0) { $0 + $1.count }
    }
}

private extension JsonGroup {
    /// The list at a path, nil when the file does not have it. Fails with a clear message when something else is in this place.
    private func listAt(_ path: [String]) throws -> JsonList? {
        guard let node = find(path) else { return nil }
        guard let list = node as? JsonList else { throw Self.holdsSingleValue(path) }
        return list
    }

    /// Adds an entry to a list.
    func add(_ path: [String], _ entry: JsonNode) throws {
        if let list = try listAt(path) { list.items.append(entry) } else { try put(path, JsonList([entry])) }
    }

    /// Gives an entry of a list another value, or removes it for nil. The file can be shorter than the page when a button was pressed twice.
    func change(_ path: [String], _ index: Int, _ value: (JsonNode) throws -> JsonNode?) throws {
        guard let list = try listAt(path), let old = list.items.at(index) else { return }
        if let new = try value(old) { list.items[index] = new } else { list.items.remove(at: index) }
    }
}
