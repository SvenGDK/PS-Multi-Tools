import SwiftUI

/// Base of the tools for disc images and archives: reads details in the background, asks before it replaces files and leaves nothing behind after a failure.
@MainActor @Observable
class DiscTool: Tool {
    private var reading: Operation?
    private var isStarting = false

    /// Name of the folder for the results. It is the same in all languages.
    var folderName: String { "Disc images" }

    /// True while the app reads details of the chosen file.
    var isReading: Bool { reading != nil }

    /// True while a job runs or its questions are open. The user cannot change inputs then.
    var isLocked: Bool { isBusy || isStarting }

    /// Reads details of a chosen file without a progress card. Only the last call counts: it cancels an earlier one and drops its result.
    /// - Parameter work: Runs on a worker thread. It must not read properties of the tool.
    func read<T>(_ work: @escaping (Operation) throws -> T, onEnd: @escaping @MainActor (Result<T, Error>) -> Void) {
        stopReading()
        let operation = Operation()
        reading = operation
        Task {
            let result = await inBackground { Result { try work(operation) } }
            if reading !== operation { return }
            reading = nil
            onEnd(result)
        }
    }

    func stopReading() {
        reading?.cancel()
        reading = nil
    }

    /// Result and log of the last job do not belong to the next file.
    func clearJob() {
        if isBusy { return }
        result = nil
        log.clear()
    }

    /// Runs the questions before a job and the job itself. A second tap on the button does nothing.
    func start(_ block: @escaping @MainActor () async throws -> Void) {
        if isLocked { return }
        isStarting = true
        clearJob()
        launch { [self] in
            defer { isStarting = false }
            do { try await block() } catch let error as UserException { showError(error) }
        }
    }

    /// The folder for the results, nil when it does not exist yet.
    func findTarget() async throws -> StorageFolder? {
        let output = AppHost.shared.output, name = folderName
        return try await inBackgroundThrowing { try output.open().find(name) as? StorageFolder }
    }

    /// Runs a job of the core and shows its outcome.
    /// - Parameter actions: Buttons below the result.
    @discardableResult
    func run(
        _ title: String, kind: JobKind = .work, actions: @escaping (JobOutcome) -> [ResultAction] = { _ in [] }, work: @escaping (Operation) throws -> JobOutcome
    ) async -> ToolResult? {
        await perform(title, kind: kind) { operation in
            let outcome = try work(operation)
            let state: ResultState = outcome.isError ? .bad : outcome.isWarning ? .warning : .good
            return ToolResult(outcome.message, state: state, files: outcome.files.map { ($0 as? JobFolder)?.target ?? $0 }, actions: actions(outcome))
        }
    }

    /// Like ``run`` for jobs that write into the folder for results. Deletes the new files again when the job fails or the user cancels it.
    @discardableResult
    func write(
        _ title: String, kind: JobKind = .work, actions: @escaping (JobOutcome) -> [ResultAction] = { _ in [] }, work: @escaping (Operation, JobFolder) throws -> JobOutcome
    ) async -> ToolResult? {
        let output = AppHost.shared.output, name = folderName
        return await run(title, kind: kind, actions: actions) { operation in try JobFolder(output.open()).orNothing { try work(operation, $0.shared(name)) } }
    }

    /// Gives the name for a new file, which can be another one when the user keeps an existing file. Nil when the user cancels.
    /// - Parameters:
    ///   - find: The existing file that is in the way.
    ///   - free: Another name for the new file.
    func chooseName(_ name: String, find: ((StorageFolder) throws -> StorageEntry?)? = nil, free: ((StorageFolder) throws -> String)? = nil) async throws -> String? {
        let target = try await findTarget()
        return await AppHost.shared.dialogs.nameFor(target, name, find: find, free: free)
    }
}

