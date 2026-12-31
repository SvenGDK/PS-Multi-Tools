import Foundation

/// Everything that a page of the editor shows.
struct SfoFormState {
    var hasFile = false
    var console = ConsoleId.ps4
    /// The cards of the form for the console.
    var groups: [SfoRowGroup] = []
    /// The titles in other languages.
    var languages: [SfoTextRow] = []
    /// The languages that can be added.
    var missingLanguages: [SfoLanguage] = []
    /// All parameters of the file.
    var table: [SfoTableRow] = []
    /// Open for a parameter of the table or for a new one.
    var editor: SfoEntryEditor?
    var isChanged = false
    var canUndo = false
    var canRedo = false
}

/// Why a file is not saved.
struct SfoSaveProblem {
    let title: String
    let message: String
    /// The first parameter with an error.
    let key: String?
    /// True when the open editor of the table shows the reason.
    let isInEditor: Bool
}

/// Creates and edits PARAM.SFO files of PS3, PS4, PSP and PS Vita: a form with the known values and a table with everything.
///
/// A page observes `state` and draws it. The rows have functions to change them. All functions belong on one thread and return at once.
final class SfoForm {
    /// What the user has typed. The file can have it in another form, for example 256 instead of 0x100, or not at all when it is wrong.
    private struct Draft {
        let text: String
        let error: String?
    }

    private struct Step {
        let file: SfoFile
        let owner: String?
    }

    private static let mostSteps = 300
    private static let places = ["PS3_GAME", "PSP_GAME", "sce_sys"]

    let state = StateValue(SfoFormState())

    /// The file with all changes. Use the functions of this class to change it.
    private(set) var file = SfoFile()
    private var drafts: [String: Draft] = [:]
    private var done: [Step] = []
    private var undone: [Step] = []
    private var hasFile = false
    private var console = ConsoleId.ps4
    private var editor: SfoEntryEditor?

    /// The content that was opened or saved. A new file was never saved.
    private var savedData: [UInt8]?

    /// Name for a new file. The consoles write it in different ways.
    var fileName: String { console == .ps4 || console == .vita ? "param.sfo" : "PARAM.SFO" }

    // Opening

    /// The PARAM.SFO of a folder with a game.
    static func findIn(_ folder: StorageFolder) throws -> StorageFile {
        for place in places { if let file = try (folder.find(place) as? StorageFolder)?.find("PARAM.SFO") as? StorageFile { return file } }
        if let file = try folder.find("PARAM.SFO") as? StorageFile { return file }
        throw UserException(t("{0} contains no PARAM.SFO.", folder.name))
    }

    /// Shows a file.
    func open(_ sfo: SfoFile) { show(sfo, sfo.toBytes()) }

    /// Starts a new file with the values of a preset, or with a copy of the ones in a package. It counts as changed until it is saved.
    func create(_ sfo: SfoFile) { show(sfo.copy(), nil) }

    /// Shows a file with changes that were not saved. `saved` is its content without them, nil for a new file.
    func restore(_ sfo: SfoFile, _ saved: [UInt8]?) { show(sfo, saved) }

    /// Forgets the file.
    func close() {
        start(SfoFile(), nil)
        hasFile = false
        state.value = SfoFormState(console: console)
    }

    private func show(_ sfo: SfoFile, _ data: [UInt8]?) {
        start(sfo, data)
        refresh(isNew: true)
    }

    private func start(_ sfo: SfoFile, _ data: [UInt8]?) {
        file = sfo
        savedData = data
        hasFile = true
        console = sfo.console ?? console
        editor = nil
        drafts = [:]
        done = []
        undone = []
    }

    /// Chooses whose parameters the form shows. It is found out from the file, but unusual files need help.
    func showConsole(_ console: ConsoleId) {
        self.console = console
        if hasFile { refresh() } else { state.value = SfoFormState(console: console) }
    }

    // Editing the form

