import SwiftUI

/// Renames backups and packages of all consoles by a pattern, with preview and undo.
@MainActor @Observable
final class RenameTool: Tool {
    private static let patternKey = "files.rename.pattern"

    let folder = FolderState("files.rename")
    var options = FindOptions()
    /// Nil until a folder is read.
    private(set) var list: RenameList?
    var filter = RenameFilter.all
    private(set) var withCompanions = true
    private(set) var pattern: String
    /// The cursor or the selected part of the pattern, in UTF-16 units.
    @ObservationIgnored var selection: NSRange
    /// Number of entries that can get their old names back.
    private(set) var undoCount = 0

    @ObservationIgnored private var run: RenameRun?
    @ObservationIgnored private let history = RenameHistory(folder: DiskFolder(AppFolders.support.appendingPathComponent("rename").path))
    /// Counts the calculations. Only the newest one is shown.
    @ObservationIgnored private var calculation = 0

    override init(_ info: ToolInfo) {
        let pattern = AppHost.shared.settings.value(Self.patternKey) ?? NamePattern.default.pattern
        self.pattern = pattern
        selection = NSRange(location: pattern.utf16.count, length: 0)
        super.init(info)
        launch { await self.countSteps() }
    }

    override var page: AnyView { AnyView(RenamePage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard let chosen = files.first as? StorageFolder else { return }
        folder.set(chosen)
        read()
    }

    private func countSteps() async {
        let history = history
        undoCount = await inBackground { history.count }
    }

    // Reading

    func read() {
        launch { await self.readFolder() }
    }

    private func readFolder(keepsResult: Bool = false) async {
        guard let chosen = folder.require() else { return }
        if !options.isAnyChosen {
            result = ToolResult(t("Choose at least one kind: folders, packages or disc images."), state: .bad)
            return
        }
        let before = result
        let options = options
        await TitleLists.wait()
        guard let found = await load(t("Reading the backups"), kind: .work, work: { try BackupFinder().find(chosen, options, $0) }) else { return }
        // Reading the folder again must not hide what the undo has said.
        if keepsResult { result = before }
        filter = .all
        if found.isEmpty {
            run = nil
            list = nil
            result = ToolResult(t("No backups or packages were found in this folder."), state: .warning)
            return
        }
        run = RenameRun(found: found)
        calculate()
    }

    /// The table with the Redump names can come after the pattern that needs it. It only counts for a new run.
    func readTitlesAgain() {
        if !isBusy && list?.patternError != nil && RedumpTitles.current != nil { read() }
    }

    func startAgain() {
        run = nil
        list = nil
        result = nil
        log.clear()
    }

    // The names

    /// Calculates the new names in the background.
    private func calculate(waits: Bool = false) {
        guard let run else { return }
        calculation += 1
        let number = calculation
        launch {
            // Not every letter starts a calculation.
            if waits { try? await Task.sleep(for: .milliseconds(150)) }
            if number != self.calculation { return }
            let pattern = self.pattern, withCompanions = self.withCompanions
            await inBackground { run.prepare(pattern, withCompanions: withCompanions) }
            if number == self.calculation && run === self.run { self.list = run.state.value }
        }
    }

    func setCompanions(_ isOn: Bool) {
        withCompanions = isOn
        calculate()
    }

    /// Takes over what the user types.
    func type(_ text: String) {
        if text == pattern { return }
        pattern = text
        calculate(waits: true)
    }

    func choose(_ preset: PatternPreset) { set(preset.pattern) }

    private func set(_ text: String, cursor: Int? = nil) {
        selection = NSRange(location: cursor ?? text.utf16.count, length: 0)
        type(text)
    }

    /// Puts a field where the cursor is, or takes it out of the pattern.
    func toggle(_ field: PatternField) {
        if pattern.contains(field.token) { return set(NamePattern.remove(pattern, field)) }
        let length = pattern.utf16.count
        let start = min(selection.location, length), end = min(NSMaxRange(selection), length)
        let (text, cursor) = NamePattern.add(pattern, field, start: start, end: end)
        set(text, cursor: cursor)
    }

    func choose(_ row: RenameRow, _ isIncluded: Bool) { change { $0.choose(row, isIncluded) } }

    func chooseAllOrNone() { change { $0.chooseAllOrNone() } }

    private func change(_ action: @escaping (RenameRun) -> Void) {
        guard let run else { return }
        launch {
            await inBackground { action(run) }
            if run === self.run { self.list = run.state.value }
        }
    }

    // Renaming

    func rename() {
        guard let run, isFree() else { return }
        let address = folder.address, history = history
        AppHost.shared.settings.setValue(Self.patternKey, pattern)
        launch {
            await self.perform(t("Renaming")) { operation in
                let end = run.run(history, address, operation)
                return ToolResult(end.text, state: end.isWarning ? .warning : .good)
            }
            if run === self.run { self.list = run.state.value }
            await self.countSteps()
        }
    }

    func undo() {
        guard isFree() else { return }
        let history = history
        launch {
            await self.perform(t("Undoing the last run")) { operation in
                let end = try history.undo(Bookmarks.folder(history.address), operation)
                return ToolResult(end.text, state: end.isWarning ? .warning : .good)
            }
            await self.countSteps()
            if self.list != nil { await self.readFolder(keepsResult: true) }
        }
    }
}

/// The lists with the titles of PS1 and PS2 games and the Redump names.
@MainActor
enum TitleLists {
    /// The app reads them right after its start. Backups that are read before would only have the names of their files.
    static func wait() async {
        for _ in 0..<200 where !AppHost.shared.dataFiles.isLoaded { try? await Task.sleep(for: .milliseconds(50)) }
    }
}