/// A folder that remembers what a job creates in it.
final class JobFolder: StorageFolder, @unchecked Sendable {
    private struct Record {
        /// The new files and folders. The content of a new folder is not part of the list.
        var made: [StorageEntry] = []
        /// New folders that other jobs can use, too.
        var shared: [StorageFolder] = []
        var files = 0
    }

    let target: StorageFolder
    private let record: Atomic<Record>
    /// True for a folder that the job has created.
    private let isNew: Bool

    private init(_ target: StorageFolder, _ record: Atomic<Record>, _ isNew: Bool) {
        self.target = target
        self.record = record
        self.isNew = isNew
    }

    convenience init(_ target: StorageFolder) { self.init(target, Atomic(Record()), false) }

    /// Number of files that are complete.
    var fileCount: Int { record.value.files }

    var name: String { target.name }

    var modified: Int { target.modified }

    var location: String { target.location }

    var identity: String { target.identity }

    var free: Int? { target.free }

    func list() throws -> [StorageEntry] { try target.list() }

    func find(_ name: String) throws -> StorageEntry? { try target.find(name) }

    func rename(_ name: String) throws -> StorageEntry { try target.rename(name) }

    func delete() throws { try target.delete() }

    func folder(_ name: String) throws -> StorageFolder { try below(name) }

    /// The folder for the results of several tools. Another job may write into it at the same time, so each file in it counts on its own.
    func shared(_ name: String) throws -> JobFolder {
        let isMissing = try !exists(name)
        let child = try target.folder(name)
        if isMissing { record.run { $0.shared.append(child) } }
        return JobFolder(child, record, false)
    }

    /// The folder with this name. It has the same record.
    func below(_ name: String) throws -> JobFolder {
        let isMissing = try !isNew && !exists(name)
        let child = try target.folder(name)
        if isMissing { record.run { $0.made.append(child) } }
        return JobFolder(child, record, isNew || isMissing)
    }

    func create(_ name: String) throws -> PendingFile {
        // A new folder goes as a whole. A file that replaces another one stays, because nothing brings the older one back.
        let isKept = try isNew || exists(name)
        return RecordedFile(try target.create(name)) { [record] file in
            record.run {
                $0.files += 1
                if !isKept { $0.made.append(file) }
            }
        }
    }

    /// ``find`` reads the complete folder when nothing has exactly this name. That would take very long for archives with many files.
    private func exists(_ name: String) throws -> Bool {
        if let folder = target as? DiskFolder { return access(folder.path + "/" + name, F_OK) == 0 }
        return try target.find(name) != nil
    }

    /// Deletes the new files and folders. A folder for several tools stays when something else is in it.
    func undo() {
        let record = record.value
        for entry in record.made.reversed() { quietly { try entry.delete() } }
        for folder in record.shared {
            if let folder = folder as? DiskFolder { rmdir(folder.path) } else { quietly { if try folder.list().isEmpty { try folder.delete() } } }
        }
    }

    /// Runs a job that writes into this folder. When it fails, it leaves nothing behind.
    func orNothing<T>(_ block: (JobFolder) throws -> T) throws -> T {
        do {
            return try block(self)
        } catch {
            undo()
            throw error
        }
    }
}

/// A file in work that tells when it is complete.
private final class RecordedFile: PendingFile {
    private let file: PendingFile
    private let onCommit: (StorageFile) -> Void

    init(_ file: PendingFile, onCommit: @escaping (StorageFile) -> Void) {
        self.file = file
        self.onCommit = onCommit
    }

    var target: RandomTarget { file.target }

    func commit() throws -> StorageFile {
        let done = try file.commit()
        onCommit(done)
        return done
    }

    func close() { file.close() }
}

/// Finds out whether the app can see the files next to a chosen one. iOS gives it a single file and nothing around it, unless the user has opened a folder.
@MainActor
enum OpenFolders {
    /// The folders that the user has opened since the start of the app. Their other images need no question any more.
    private static var opened: [DiskFolder] = []