    func setText(_ row: SfoRow, _ text: String) {
        if !isNew(row, text) { return }
        let info = row.info
        let isAdded = file.find(info.key) == nil
        // New parameters get the size and type that the consoles expect.
        change(info.key, text) { try $0.set(info.key, Self.withLineFeeds(text), maxLength: isAdded ? info.maxLength : nil, type: isAdded ? info.type : nil) }
    }

    func setNumber(_ row: SfoRow, _ text: String) {
        if isNew(row, text) { setNumber(row.key, text, Self.parseNumber(text), t("Enter a number, for example 256 or 0x100.")) }
    }

    func setVersion(_ row: SfoRow, _ text: String) {
        if isNew(row, text) { setNumber(row.key, text, SfoKeys.parseVersion(text), t("Enter a version such as 5.05 or its hexadecimal form 05050000.")) }
    }

    func setFlags(_ row: SfoRow, _ text: String) {
        if isNew(row, text) { setNumber(row.key, text, Self.parseNumber(text), t("Enter a number such as 0x20.")) }
    }

    private func setNumber(_ key: String, _ text: String, _ number: Int?, _ message: String) {
        if let number { change(key, text) { try $0.set(key, number) } } else { refuse(key, text, message) }
    }

    func setFlag(_ info: SfoKeyInfo, _ flag: SfoFlag, _ isOn: Bool) {
        let value = file.number(info.key) ?? 0
        change(info.key, nil, isTyping: false) { try $0.set(info.key, isOn ? value | flag.mask | flag.needs : value & ~flag.mask) }
    }

    func choose(_ info: SfoKeyInfo, _ value: String) {
        let isAdded = file.find(info.key) == nil
        change(info.key, nil, isTyping: false) {
            if info.type != .number { return try $0.set(info.key, value, maxLength: isAdded ? info.maxLength : nil) }
            if let number = Int(value) { try $0.set(info.key, number) }
        }
    }

    func remove(_ key: String) {
        if file.find(key) == nil { return }
        note(nil)
        if editor?.oldKey == key { editor = nil }
        drafts[key] = nil
        file.remove(key)
        refresh()
    }

    /// Adds a title with the text of the main one, as much of it as fits.
    func addLanguage(_ language: SfoLanguage) {
        guard hasFile, file.find(language.key) == nil, let info = SfoKeys.find(language.key, console) else { return }
        var title = file.text(language.key.hasPrefix("STITLE") ? "STITLE" : "TITLE")
        while title.utf8.count >= info.maxLength { title.removeLast() }
        change(language.key, nil, isTyping: false) { try $0.set(language.key, title, maxLength: info.maxLength) }
    }

    /// False for a text that the page shows already, and for a field whose parameter was removed. Fields report both when the user leaves them. An empty text of
    /// a parameter that the file does not have adds nothing, too.
    private func isNew(_ row: SfoRow, _ text: String) -> Bool {
        guard let now = Self.rows(state.value).first(where: { $0.key == row.key }), now.isSet || !row.isSet, now.shownText?.isExactly(text) != true else { return false }
        if !text.isEmpty || file.find(row.key) != nil { return true }
        drafts[row.key] = nil
        refresh()
        return false
    }

    /// Changes one parameter. A value that does not fit stays in the row with an error, the file keeps the old one.
    private func change(_ key: String, _ typed: String?, isTyping: Bool = true, _ edit: (SfoFile) throws -> Void) {
        if !hasFile { return }
        let next = file.copy()
        do {
            try edit(next)
        } catch {
            return refuse(key, typed ?? file.text(key), describe(error))
        }
        note(isTyping ? key : nil)
        file = next
        drafts[key] = typed.map { Draft(text: $0, error: nil) }
        if editor?.oldKey == key { editor = editorFor(key) }
        refresh()
    }

    private func refuse(_ key: String, _ typed: String, _ message: String) {
        drafts[key] = Draft(text: typed, error: message)
        refresh()
    }

    // Undo

