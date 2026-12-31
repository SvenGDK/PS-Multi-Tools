import SwiftUI

/// Creates and edits PARAM.SFO files of PS3, PS4, PSP and PS Vita: a form with the known values and a list with everything.
@MainActor @Observable
final class SfoEditorTool: Tool {
    /// The target of the page for its upper end.
    static let top = "\n"

    @ObservationIgnored private let form = SfoForm()
    @ObservationIgnored private let drafts: DraftStore
    @ObservationIgnored private var draftTimer: Task<Void, Never>?

    /// The state of the form. It is copied at once after every change, so the input fields never show an older text.
    private(set) var state = SfoFormState()
    /// The opened file, nil for a new one.
    private(set) var file: StorageFile?
    /// The bookmark of the file.
    @ObservationIgnored private var address: String?
    /// The file as it was opened or saved, nil for a new one.
    @ObservationIgnored private var original: [UInt8]?
    var isListShown = false
    /// Parameters that the file does not have, but whose fields are open.
    private var opened: Set<String> = []
    /// The parameter whose field was just opened. It gets the keyboard once.
    @ObservationIgnored private var added: String?
    /// The parameter that comes into view next, or ``top``.
    var target: String?
    /// The parameter in the window for a single one. It stays while the window closes.
    private(set) var entry: SfoEntryEditor?
    /// Counts how often a parameter was opened in the window.
    private(set) var entries = 0

    override init(_ info: ToolInfo) {
        drafts = DraftStore(info.id)
        super.init(info)
        restore()
    }

