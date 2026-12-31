import SwiftUI

/// Patches decrypted libraries with BPS files, creates such files and has the libc patch for firmware 6.xx.
@Observable
final class LibraryPatchTool: Tool {
    enum Work: CaseIterable {
        case apply, libc, create

        var label: String {
            switch self {
            case .apply: t("Apply a patch")
            case .libc: t("libc patch for 6.xx")
            case .create: t("Create a patch")
            }
        }
    }

    /// Size and checksums of the chosen library.
    struct Facts {
        let size: Int
        let sums: FileChecksums
    }

    /// Folder for the results below the output folder.
    private nonisolated static let folderName = "Patched libraries"

    private(set) var work = Work.apply
    @ObservationIgnored let library = FileState()
    @ObservationIgnored let patch = FileState()
    @ObservationIgnored let changed = FileState()
    /// Where the patched library goes. Without a choice this is a folder of the app.
    @ObservationIgnored let folder = FolderState()
    var keepsOriginal = true
    var name = ""
    /// Nil until the app has read the library.
    private(set) var facts: Facts?
    @ObservationIgnored private var reading: Operation?
    /// The chosen patch, nil until the app has read it.
    private(set) var opened: BpsPatch?

    override var page: AnyView { AnyView(LibraryPatchPage(tool: self)) }

    /// Whether the patch is made for the library. Nil while one of the files is missing.
    var fits: Bool? {
        guard let opened, let facts else { return nil }
        return facts.size == opened.sourceSize && facts.sums.crc32 == opened.sourceCrc
    }

    var usualFolder: String { AppHost.shared.output.label + "/" + Self.folderName }

    override func open(_ files: [StorageEntry]) {
        if !isFree() { return }
        forget()
        for file in files.onlyFiles {
            if FileNames.ending(file.name) == ".bps" {
                work = .apply
                patch.set(file)
                readPatch(file)
            } else {
                library.set(file)
                readLibrary(file)
            }
        }
    }

    func choose(_ value: Work) {
        if value == work { return }
        work = value
        forget()
    }

    /// The last result says nothing about files that the user chooses now.
    func forget() {
        result = nil
        log.clear()
    }

    func readLibrary(_ file: StorageFile) {
        reading?.cancel()
        let operation = Operation()
        reading = operation
        facts = nil
        name = FileNames.stem(file.name) + ".bps"
        launch { [self] in
            do {
                let found = try await inBackgroundThrowing {
                    try LibraryPatcher.check(file)
                    return Facts(size: file.size, sums: try use(file.open()) { try FileChecksums.of($0, operation) })
                }
                if library.file === file { facts = found }
            } catch is CancellationException {
                // The user has chosen another file.
            } catch {
                if library.file === file { library.error = describe(error) }
            }
        }
    }

    func readPatch(_ file: StorageFile) {
        opened = nil
        launch { [self] in
            do {
                let read = try await inBackgroundThrowing { try BpsPatch.open(file) }
                if patch.file === file { opened = read }
            } catch {
                if patch.file === file { patch.error = describe(error) }
            }
        }
    }

    func start() {
        if !isFree() { return }
        let library = library.require()
        let second = switch work {
        case .apply: patch.require()
        case .create: changed.require()
        case .libc: library
        }
        guard let library, let second else { return }
        launch { [self] in if work == .create { await createPatch(library, second) } else { await applyPatch(library, work == .apply ? second : nil) } }
    }

    /// - Parameter patch: Nil for the libc patch.
    private func applyPatch(_ library: StorageFile, _ patch: StorageFile?) async {
        let chosen = folder.folder, isWrong = fits == false, keeps = keepsOriginal && chosen != nil
        let output = AppHost.shared.output, dialogs = AppHost.shared.dialogs
        let replaced = Atomic<StorageFile?>(nil)
        await perform(t("Patching the library")) { operation in
            try LibraryPatcher.check(library)
            let target = try chosen ?? output.open().folder(Self.folderName)
            let isOwnFolder = try Self.contains(target, library, operation)
            // The app can replace the library itself without a question when it keeps a copy. Without a match, it replaces nothing.
            let isUseless = try patch == nil ? use(library.open()) { try LibcPatch.isApplied($0, operation: operation) } : isWrong
            let name = try isUseless || isOwnFolder && keeps ? library.name : Self.freeName(dialogs, target, library.name, operation)
            let isSame = name == library.name
            let source = isSame ? library : NamedFile(library, name)
            let outcome = try patch.map { try LibraryPatcher.applyPatch(source, $0, target, keeps && isSame, operation) } ?? LibraryPatcher.applyLibcPatch(source, target, keeps && isSame, operation)
            if isOwnFolder && isSame { replaced.value = outcome.files.onlyFiles.first }
            return ToolResult(outcome)
        }
        // The patched library has taken the place of the chosen one, and a patch only fits once.
        if let new = replaced.value {
            self.library.set(new)
            readLibrary(new)
            self.patch.set(nil)
            opened = nil
        }
    }