    /// Keeps the file as it is now. Changes of the same owner that follow each other are one step.
    private func note(_ owner: String?) {
        if owner == nil || !undone.isEmpty || done.last?.owner != owner { done.append(Step(file: file.copy(), owner: owner)) }
        undone = []
        if done.count > Self.mostSteps { done.removeFirst() }
    }

    func undo() { move(\.done, \.undone) }

    func redo() { move(\.undone, \.done) }

    private func move(_ from: ReferenceWritableKeyPath<SfoForm, [Step]>, _ to: ReferenceWritableKeyPath<SfoForm, [Step]>) {
        guard let step = self[keyPath: from].popLast() else { return }
        self[keyPath: to].append(Step(file: file, owner: nil))
        file = step.file
        drafts = [:]
        editor = editor?.oldKey.flatMap(editorFor)
        refresh()
    }

    // Editing the table

    /// Opens the editor for a parameter of the table.
    func select(_ key: String) {
        editor = editorFor(key)
        refresh()
    }

    /// Opens the editor for a new parameter.
    func startNew() {
        if !hasFile { return }
        editor = SfoEntryEditor.of(self, nil)
        refresh()
    }

    func closeEditor() {
        editor = nil
        refresh()
    }

    private func editorFor(_ key: String) -> SfoEntryEditor? { file.find(key).map { SfoEntryEditor.of(self, $0) } }

    fileprivate func show(_ editor: SfoEntryEditor) {
        self.editor = editor
        refresh()
    }

    /// Takes over a change from the editor of the table, all of it or nothing.
    fileprivate func apply(_ oldKey: String?, _ key: String, _ edit: (SfoFile) throws -> Void) throws {
        let next = file.copy()
        try edit(next)
        note(nil)
        file = next
        drafts[key] = nil
        if let oldKey { drafts[oldKey] = nil }
        editor = editorFor(key)
        refresh()
    }

    // Saving

    /// Tells why the file cannot be saved now, nil when it can. A value in the open editor counts as well when the user sees it, also when the button to apply
    /// it was not pressed.
    func checkBeforeSaving(isTableShown: Bool = false) -> SfoSaveProblem? {
        if isTableShown, let open = editor, open.isDirty, !open.apply() {
            return SfoSaveProblem(title: open.heading, message: editor?.error ?? "", key: open.oldKey, isInEditor: true)
        }
        let wrong = Self.rows(state.value).filter { $0.error != nil }
        guard let first = wrong.first else { return nil }
        let message = t("These values were not applied: {0}. Correct them, then save again.", Texts.listOf(wrong.map(\.label)))
        return SfoSaveProblem(title: t("Check the marked fields"), message: message, key: first.key, isInEditor: false)
    }

    func toBytes() -> [UInt8] { file.toBytes() }

    /// Call it with the result of ``toBytes()`` after the file was written.
    func markSaved(_ data: [UInt8]) {
        savedData = data
        refresh()
    }

    // Showing

    private static func rows(_ state: SfoFormState) -> [SfoRow] { state.groups.flatMap(\.rows) + state.languages }

