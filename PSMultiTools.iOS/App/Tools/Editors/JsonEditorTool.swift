import SwiftUI

/// Creates and edits the param.json of PS5 apps and the manifest.json of system apps: one field per value, or the plain text.
@MainActor @Observable
final class JsonEditorTool: Tool {
    /// The target of the page for its upper end.
    static let top = "\n"

    @ObservationIgnored let type: JsonFileType
    @ObservationIgnored private let form: JsonForm
    @ObservationIgnored private let drafts: DraftStore
    @ObservationIgnored private var draftTimer: Task<Void, Never>?
    @ObservationIgnored private var readTimer: Task<Void, Never>?

    /// The state of the form. It is copied at once after every change, so the input fields never show an older text.
    private(set) var state = JsonFormState()
    /// Nil for a new file.
    private(set) var source: JsonSource?
    /// The file as it was opened or saved, nil for a new one.
    private(set) var original: [UInt8]?
    /// The plain text, nil while the values are shown.
    private(set) var document: TextDocument?
    /// The group of values on the page.
    var group = 0
    /// The ID of the row that comes into view next, or ``top``.
    var target: String?
    /// The row that the user was in. The page shows it again after the device was folded or turned.
    @ObservationIgnored var current: String?
    /// The row that was just added. Its field gets the keyboard once.
    @ObservationIgnored private var newest: String?

    // The window for a value without a row of its own.
    var isAdding = false
    var newName = "" { didSet { newError = nil } }
    var newValue = ""
    private(set) var newError: String?
    /// The value of the window is in the file already.
    @ObservationIgnored private var isAdded = false

    let console = ConsoleState(.ps5, port: .ftp)
    @ObservationIgnored private let pathKey: String
    var path: String { didSet { pathError = nil } }
    private(set) var pathError: String?

    init(_ info: ToolInfo, _ type: JsonFileType) {
        self.type = type
        form = JsonForm(type: type) { message in Task { @MainActor in AppHost.shared.toast(message) } }
        drafts = DraftStore(info.id)
        pathKey = "ps5.json.path." + type.fileName
        path = AppHost.shared.settings.value(pathKey) ?? (type === JsonFileType.param ? "/data/homebrew/PPSA01234/sce_sys/param.json" : "/data/homebrew/App/manifest.json")
        super.init(info)
        restore()
    }