    private func createPatch(_ original: StorageFile, _ changed: StorageFile) async {
        let wanted = (FileNames.clean(name.trim(), fallback: "").removeSuffix(".bps").nilIfEmpty ?? FileNames.stem(original.name)) + ".bps"
        let output = AppHost.shared.output, dialogs = AppHost.shared.dialogs
        await perform(t("Creating the patch")) { operation in
            let target = try output.open().folder(Self.folderName)
            return ToolResult(try LibraryPatcher.createPatch(original, changed, target, Self.freeName(dialogs, target, wanted, operation), operation))
        }
    }

    /// Asks when the folder has a file with this name.
    private nonisolated static func freeName(_ dialogs: Dialogs, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> String {
        guard let name = try dialogs.ask(operation, { await $0.nameFor(folder, name) }) else { throw CancellationException() }
        return name
    }

    /// True when the folder has the library itself, and not only a file with the same name.
    private nonisolated static func contains(_ folder: StorageFolder, _ library: StorageFile, _ operation: Operation) throws -> Bool {
        func sumOf(_ file: StorageFile) throws -> String { try use(file.open()) { try FileChecksums.of($0, operation).sha1 } }
        guard let known = try folder.find(library.name) as? StorageFile, known.size == library.size else { return false }
        return try sumOf(known) == sumOf(library)
    }
}

private struct LibraryPatchPage: View {
    let tool: LibraryPatchTool

    var body: some View {
        FormPage(tool) {
            AppCard {
                ChipChoice(selected: Binding { tool.work } set: { tool.choose($0) }, choices: LibraryPatchTool.Work.allCases, enabled: !tool.isBusy) { $0.label }
                if tool.work == .libc { Hint(t("Replaces a function in the libc.prx of a game. Firmware 6.xx does not have this function.")) }
            }
            PatchFilesCard(tool: tool)
        } second: {
            PatchTarget(tool: tool)
        }
    }
}

private struct PatchFilesCard: View {
    let tool: LibraryPatchTool

    var body: some View {
        let isEnabled = !tool.isBusy
        CardSection(t("Files")) {
            FileInput(tool.work == .create ? t("Original library") : t("Decrypted library"), tool.library, help: t("Signed libraries have to be decrypted on the console first."), enabled: isEnabled) { file in
                tool.forget()
                if let file { tool.readLibrary(file) }
            }
            if let sums = tool.facts?.sums { DetailList(rows: [DetailRow(label: "CRC-32", value: sums.crc32Text), DetailRow(label: "MD5", value: sums.md5), DetailRow(label: "SHA-1", value: sums.sha1)]) }
            if tool.work == .create { FileInput(t("Changed library"), tool.changed, enabled: isEnabled) { _ in tool.forget() } }
            if tool.work == .apply {
                FileInput(t("BPS patch"), tool.patch, enabled: isEnabled) { file in
                    tool.forget()
                    if let file { tool.readPatch(file) }
                }
                if let patch = tool.opened {
                    DetailList(rows: [DetailRow(label: t("Made for"), value: t("a file with {0} bytes and CRC-32 {1}", Texts.number(patch.sourceSize), BpsPatch.crcText(patch.sourceCrc)))])
                    if let fits = tool.fits {
                        if fits { Notice(t("The patch fits this library."), .circleCheck, palette.ok, palette.okSoft) } else { WarningNotice(t("The patch is made for another file.")) }
                    }
                }
            }
        }
    }
}

private struct PatchTarget: View {
    @Bindable var tool: LibraryPatchTool

    var body: some View {
        let isEnabled = !tool.isBusy
        CardSection(t("Result")) {
            if tool.work == .create {
                TextInput(t("Save the patch as"), text: $tool.name, help: tool.usualFolder, enabled: isEnabled, isCode: true)
                PrimaryButton(t("Create patch"), icon: .puzzle, enabled: isEnabled, isWide: true) { tool.start() }
            } else {
                let hasFolder = tool.folder.folder != nil
                FolderInput(t("Save the patched library to"), tool.folder, help: hasFolder ? "" : t("Empty: the folder {0} is used.", tool.usualFolder), enabled: isEnabled, canClear: hasFolder)
                // The result replaces a library in the folder of a game. The folder of the app has no original.
                if hasFolder { SwitchRow(t("Keep the original as name_unpatched.bak"), isOn: $tool.keepsOriginal, enabled: isEnabled) }
                PrimaryButton(t("Apply patch"), icon: .puzzle, enabled: isEnabled, isWide: true) { tool.start() }
            }
        }
    }
}

/// A file under another name, because the patcher names its result like the library.
private final class NamedFile: StorageFile {
    private let file: StorageFile
    let name: String

    init(_ file: StorageFile, _ name: String) {
        self.file = file
        self.name = name
    }

    var size: Int { file.size }
    var modified: Int { file.modified }
    var location: String { file.location }
    var identity: String { file.identity }
    var isLocked: Bool { file.isLocked }

    func open() throws -> RandomSource { try file.open() }

    func edit() throws -> RandomTarget { try file.edit() }

    func replace(_ data: [UInt8]) throws { try file.replace(data) }

    func rename(_ name: String) throws -> StorageEntry { try file.rename(name) }

    func delete() throws { try file.delete() }
}