    /// - Parameter isNew: Another file is shown, so nothing of the last one stays.
    private func refresh(isNew: Bool = false) {
        var known: [String: SfoRow] = [:]
        if !isNew { for row in Self.rows(state.value) { known[row.key] = row } }
        func reuse<R: SfoRow>(_ row: R) -> R {
            if let old = known[row.key] as? R, old == row { return old }
            return row
        }
        func rows(_ keys: [SfoKeyInfo]) -> [SfoRow] { keys.map { reuse(rowOf($0, known[$0.key])) } }

        let keys = SfoKeys.of(console).filter { $0.display != .data && (!$0.isRare || file.find($0.key) != nil) }
        var groups = [SfoRowGroup(name: t("General"), rows: rows(keys.filter { $0.display != .flags && $0.display != .longText }))]
        let texts = keys.filter { $0.display == .longText }
        if !texts.isEmpty { groups.append(SfoRowGroup(name: t("Texts"), rows: rows(texts))) }
        for flags in keys where flags.display == .flags { groups.append(SfoRowGroup(name: flags.label, rows: rows([flags]))) }

        let titleKeys = file.entries.filter { !$0.isNumber && SfoKeys.languageOf($0.key) != nil }.map(\.key)
        let titles = titleKeys.compactMap { SfoKeys.find($0, console) }.map { reuse(textRowOf($0, known[$0.key])) }
        // A value with an error blocks saving, so it must not belong to a row that is gone.
        let shown = Set(groups.flatMap(\.rows).map(\.key) + titles.map(\.key))
        drafts = drafts.filter { shown.contains($0.key) }
        state.value = SfoFormState(
            hasFile: hasFile, console: console, groups: groups, languages: titles, missingLanguages: missingLanguages(), table: file.entries.map(tableRowOf),
            editor: editor, isChanged: hasFile && savedData != file.toBytes(), canUndo: !done.isEmpty, canRedo: !undone.isEmpty
        )
    }

    private func missingLanguages() -> [SfoLanguage] {
        let titles = SfoKeys.titleLanguages(console).map { SfoLanguage(key: $0.value, choice: $0, isShort: false) }
        let shortTitles = console == .vita ? SfoKeys.titleLanguages(console, prefix: "STITLE").map { SfoLanguage(key: $0.value, choice: $0, isShort: true) } : []
        let present = Set(file.entries.map(\.key))
        return (titles + shortTitles).filter { !present.contains($0.key) }
    }

    private func rowOf(_ info: SfoKeyInfo, _ before: SfoRow?) -> SfoRow {
        let entry = file.find(info.key)
        // A file can store a known key in another form. Then it is edited as text.
        if let entry, entry.isNumber != (info.type == .number) { return textRowOf(info, before, isOtherForm: true) }
        let draft = drafts[info.key]
        let common = stateOf(info)
        switch info.display {
        case .number: return SfoNumberRow(self, info, common, draft?.text ?? entry?.text ?? "")
        case .version: return SfoVersionRow(self, info, common, draft?.text ?? entry.map { hex($0.number, digits: 8) } ?? "")
        case .choice:
            let known = info.choices.map { SfoOption(value: $0.value, known: $0, hasCode: info.type == .text) }
            guard let entry else { return SfoChoiceRow(self, info, common, known, nil) }
            if let selected = known.first(where: { $0.value == entry.text }) { return SfoChoiceRow(self, info, common, known, selected) }
            let own = SfoOption(value: entry.text, known: nil, hasCode: false)
            return SfoChoiceRow(self, info, common, [own] + known, own)
        case .flags:
            let value = entry?.number ?? 0
            let switches = SfoKeys.flagsOf(info.key, console, file.text("CATEGORY")).map { SfoSwitch(flag: $0, isOn: value & $0.mask != 0) }
            return SfoFlagsRow(self, info, common, switches, draft?.text ?? hex32(value))
        case .text, .longText, .data: return textRowOf(info, before)
        }
    }

    private func stateOf(_ info: SfoKeyInfo) -> SfoRowState {
        let error = drafts[info.key]?.error
        return SfoRowState(isSet: file.find(info.key) != nil, error: error, hint: error == nil ? SfoChecks.check(file, info.key) : nil)
    }

    private func textRowOf(_ info: SfoKeyInfo, _ before: SfoRow?, isOtherForm: Bool = false) -> SfoTextRow {
        let entry = file.find(info.key)
        let text = drafts[info.key]?.text ?? entry?.text ?? ""
        let zero = isOtherForm || info.type == .text ? 1 : 0
        let size = "\(text.utf8.count) / \((entry?.maxLength ?? info.maxLength) - zero)"
        // A field that had several lines keeps its height while the user types.
        let isLong = (!isOtherForm && info.display == .longText) || info.key.hasPrefix("STITLE") || text.utf8.contains(10)
        return SfoTextRow(self, info, stateOf(info), text, size, isLong || (before as? SfoTextRow)?.isMultiline == true)
    }