    override var page: AnyView { AnyView(SfoEditorPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        if let file = files.first { launch { await self.open(file) } }
    }

    override func onHidden() { keepDraft() }

    // Drafts

    private func keepDraft() {
        draftTimer?.cancel()
        guard state.hasFile, state.isChanged else { return drafts.write(nil) }
        drafts.write(EditorDraft(content: EditorDraft.encode(form.toBytes()), original: original.map(EditorDraft.encode), name: file?.name ?? "", address: address))
    }

    /// Shows the changes that were not saved when iOS ended the app.
    private func restore() {
        guard let draft = drafts.read(), let sfo = EditorDraft.decode(draft.content).flatMap(SfoFile.tryParse) else { return }
        original = draft.original.flatMap(EditorDraft.decode)
        edit { form.restore(sfo, original) }
        guard let address = draft.address else { return }
        launch {
            // The file can be on a drive that is slow or gone.
            guard let found = await self.load(t("Reading the file"), work: { _ in FileBookmarks.file(address) }), let found, self.file == nil else { return }
            self.file = found
            self.address = address
        }
    }

    // Changes

    func edit(_ change: () -> Void) {
        change()
        let wasOpen = state.editor != nil
        state = form.state.value
        if let editor = state.editor { entry = editor }
        if state.editor != nil && !wasOpen { entries += 1 }
        draftTimer?.cancel()
        draftTimer = Task {
            try? await Task.sleep(for: DraftStore.wait)
            if !Task.isCancelled { keepDraft() }
        }
    }

    func undo() { edit(form.undo) }

    func redo() { edit(form.redo) }

    func showConsole(_ console: ConsoleId) { edit { form.showConsole(console) } }

    /// The row as it is now. The one of a view can be a moment older.
    private func newest(_ row: SfoRow) -> SfoRow? {
        let state = form.state.value
        return state.groups.lazy.flatMap(\.rows).first { $0.key == row.key } ?? state.languages.first { $0.key == row.key }
    }

    func textOf(_ row: SfoRow) -> String {
        switch newest(row) {
        case let row as SfoTextRow: return row.text
        case let row as SfoNumberRow: return row.text
        case let row as SfoVersionRow: return row.text
        case let row as SfoFlagsRow: return row.text
        default: return ""
        }
    }

    /// Takes over what the user types in the field of a row.
    func type(in row: SfoRow, _ change: () -> Void) {
        // A field tells its text once more when it disappears, but its parameter must not come back then.
        if let row = newest(row), isOpen(row) { edit(change) }
    }

    func isOpen(_ row: SfoRow) -> Bool { row.isSet || row.error != nil || opened.contains(row.key) }

    /// Opens the field of a parameter that the file does not have. The file gets it with the first letter.
    func add(_ row: SfoRow) {
        added = row.key
        opened.insert(row.key)
    }

    func remove(_ row: SfoRow) {
        opened.remove(row.key)
        edit(row.remove)
    }

    /// True once for a field that was just opened.
    func takesFocus(_ row: SfoRow) -> Bool {
        if added != row.key { return false }
        added = nil
        return true
    }

    /// True for a card that was just added with a tap on its name.
    func isAdded(_ row: SfoRow) -> Bool { added == row.key }

    func addLanguage() {
        let languages = state.missingLanguages.map { DialogChoice(value: $0, title: $0.label) }
        launch { if let language = await AppHost.shared.dialogs.choose(t("Add language"), languages) { self.edit { self.form.addLanguage(language) } } }
    }

    // All parameters

    func select(_ key: String) { edit { form.select(key) } }

    func startNew() { edit(form.startNew) }

    func closeEntry() { edit(form.closeEditor) }

    /// Changes the parameter in the window. Every change gives a new object, so each one starts with the newest.
    func editEntry(_ change: (SfoEntryEditor) -> Void) {
        if let editor = state.editor { edit { change(editor) } }
    }

    func applyEntry() { editEntry { if $0.apply() { form.closeEditor() } } }

    // Opening

    private func show(_ sfo: SfoFile, _ source: StorageFile?, _ sourceAddress: String? = nil) {
        file = source
        address = sourceAddress
        original = source == nil ? nil : sfo.toBytes()
        opened = []
        isListShown = false
        target = nil
        result = nil
        edit { if source == nil { form.create(sfo) } else { form.open(sfo) } }
    }

    /// Opens a PARAM.SFO, or the one of a folder with a game.
    private func open(_ entry: StorageEntry) async {
        guard await mayLeave() else { return }
        let found = await load(t("Reading the file")) { _ -> (StorageFile, SfoFile, String?) in
            guard let file = try (entry as? StorageFolder).map(SfoForm.findIn) ?? entry as? StorageFile else { throw FileNotFoundException(entry.name) }
            return (file, try SfoFile.load(file), FileBookmarks.save(file))
        }
        if let (file, sfo, address) = found { show(sfo, file, address) }
    }

    func chooseFile() {
        launch { if let file = await AppHost.shared.pickers.file() { await self.open(file) } }
    }

    func chooseFolder() {
        launch { if let folder = await AppHost.shared.pickers.folder() { await self.open(folder) } }
    }

    func create(_ preset: SfoPreset) { show(preset.create(), nil) }

    func leave() {
        launch {
            guard await self.mayLeave() else { return }
            self.file = nil
            self.address = nil
            self.original = nil
            self.result = nil
            self.edit(self.form.close)
        }
    }

    /// Asks before changes are lost.
    private func mayLeave() async -> Bool {
        // A field that is still open would write its text into the next file.
        Keyboard.close()
        if !state.hasFile || !state.isChanged { return true }
        let text = file.map { t("The changes to {0} are not saved.", $0.name) } ?? t("The changes to the new file are not saved.")
        return await AppHost.shared.dialogs.confirm(t("Unsaved changes"), text, t("Discard changes"), isDangerous: true)
    }

    // Saving

    var fileName: String { file?.name ?? form.fileName }

    func save(asksForPlace: Bool = false) {
        launch { try await self.saveNow(asksForPlace) }
    }

    private func saveNow(_ asksForPlace: Bool) async throws {
        if let problem = form.checkBeforeSaving() {
            isListShown = false
            await AppHost.shared.dialogs.message(problem.title, problem.message)
            target = problem.key
            return
        }
        let data = form.toBytes()
        if let file, !asksForPlace {
            let address = await load(t("Saving {0}", file.name)) { _ -> String? in
                try file.replace(data)
                return FileBookmarks.save(file)
            }
            guard let address else {
                // Files that other apps hand over are often read-only.
                result = result?.withAction(ResultAction(label: t("Save as"), icon: .fileOutput) { [weak self] in self?.save(asksForPlace: true) })
                target = Self.top
                return
            }
            finish(file, address, data)
        } else {
            guard let file = try await NewFilePicker.save(fileName, data) else { return }
            finish(file, await inBackground { FileBookmarks.save(file) }, data)
        }
    }

    private func finish(_ file: StorageFile, _ address: String?, _ data: [UInt8]) {
        self.file = file
        self.address = address
        original = data
        edit { form.markSaved(data) }
        keepDraft()
        AppHost.shared.toast(t("{0} was saved.", file.name), t(mark("button", "Share"))) { FileActions.share([file]) }
    }
}
