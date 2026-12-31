import Foundation

/// One setting with its value in the file and the value on the page.
final class EtaHenItem {
    let option: EtaHenOption
    private let original: String
    private let input: String

    private init(_ option: EtaHenOption, _ original: String, _ input: String) {
        self.option = option
        self.original = original
        self.input = input
    }

    /// Takes over a value of the file.
    static func of(_ option: EtaHenOption, _ value: String?) -> EtaHenItem {
        let original = value?.nilIfEmpty ?? option.fallback
        return EtaHenItem(option, original, shown(option, original))
    }

    /// The field of a number stays empty when the file has another text there.
    private static func shown(_ option: EtaHenOption, _ value: String) -> String { option.kind == .number ? EtaHenConfig.numberOf(value).map(String.init) ?? "" : value }

    /// The text for the file. Unchanged settings keep the exact text, also when it has a meaning this version does not know.
    var value: String {
        switch option.kind {
        case .switch: return isOn == (original != "0") ? original : input
        case .number:
            // An empty field changes nothing.
            if input.isEmpty || input == Self.shown(option, original) { return original }
            return EtaHenConfig.numberOf(input).map(String.init) ?? input
        case .choice: return input
        }
    }

    var isChanged: Bool { value != original }

    /// Position of a switch.
    var isOn: Bool { input != "0" }

    /// Text in the field of a number.
    var text: String { input }

    /// What is wrong with the value on the page, nil when it can be saved.
    var problem: String? { isChanged ? EtaHenConfig.check(option, value) : nil }

    /// The names of the values. A value this version does not know gets an entry of its own, so it is kept.
    var choices: [String] { indexOf(original) != nil ? option.choices : option.choices + [t("Other value ({0})", original)] }

    /// The chosen entry of ``choices``.
    var index: Int { indexOf(input) ?? option.choiceCount }

    func withInput(_ text: String) -> EtaHenItem { EtaHenItem(option, original, text) }

    func withIndex(_ index: Int) -> EtaHenItem { withInput(index >= 0 && index < option.choiceCount ? String(index) : original) }

    func undone() -> EtaHenItem { withInput(Self.shown(option, original)) }

    /// The index of a known value. "01" is known to etaHEN as well, but only "1" is written.
    private func indexOf(_ text: String) -> Int? {
        guard let index = EtaHenConfig.numberOf(text), index < option.choiceCount else { return nil }
        return index
    }
}

/// What the page of the etaHEN settings shows.
struct EtaHenState {
    var items: [EtaHenItem] = EtaHenConfig.options.map { EtaHenItem.of($0, nil) }
    /// True when a file was loaded, from the console or from the copy of the last visit.
    var isLoaded = false
    /// Where the values come from, in words.
    var source = ""

    /// The settings below their headings.
    var groups: [(group: String, items: [EtaHenItem])] { items.groupedBy { $0.option.group }.map { ($0.key, $0.values) } }

    var changes: Int { items.filter(\.isChanged).count }

    var changeText: String {
        let changes = changes
        return changes == 0 ? t("No changes") : t(changes, "{0} change", "{0} changes", changes)
    }
}

/// Edits the settings of etaHEN on a PS5.
final class EtaHenEditor: @unchecked Sendable {
    /// Backups are stored under the name of the tool.
    static let toolId = "ps5.etahen"
    private static let maxSize = 4 << 20

    private let backups: ConsoleBackups
    private let copies: StorageFolder
    let state = StateValue(EtaHenState())

    /// - Parameter copies: Folder of this app for a copy of the last file of each console, so its settings can be prepared while the console is off.
    init(backups: ConsoleBackups, copies: StorageFolder) {
        self.backups = backups
        self.copies = copies
    }

    func setSwitch(_ option: EtaHenOption, _ isOn: Bool) { change(option) { $0.withInput(isOn ? "1" : "0") } }

    /// Takes the text of a field with a number. ``EtaHenItem/problem`` tells when it is not a good one.
    func setNumber(_ option: EtaHenOption, _ text: String) { change(option) { $0.withInput(text.trim()) } }

    /// Chooses an entry of ``EtaHenItem/choices``.
    func choose(_ option: EtaHenOption, _ index: Int) { change(option) { $0.withIndex(index) } }

    /// Puts one setting back to the value of the file.
    func undo(_ option: EtaHenOption) { change(option) { $0.undone() } }

    func undoAll() { state.update { EtaHenState(items: $0.items.map { $0.undone() }, isLoaded: $0.isLoaded, source: $0.source) } }