    private func tableRowOf(_ entry: SfoEntry) -> SfoTableRow {
        let value: String
        let kind: SfoKind
        if entry.isNumber {
            value = "\(entry.number) (0x\(hex(entry.number)))"
            kind = .number
        } else if entry.isData {
            value = entry.data.toHex(0, min(entry.length, 40))
            kind = .data
        } else {
            value = Self.withLineFeeds(entry.text).replacingOccurrences(of: "\n", with: " ")
            kind = .text
        }
        let label = SfoKeys.find(entry.key, console)?.label ?? ""
        return SfoTableRow(key: entry.key, value: value, label: label, kind: kind.label, size: "\(entry.length) / \(entry.maxLength)")
    }

    /// A whole number, decimal or hexadecimal with 0x in front.
    static func parseNumber(_ text: String) -> Int? {
        let digits = text.trim()
        if !digits.hasPrefixIgnoreCase("0x") { return Int(digits) }
        let hex = digits.dropFirst(2)
        return hex.utf8.allSatisfy { hexDigit($0) != nil } ? UInt(hex, radix: 16).map { Int(bitPattern: $0) } : nil
    }

    /// The consoles know only one kind of line end.
    static func withLineFeeds(_ text: String) -> String {
        if !text.unicodeScalars.contains(where: isOtherLineEnd) { return text }
        var result = String.UnicodeScalarView()
        var last: Unicode.Scalar?
        for sign in text.unicodeScalars {
            if sign != "\n" || last != "\r" { result.append(isOtherLineEnd(sign) ? "\n" : sign) }
            last = sign
        }
        return String(result)
    }

    private static func isOtherLineEnd(_ sign: Unicode.Scalar) -> Bool { ["\r", "\u{C}", "\u{85}", "\u{2028}", "\u{2029}"].contains(sign) }
}

/// Edits name, type, value and field size of one parameter of the table, or adds a new one. Every change of the input gives a new object in the state of the
/// form.
final class SfoEntryEditor {
    private struct Input: Equatable {
        var key: String
        var kind: SfoKind
        var value: String
        var size: Int?

        static func == (a: Input, b: Input) -> Bool { a.key == b.key && a.kind == b.kind && a.value.isExactly(b.value) && a.size == b.size }
    }

    private static let mostBytes = 1 << 20

    /// The parameter that is edited, nil for a new one.
    let oldKey: String?
    /// Why the input was not applied.
    let error: String?
    private let original: Input
    private let input: Input
    private weak var form: SfoForm?

    private init(_ form: SfoForm, _ oldKey: String?, _ original: Input, _ input: Input, _ error: String?) {
        self.form = form
        self.oldKey = oldKey
        self.original = original
        self.input = input
        self.error = error
    }

    fileprivate static func of(_ form: SfoForm, _ entry: SfoEntry?) -> SfoEntryEditor {
        guard let entry else {
            let input = Input(key: "", kind: .text, value: "", size: nil)
            return SfoEntryEditor(form, nil, input, input, nil)
        }
        let isData = entry.isData
        let kind: SfoKind = entry.isNumber ? .number : isData ? .data : entry.type == .text ? .text : .textUnterminated
        let value = isData ? entry.data.map { hex(Int($0), digits: 2) }.joined(separator: " ") : entry.text
        let input = Input(key: entry.key, kind: kind, value: value, size: entry.maxLength)
        return SfoEntryEditor(form, entry.key, input, input, nil)
    }

    var key: String { input.key }

    var kind: SfoKind { input.kind }

    var value: String { input.value }

    /// The field size in bytes, nil for the usual one. Numbers have none.
    var size: Int? { input.size }

    var isNew: Bool { oldKey == nil }

    /// True when something was entered that is not in the file yet.
    var isDirty: Bool { input != original }

    var hasSize: Bool { kind != .number }

    var heading: String { isNew ? t("New parameter") : t("Parameter") }

