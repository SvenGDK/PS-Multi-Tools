import SwiftUI

/// Folder for the results of the package tools, below the folder of the app.
let packages = "Packages"

/// The tool that sends packages to a console.
let sender = "ps5.pkg-sender"

/// The tool for PARAM.SFO files.
let sfoEditor = "sfo.editor"

/// The folder "Packages". It is created when it is missing. Runs on a worker thread.
/// - Parameter output: `AppHost.shared.output`, read on the main thread.
func packagesFolder(_ output: OutputFolder) throws -> StorageFolder { try output.open().folder(packages) }

/// The name of a package without the number of its part, for a folder with its content.
func folderNameOf(_ file: String) -> String { FileNames.clean(FileNames.stem(file).removeSuffix("_sc").removeSuffix("_0")) }

/// The place of a file of a package in its folder, with names that every file system accepts.
func placeOf(_ name: String) throws -> String { try FileNames.partsInside(name).joined(separator: "/") }

/// A button of a result that opens another tool with files. Nil when the app does not have this tool. Works on every thread.
/// - Parameter icon: Nil for the icon of the tool.
func nextStep(_ toolId: String, _ label: String, _ files: [StorageEntry], icon: AppIcon? = nil) -> ResultAction? {
    guard let own = onMainThread({ AppHost.shared.tools.find(toolId)?.icon }) else { return nil }
    return ResultAction(label: label, icon: icon ?? own) { AppHost.shared.openTool(toolId, files) }
}

private func onMainThread<T: Sendable>(_ read: @MainActor () -> T) -> T {
    Thread.isMainThread ? MainActor.assumeIsolated(read) : DispatchQueue.main.sync { MainActor.assumeIsolated(read) }
}

/// The report of a check as result of a job.
func resultOf(_ report: CheckReport, _ actions: [ResultAction]) -> ToolResult {
    ToolResult(report.summary, state: stateOf(report.state), lines: report.lines.map { ResultLine(state: stateOf($0.state), text: $0.name, detail: $0.text) }, actions: actions)
}

private func stateOf(_ state: CheckState) -> ResultState {
    switch state {
    case .right: .good
    case .warning: .warning
    case .wrong: .bad
    case .unknown: .unknown
    }
}

/// Runs work for the page itself, without lines in the log. The log is for the jobs of the user.
func readQuietly<T>(_ operation: Operation, _ work: (Operation) throws -> T) throws -> T {
    let quiet = Operation()
    return try operation.guarded(CloseAction { quiet.cancel() }) { _ in try work(quiet) }
}

/// Common parts of the tools that read packages and write into the folder "Packages".
class PackageTool: Tool {
    /// The files of one job have the same owner, so not every file needs a check.
    private nonisolated static let mostChecks = 5000

    /// Files that are in the way of new ones.
    struct Taken {
        let title: String
        let question: String
        /// True when the app cannot replace them, for example on a drive with write protection.
        let isLocked: Bool
        /// Name of a new folder.
        let free: String
    }

    /// Why the last job has failed, for the place on the page that it belongs to. The panel does not repeat it.
    func takeError() -> String? {
        let message = job?.state == .failed ? result?.message : nil
        result = nil
        log.clear()
        return message
    }

    /// The name of the folder for new files: `name`, or a free one when the old files stay. Nil when the user cancels.
    /// - Parameter find: Looks for files in the way. Runs on a worker thread.
    func folderFor(_ name: String, _ find: @escaping (Operation) throws -> Taken?) async -> String? {
        guard let found = await load(t("Reading the folder"), work: { [try find($0)] }) else { return nil }
        guard let taken = found[0] else { return name }
        if taken.isLocked { return taken.free }
        switch await AppHost.shared.dialogs.askToReplace(taken.title, taken.question, free: taken.free) {
        case .replace: return name
        case .keepBoth: return taken.free
        case nil: return nil
        }
    }