    /// Shows the copy of the last visit when there is one.
    func loadCopy(_ host: String) {
        guard let file = try? copies.find(copyName(host)) as? StorageFile, let data = try? file.readAll(maxSize: Self.maxSize) else { return }
        show(EtaHenConfig.parse(data), t("Safety copy from {0}", Dates.dateTime(file.modified)))
    }

    /// Question before the settings are loaded again, nil when nothing would be lost.
    func loadQuestion() -> String? {
        let changes = state.value.changes
        return changes == 0 ? nil : t(changes, "{0} change on this page will be lost.", "{0} changes on this page will be lost.", changes)
    }

    func load(_ address: FtpAddress, _ operation: Operation) throws {
        guard let data = try use(ConsoleFtp.connect(address, operation), { try read($0, operation) }) else {
            throw UserException(t("The console has no {0}. Start etaHEN once to create the file.", EtaHenConfig.remotePath))
        }
        keep(address.host, data)
        show(EtaHenConfig.parse(data), t("Loaded from {0} at {1}", address.host.trim(), Dates.time()))
    }

    /// Writes the changes to the console. The backup is nil when the console had no file yet.
    func save(_ address: FtpAddress, _ operation: Operation) throws -> (message: String, backup: ConsoleBackup?) {
        let changes = state.value.items.filter(\.isChanged)
        if changes.isEmpty { throw UserException(t("Nothing was changed.")) }
        for item in changes { if let problem = item.problem { throw UserException(problem) } }
        var backup: ConsoleBackup?
        try use(ConsoleFtp.connect(address, operation)) { ftp in
            // The changes go into the current file, so nothing is lost that etaHEN has written since the file was loaded.
            let before = try read(ftp, operation)
            if let before {
                let created = try backups.create(ftp.host, Self.toolId, t(changes.count, "{0} etaHEN setting changed", "{0} etaHEN settings changed", changes.count))
                try created.add("config.ini", EtaHenConfig.remotePath, before)
                backup = created
            } else {
                operation.log(t("The console has no settings file yet. It will be created."))
            }
            let config = EtaHenConfig.parse(before ?? [])
            for item in changes {
                let key = item.option.key
                operation.log("\(key): \(config[key] ?? t("not set")) -> \(item.value)")
                try config.set(key, item.value)
            }
            let data = config.toBytes()
            try ftp.write(EtaHenConfig.remotePath, data, operation)
            if try read(ftp, operation) != data { throw UserException(t("The file on the console differs from the one that was sent. Save again.")) }
            keep(address.host, data)
            show(config, t("Saved on {0} at {1}", address.host.trim(), Dates.time()))
        }
        return (t("The settings were saved on the console. etaHEN uses them the next time it starts."), backup)
    }

    /// Question before ``restore(_:_:_:)``.
    func restoreQuestion(_ backup: ConsoleBackup, _ host: String) -> String { t("The settings from the backup \"{0}\" will be written to the PS5 at {1}.", backup.title, host) }

    /// Writes the file of a backup to the console and returns a message for the user.
    func restore(_ backup: ConsoleBackup, _ address: FtpAddress, _ operation: Operation) throws -> String {
        try use(ConsoleFtp.connect(address, operation)) { try backup.restore($0, operation) }
        if let name = backup.files.first?.name, let data = try backup.find(name)?.readAll(maxSize: Self.maxSize) {
            keep(address.host, data)
            show(EtaHenConfig.parse(data), t("Restored on {0} at {1}", address.host.trim(), Dates.time()))
        }
        return t("The old settings are back on the console. etaHEN uses them the next time it starts.")
    }

    private func read(_ ftp: ConsoleFtp, _ operation: Operation) throws -> [UInt8]? { try ftp.read(EtaHenConfig.remotePath, operation, maxSize: Self.maxSize) }

    private func change(_ option: EtaHenOption, _ block: (EtaHenItem) -> EtaHenItem) {
        state.update { state in
            var state = state
            state.items = state.items.map { $0.option.key == option.key ? block($0) : $0 }
            return state
        }
    }

    private func show(_ config: EtaHenConfig, _ source: String) {
        state.value = EtaHenState(items: EtaHenConfig.options.map { EtaHenItem.of($0, config[$0.key]) }, isLoaded: true, source: source)
    }

    /// The console has the settings already, so a full storage of the device is no reason to report a failure.
    private func keep(_ host: String, _ data: [UInt8]) { quietly { try copies.write(copyName(host), data) } }

    private func copyName(_ host: String) -> String { FileNames.clean(host.trim(), fallback: "console") + ".ini" }
}