    var applyLabel: String { isNew ? t("Add") : t("Apply") }

    var valueLabel: String {
        switch kind {
        case .number: t("Value (decimal or 0x...)")
        case .data: t("Bytes (hexadecimal)")
        case .text, .textUnterminated: t("Value")
        }
    }

    /// Known parameters of the console that the file does not have, in alphabetical order.
    var knownKeys: [String] {
        guard let form else { return [] }
        return SfoKeys.of(form.state.value.console).map(\.key).filter { form.file.find($0) == nil }.sorted()
    }

    /// What the parameter is for, "" when it is not known.
    var description: String { known(key)?.label ?? "" }

    /// A number in words, "" for other values.
    var meaning: String {
        guard kind == .number, let number = SfoForm.parseNumber(value), (0...0xFFFF_FFFF).contains(number), let sample = form?.file.copy() else { return "" }
        let name = key.trim()
        do {
            try sample.set(name, number)
        } catch {
            return ""
        }
        let text = sample.find(name).map { SfoKeys.describe($0, sample) } ?? ""
        let other = value.trim().hasPrefixIgnoreCase("0x") ? String(number) : "0x" + hex(number)
        return text == String(number) ? other : Texts.titled(other, text)
    }

    /// A known name of a new parameter brings its type and size with it.
    func setKey(_ key: String) {
        var next = input
        next.key = key
        if isNew, let known = known(key) {
            next.kind = known.type == .number ? .number : known.display == .data ? .data : known.type == .text ? .text : .textUnterminated
            if next.kind == .number && value.isEmpty { next.value = "0" }
            next.size = known.maxLength
        }
        show(next)
    }

    /// A number has a field of 4 bytes, which is too small for a text. So a text starts with the usual size.
    func setKind(_ kind: SfoKind) {
        var next = input
        next.kind = kind
        if self.kind == .number && kind != .number { next.size = form.flatMap { SfoKeys.usualLength(key.trim(), $0.state.value.console) } }
        show(next)
    }

    func setValue(_ value: String) {
        var next = input
        next.value = value
        show(next)
    }

    func setSize(_ size: Int?) {
        var next = input
        next.size = size
        show(next)
    }

    /// Changes the file. Returns false and shows the reason when the input is wrong.
    @discardableResult
    func apply() -> Bool {
        guard let form else { return false }
        let name = key.trim()
        do {
            if name.isEmpty { throw UserException(t("Enter the name of the parameter.")) }
            if isNew && form.file.find(name) != nil { throw UserException(t("{0} already exists.", name)) }
            try form.apply(oldKey, name) { file in
                if let oldKey, name != oldKey { try file.rename(oldKey, name) }
                let bytes = size.map { min(max($0, 1), Self.mostBytes) }
                switch kind {
                case .number:
                    guard let number = SfoForm.parseNumber(value) else { throw UserException(t("Enter a number, for example 256 or 0x100.")) }
                    try file.set(name, number)
                case .data:
                    guard let data = parseHex(value.filter { !$0.isWhitespace }) else { throw UserException(t("Enter pairs of hexadecimal digits, for example 01 A0 FF.")) }
                    try file.setData(name, data, maxLength: bytes)
                case .text: try file.set(name, SfoForm.withLineFeeds(value), maxLength: bytes, type: .text)
                case .textUnterminated: try file.set(name, SfoForm.withLineFeeds(value), maxLength: bytes, type: .textUnterminated)
                }
            }
        } catch {
            form.show(SfoEntryEditor(form, oldKey, original, input, describe(error)))
            return false
        }
        return true
    }

    /// Removes the parameter from the file.
    func remove() {
        if let oldKey { form?.remove(oldKey) }
    }

    private func known(_ key: String) -> SfoKeyInfo? { form.flatMap { SfoKeys.find(key.trim(), $0.state.value.console) } }

    private func show(_ input: Input) {
        guard let form else { return }
        form.show(SfoEntryEditor(form, oldKey, original, input, nil))
    }
}