    /// The folder of a file, nil when the app has no access to it.
    static func folderOf(_ file: StorageFile) -> StorageFolder? {
        // The app only has a normal file from its own folders and from folders that the user has opened.
        if let file = file as? DiskFile { return DiskFolder(file.path.substringBeforeLast("/"), access: file.access) }
        for folder in opened { if let place = placeOf(file, in: folder) { return place } }
        return nil
    }

    /// Remembers a folder that the user has opened.
    static func add(_ folder: StorageFolder) {
        guard let folder = folder as? DiskFolder else { return }
        opened.removeAll { $0.path == folder.path }
        opened.insert(folder, at: 0)
    }

    /// Where the files next to a file are, after the user has opened a folder for them: the folder of the file, also when the user has opened one further up. When the file
    /// is somewhere else, the opened folder itself.
    static func open(_ folder: StorageFolder, for file: StorageFile?) -> StorageFolder {
        add(folder)
        guard let folder = folder as? DiskFolder, let file else { return folder }
        return placeOf(file, in: folder) ?? folder
    }

    private static func placeOf(_ file: StorageFile, in folder: DiskFolder) -> DiskFolder? {
        let place = AppFolders.clean(file.identity).substringBeforeLast("/"), start = AppFolders.clean(folder.path)
        return place == start || place.hasPrefix(start + "/") ? DiskFolder(folder.path + place.dropFirst(start.count), access: folder.access) : nil
    }
}

/// A chosen file with the files that belong to it. Some of them may be missing at first, see ``OpenFolders``.
@MainActor @Observable
final class DiscSource {
    private(set) var file: StorageFile?
    /// Files that the user has chosen together with it or added later.
    private(set) var others: [StorageFile] = []
    /// The folder of the file, nil when the app cannot look into it.
    private(set) var folder: StorageFolder?
    private(set) var error: String?
    private(set) var missing: MissingFilesException?
    /// Changes when the user has to do something at the field. The page scrolls to it.
    private(set) var calls = 0

    /// A new object each time, because the files may have changed since the last look.
    var near: Neighbours { Neighbours(folder: folder, files: others) }

    func set(_ file: StorageFile?, _ others: [StorageFile] = []) {
        self.file = file
        self.others = others
        folder = file.flatMap(OpenFolders.folderOf)
        error = nil
        missing = nil
    }

    func add(_ files: [StorageFile]) {
        others = others.filter { old in !files.contains { $0.name == old.name } } + files
        missing = nil
    }

    func use(_ folder: StorageFolder) {
        self.folder = OpenFolders.open(folder, for: file)
        missing = nil
    }

    /// Shows why the file cannot be used. Files that are missing can still come.
    func refuse(_ error: Error) {
        if let error = error as? MissingFilesException { missing = error } else { self.error = describe(error) }
        calls += 1
    }

    /// The file, or nil without one or when files next to it are missing. Then the page shows what to do.
    func require() -> StorageFile? {
        if file == nil { error = t("Choose a file.") }
        if file != nil && missing == nil { return file }
        calls += 1
        return nil
    }
}

/// The name of a new file. The page suggests one for every source, and the user can change it.
@MainActor @Observable
final class NameState {
    private(set) var text = ""
    private(set) var error: String?

    func set(_ name: String) {
        text = name
        error = nil
    }

    /// The name with one of the endings, nil when it is empty. A name without any of them gets the first one.
    func find(_ endings: [String]) -> String? {
        let name = FileNames.clean(text, fallback: "")
        if name.isEmpty || endings.contains(where: { name.equalsIgnoreCase($0) }) { return nil }
        return endings.contains { name.hasSuffixIgnoreCase($0) } ? name : name + endings[0]
    }

    /// Like ``find``, but an empty name gets an error at the field.
    func require(_ endings: String...) -> String? { require(endings) }

    func require(_ endings: [String]) -> String? {
        let name = find(endings)
        if name == nil { error = t("Enter a name.") }
        return name
    }
}