    /// The folder below "Packages" for files of a package.
    /// - Parameters:
    ///   - files: The paths of the new files.
    ///   - isAll: True for the complete content of a package, which does not belong between other files.
    func folderFor(_ name: String, _ files: [String], isAll: Bool) async -> String? {
        let output = AppHost.shared.output
        return await folderFor(name) { operation in
            guard let packages = try output.find()?.find(packages) as? StorageFolder, let old = try packages.find(name) else { return nil }
            return try Self.findTaken(old, files, isAll, operation) { try packages.uniqueName(name, isFolder: true) }
        }
    }

    private nonisolated static func findTaken(_ old: StorageEntry, _ files: [String], _ isAll: Bool, _ operation: Operation, _ free: () throws -> String) throws -> Taken? {
        guard let old = old as? StorageFolder, !hasLocked(old, files) else { return Taken(title: "", question: "", isLocked: true, free: try free()) }
        if isAll {
            if try !isFilled(old, operation) { return nil }
            let question = t("{0} already contains files. New files are added. Files with the same name are replaced.", old.location)
            return Taken(title: t("Folder is not empty"), question: question, isLocked: false, free: try free())
        }
        // One look at the whole folder. A search for each file would take minutes with a hundred thousand files.
        let wanted = Set(try files.map { try placeOf($0).lowercased() })
        var count = 0
        try old.visit(operation) { path, _ in
            if wanted.contains(path.lowercased()) { count += 1 }
            return true
        }
        if count == 0 { return nil }
        let question = t(count, "{0} of the files is already in {1}. Replace it?", "{0} of the files are already in {1}. Replace them?", count, old.location)
        return Taken(title: t("Replace files"), question: question, isLocked: false, free: try free())
    }

    /// True when the folder has files with these names that the app cannot replace.
    private nonisolated static func hasLocked(_ folder: StorageFolder, _ files: [String]) -> Bool {
        guard let folder = folder as? DiskFolder else { return false }
        return files.prefix(mostChecks).contains { file in (try? placeOf(file)).map { DiskFile(folder.path + "/" + $0).isLocked } ?? false }
    }

    /// True when there is a file in the folder or below it.
    nonisolated static func isFilled(_ folder: StorageFolder, _ operation: Operation) throws -> Bool {
        try !folder.visit(operation) { _, entry in !(entry is StorageFile) }
    }

    /// The name for a new package in the folder "Packages". Nil when the user cancels.
    func packageName(_ name: String) async -> String? {
        let output = AppHost.shared.output
        return await newName(name) { try output.find()?.find(packages) as? StorageFolder }
    }

    /// The name for a new file. The user decides about another file with this name, only one with the same content needs no question.
    /// - Parameter data: The content when it is known already.
    private func newName(_ name: String, data: [UInt8]? = nil, _ folder: @escaping () throws -> StorageFolder?) async -> String? {
        do {
            let place = try await inBackgroundThrowing { try folder() }
            return await AppHost.shared.dialogs.nameFor(place, name, find: { place in
                guard let old = try place.find(name) else { return nil }
                return data.map { Self.has(old, $0) } == true ? nil : old
            })
        } catch {
            showError(error)
            return nil
        }
    }

    /// Saves a small file that the page has already into the folder of a package.
    func saveSmall(_ folder: String, _ name: String, _ data: [UInt8], _ title: String, actions: @escaping (StorageFile) -> [ResultAction] = { _ in [] }) async {
        let output = AppHost.shared.output
        guard let free = await newName(name, data: data, { try output.find()?.at(packages + "/" + folder) as? StorageFolder }) else { return }
        await perform(title, kind: .short) { _ in
            let file = try packagesFolder(output).folder(folder).write(free, data)
            return ToolResult(t("{0} was saved.", free), files: [file], actions: actions(file))
        }
    }

    /// True for a file with this content that the app can replace.
    nonisolated static func has(_ entry: StorageEntry, _ data: [UInt8]) -> Bool {
        guard let file = entry as? StorageFile, !file.isLocked, file.size == data.count else { return false }
        return (try? file.readAll()) == data
    }
}
