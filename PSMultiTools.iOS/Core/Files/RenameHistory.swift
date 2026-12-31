import Foundation

/// What an undo has done. `text` says it to the user, `problems` name the entries that keep their new names.
struct UndoResult {
    let undone: Int
    let problems: [String]
    let isCancelled: Bool

    var isWarning: Bool { isCancelled || !problems.isEmpty }

    var text: String {
        Texts.sentences(
            isCancelled ? t("Canceled.") : nil,
            t(undone, "{0} entry has its old name again.", "{0} entries have their old names again.", undone),
            problems.isEmpty ? nil : t(problems.count, "{0} entry could not be changed. See the log.", "{0} entries could not be changed. See the log.", problems.count)
        )
    }
}

/// One step of a run: a new name, or the old content of a CUE sheet that was changed.
struct HistoryStep {
    /// Number of the entry in the run. An entry can have several files.
    let entry: Int
    /// Present path below the chosen folder.
    let to: String
    /// Old path, nil for a changed content.
    let from: String?
    /// Old content of the file.
    let content: [UInt8]?
}

/// Notes every rename of the last run in a file, so it can be undone, also after a restart of the app.
/// All paths begin in the folder that the user had chosen, because iOS gives an app no other way to a file.
final class RenameHistory {
    private static let fileName = "rename-history.jsonl"

    private let folder: StorageFolder

    /// - Parameter folder: A folder of the app itself.
    init(folder: StorageFolder) { self.folder = folder }

    /// Number of renamed entries that can be undone. Reads the file.
    var count: Int { (try? readSteps()).map { Set($0.map(\.entry)).count } ?? 0 }

    /// What the app needs to open the folder of the last run again. "" without a run.
    var address: String { (try? readLines())?.first.flatMap(JsonText.objectOf)?.text("address") ?? "" }

    /// Gives everything its old name again. Entries that cannot be undone, for example because the old name is taken, stay in the history.
    /// - Parameter root: The folder of the last run, see ``address``.
    func undo(_ root: StorageFolder, _ operation: Operation) throws -> UndoResult {
        // The last entry comes first, because it may have got a name that an earlier one gave up.
        let entries: [[HistoryStep]] = try readSteps().groupedBy(\.entry).map(\.values).reversed()
        let oldAddress = address
        var folders: [String: KnownFolder] = [:]
        var problems: [String] = []
        var kept: [[HistoryStep]] = []
        var next = 0

        func folderAt(_ path: String) throws -> KnownFolder {
            if let known = folders[path] { return known }
            guard let found = try root.at(path) as? StorageFolder else { throw UserException(t("The folder {0} does not exist.", path)) }
            let folder = KnownFolder(folder: found, path: path, entries: try found.list())
            folders[path] = folder
            return folder
        }

        do {
            while next < entries.count {
                let steps = entries[next]
                let name = steps[steps.count - 1].to
                try operation.report(next, entries.count, text: Self.nameOf(name))
                do {
                    try undoEntry(steps, operation, folderAt)
                } catch {
                    let problem = Texts.titled(name, describe(error))
                    problems.append(problem)
                    operation.log(problem)
                    kept.append(steps)
                }
                next += 1
            }
            try operation.report(1, 1)
        } catch {
            // Only cancelling leads here. The other entries can still be undone.
        }
        kept += entries[next...]
        if kept.isEmpty {
            try folder.find(Self.fileName)?.delete()
        } else {
            try folder.write(Self.fileName, (Self.headerOf(oldAddress) + kept.reversed().joined().map(Self.lineOf).joined()).utf8Bytes)
        }
        return UndoResult(undone: next - problems.count, problems: problems, isCancelled: next < entries.count)
    }

    private func undoEntry(_ steps: [HistoryStep], _ operation: Operation, _ folderAt: (String) throws -> KnownFolder) throws {
        var moves: [Move] = []
        for step in steps.reversed() {
            guard let from = step.from else { continue }
            moves.append(Move(place: try folderAt(Self.folderOf(step.to)), from: Self.nameOf(step.to), to: Self.nameOf(from)))
        }
        try RenameRun.moveAll(moves, operation) {
            guard let changed = steps.first(where: { $0.content != nil }), let content = changed.content else { return }
            // The changed file has its old name when its old content is written.
            let place = try folderAt(Self.folderOf(changed.to))
            let name = Self.nameOf(changed.to)
            let old = moves.first { $0.place === place && $0.from == name }?.to ?? name
            guard let file = place.find(old) as? StorageFile else { throw UserException(t("{0} does not exist.", old)) }
            try file.replace(content)
        }
        for move in moves { operation.log(move.place.pathOf(move.from) + " -> " + move.to) }
    }

    /// Starts a new history. The old one is replaced.
    func begin(_ address: String) throws -> Notes { try Notes(folder.write(Self.fileName, Self.headerOf(address).utf8Bytes).edit()) }

    /// The open history of a run. Every entry is on the drive at once, so nothing is lost when the system ends the app in the middle of a run.
    final class Notes: Closeable {
        private let file: RandomTarget
        private var end: Int

        init(_ file: RandomTarget) {
            self.file = file
            end = file.size
        }

        /// Adds all steps of an entry, or nothing when that fails.
        func add(_ steps: [HistoryStep]) throws {
            let lines = steps.map(RenameHistory.lineOf).joined().utf8Bytes
            do {
                try file.write(end, lines)
                end += lines.count
            } catch {
                quietly { try file.truncate(end) }
                throw error
            }
        }

        func close() { file.close() }
    }

    private func readLines() throws -> [String] {
        guard let file = try folder.find(Self.fileName) as? StorageFile else { return [] }
        return String(decoding: try file.readAll(), as: UTF8.self).components(separatedBy: "\n").filter { !$0.isEmpty }
    }

    private func readSteps() throws -> [HistoryStep] {
        var steps: [HistoryStep] = []
        for line in try readLines().dropFirst() {
            // The last line is incomplete when the app was closed in the middle of a run.
            guard let values = JsonText.objectOf(line), let entry = values.int("entry"), let to = values.text("to").nilIfEmpty else { break }
            var content: [UInt8]?
            if values["content"] != nil {
                guard let data = Data(base64Encoded: values.text("content")) else { break }
                content = Array(data)
            }
            steps.append(HistoryStep(entry: entry, to: to, from: values.text("from").nilIfEmpty, content: content))
        }
        return steps
    }

    /// The button that undoes the last run.
    static func buttonText(_ count: Int) -> String { count > 0 ? t("Undo last run ({0})", count) : t("Undo last run") }

    private static func nameOf(_ path: String) -> String { path.substringAfterLast("/") }

    private static func folderOf(_ path: String) -> String { path.substringBeforeLast("/", "") }

    private static func headerOf(_ address: String) -> String { Json.object(["address": .text(address)]).written + "\n" }

    private static func lineOf(_ step: HistoryStep) -> String {
        var line: JsonObject = ["entry": .number(step.entry), "to": .text(step.to)]
        if let from = step.from { line["from"] = .text(from) }
        if let content = step.content { line["content"] = .text(Data(content).base64EncodedString()) }
        return Json.object(line).written + "\n"
    }
}