    override var page: AnyView { AnyView(JsonEditorPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        if let file = files.first { launch { await self.open(file) } }
    }

    override func onHidden() {
        takeText()
        keepDraft()
    }

    // Drafts

    private func keepDraft() {
        draftTimer?.cancel()
        guard state.hasUnsavedChanges else { return drafts.write(nil) }
        var draft = EditorDraft(content: EditorDraft.encode(state.text.utf8Bytes), original: original.map(EditorDraft.encode), name: source?.name ?? "")
        source?.note(in: &draft)
        drafts.write(draft)
    }

    /// Shows the changes that were not saved when iOS ended the app.
    private func restore() {
        guard let draft = drafts.read(), let content = EditorDraft.decode(draft.content) else { return }
        let saved = draft.original.flatMap(EditorDraft.decode)
        do { try form.restore(content.text(), saved, draft.name) } catch { return }
        original = saved
        showStart()
        let console = console.address.ftp, path = type.pathInBackup
        launch {
            // The file can be on a drive that is slow or gone.
            let source = await self.load(t("Reading the file")) { _ in JsonSource.of(draft, console, pathInBackup: path) }
            if self.source == nil { self.source = source ?? nil }
        }
    }

    /// A text with an error has no rows to show.
    private func showStart() {
        state = form.state.value
        document = nil
        if state.problem != nil { showText() }
    }

    // Changes

    func edit(_ change: () -> Void) {
        change()
        state = form.state.value
        draftTimer?.cancel()
        draftTimer = Task {
            try? await Task.sleep(for: DraftStore.wait)
            if !Task.isCancelled { keepDraft() }
        }
    }

    /// The text of a field as it is now. The row of a view can be a moment older.
    func textOf(_ row: JsonRow, _ entry: String = "") -> String {
        for group in form.state.value.groups { for now in group.rows where now.id == row.id { return now.textOf(entry) ?? "" } }
        return ""
    }

    func add(_ row: JsonRow) {
        newest = row.id
        edit(row.add)
    }

    /// True once for the field of a value that was just added.
    func takesFocus(_ row: JsonRow) -> Bool {
        if newest != row.id { return false }
        newest = nil
        return true
    }

    /// Opens the window for a value without a row of its own.
    func startAdding() {
        if isAdded {
            newName = ""
            newValue = ""
        }
        isAdded = false
        isAdding = true
    }

    /// Adds the value of the window.
    func addValue() {
        edit { newError = form.addValue(newName, newValue) }
        if newError != nil { return }
        isAdded = true
        isAdding = false
        showRow(newName.trim())
    }

    func undo() {
        edit(form.undo)
        document?.replace(state.text)
    }

    func redo() {
        edit(form.redo)
        document?.replace(state.text)
    }

    // Opening

    private func show(_ newSource: JsonSource?, _ data: [UInt8]?, _ start: () throws -> Void) {
        do { try start() } catch { return showError(error) }
        source = newSource
        original = data
        group = 0
        target = nil
        current = nil
        result = nil
        showStart()
    }

    private func open(_ entry: StorageEntry) async {
        guard await mayLeave() else { return }
        let type = type
        let file: StorageFile
        if let folder = entry as? StorageFolder {
            guard let found = await load(t("Reading the folder"), work: { _ in try type.findIn(folder) }) else { return }
            guard let found else { return await create(in: folder) }
            file = found
        } else {
            guard let entry = entry as? StorageFile else { return }
            file = entry
        }
        guard let isPackage = await load(t("Reading the file"), work: { _ in FileInspector.identify(file) == .ps5Package }) else { return }
        await open(isPackage ? JsonPackageSource(file) : JsonFileSource(file))
    }

    private func open(_ newSource: JsonSource) async {
        let data = await load(t("Reading {0}", newSource.name), kind: newSource.kind) { operation -> [UInt8] in
            if let data = try newSource.read(operation) { return data }
            throw UserException(newSource.kind == .console ? t("{0} does not exist on the console.", newSource.place) : t("{0} does not exist.", newSource.place))
        }
        guard let data else { return }
        show(newSource, data) { try form.open(data, newSource.name) }
    }

    /// Offers a new file for a backup that has none.
    private func create(in folder: StorageFolder) async {
        guard await AppHost.shared.dialogs.confirm(t("Create {0}", type.fileName), t("{0} has no {1}.", folder.name, type.fileName), t("Create")) else { return }
        let path = type.pathInBackup
        create(type.templates[0], await inBackground { JsonBackupSource(folder, path) })
    }

    func create(_ template: JsonTemplate, _ place: JsonSource? = nil) { show(place, nil) { form.create(template: template) } }

    func chooseFile() {
        launch { if let file = await AppHost.shared.pickers.file() { await self.open(file) } }
    }

    func chooseFolder() {
        launch { if let folder = await AppHost.shared.pickers.folder() { await self.open(folder) } }
    }

    func openFromConsole() {
        let address = console.require()
        let wanted = path.trim()
        pathError = wanted.hasPrefix("/") && wanted.hasSuffixIgnoreCase(".json") ? nil : t("Enter a path that starts with / and ends with .json.")
        guard let address, pathError == nil else { return }
        AppHost.shared.settings.setValue(pathKey, wanted)
        launch { await self.open(JsonConsoleSource(address.ftp, RemotePath.clean(wanted))) }
    }

    func leave() {
        launch {
            guard await self.mayLeave() else { return }
            self.source = nil
            self.original = nil
            self.document = nil
            self.result = nil
            self.edit(self.form.close)
        }
    }

    /// Asks before changes are lost.
    private func mayLeave() async -> Bool {
        // A field that is still open would write its text into the next file.
        Keyboard.close()
        takeText()
        if !state.hasFile || !state.hasUnsavedChanges { return true }
        let text = source.map { t("The changes to {0} are not saved.", $0.name) } ?? t("The changes to the new file are not saved.")
        return await AppHost.shared.dialogs.confirm(t("Unsaved changes"), text, t("Discard changes"), isDangerous: true)
    }

    // Saving

    func save(asksForPlace: Bool = false) {
        launch { try await self.saveNow(asksForPlace) }
    }

    private func saveNow(_ asksForPlace: Bool) async throws {
        takeText()
        let check = form.checkBeforeSaving()
        state = form.state.value
        switch check {
        case .ready: break
        case let .refused(title, message, path):
            await AppHost.shared.dialogs.message(title, message)
            if let path { showRow(path) } else if let problem = state.problem { show(problem) }
            return
        case let .question(title, message, details):
            guard await AppHost.shared.dialogs.confirm(title, message + "\n\n" + details.joined(separator: "\n"), t("Save")) else { return }
        }
        if let source, !asksForPlace, !source.isReadOnly {
            let data = takeBytes()
            if await write(data, to: source) { finish(source, data) }
        } else {
            // The page only changes when the user has chosen a place.
            guard let file = try await NewFilePicker.save(type.fileName, bytesOfText) else { return }
            finish(await inBackground { JsonFileSource.saved(file) }, takeBytes())
        }
    }

    /// What ``takeBytes()`` gives, without a change of the page.
    private var bytesOfText: [UInt8] { state.hasExtras ? JsonFile.tryParse(state.text).file?.toBytes() ?? state.text.utf8Bytes : state.text.utf8Bytes }

    private func takeBytes() -> [UInt8] {
        let data = form.toBytes()
        state = form.state.value
        return data
    }

    /// False when it has failed or when the user keeps the file of another program.
    private func write(_ data: [UInt8], to place: JsonSource) async -> Bool {
        let before = original ?? [], dialogs = AppHost.shared.dialogs
        let isWritten = await load(t("Saving {0}", place.name), kind: place.kind) { operation -> Bool in
            if let now = try place.read(operation), now != before {
                let mayReplace = try dialogs.ask(operation) {
                    await $0.confirm(t("Replace the file?"), t("{0} was changed by another program after you opened it.", place.name), t("Replace"), isDangerous: true)
                }
                if !mayReplace { return false }
            }
            try place.write(data, operation)
            return true
        }
        if isWritten == nil {
            // Files that other apps hand over are often read-only.
            result = result?.withAction(ResultAction(label: t("Save as"), icon: .fileOutput) { [weak self] in self?.save(asksForPlace: true) })
            target = Self.top
        }
        return isWritten == true
    }

    private func finish(_ place: JsonSource, _ data: [UInt8]) {
        source = place
        original = data
        edit { form.markSaved(data) }
        document?.replace(state.text)
        keepDraft()
        if let place = place as? JsonFileSource {
            AppHost.shared.toast(t("{0} was saved.", place.name), t(mark("button", "Share"))) { FileActions.share([place.file]) }
        } else {
            AppHost.shared.toast(place.kind == .console ? t("{0} was saved on the console.", place.name) : t("{0} was saved.", place.name))
        }
    }

    // Moving on the page

    var placeText: String { form.placeText(source?.place, isReadOnly: source?.isReadOnly == true) }

    var isTextShown: Bool { document != nil }

    func showValues() {
        takeText()
        if document != nil { edit(form.read) }
        document = nil
    }

    func showText() {
        if document == nil { document = TextDocument(state.text) }
    }

    /// Takes over what the user has typed in the plain text.
    private func takeText() {
        if let document { edit { form.typeText(document.text) } }
    }

    func typed() {
        takeText()
        // The text is checked when the user stops typing.
        readTimer?.cancel()
        readTimer = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { edit(form.read) }
        }
    }

    func showRow(_ keyName: String) {
        showValues()
        // A value in a group that the app does not know is a part of the row for the whole group.
        for fits in [{ $0.keyName == keyName }, { keyName.hasPrefix($0.keyName + ".") }] as [(JsonRow) -> Bool] {
            for (i, group) in state.groups.enumerated() {
                guard let row = group.rows.first(where: fits) else { continue }
                self.group = i
                target = row.id
                return
            }
        }
    }

    /// Shows the place in the text where it cannot be read.
    func show(_ problem: JsonProblem) {
        showText()
        document?.moveTo(Self.placeOf(problem, state.text))
    }

    /// The place counts UTF-16 units, like the line and the column, which both start at 1.
    private static func placeOf(_ problem: JsonProblem, _ text: String) -> Int {
        var line = 1
        var place = 0
        for sign in text.utf16 {
            if line >= problem.line { break }
            if sign == 10 { line += 1 }
            place += 1
        }
        return place + max(0, problem.column - 1)
    }
}
