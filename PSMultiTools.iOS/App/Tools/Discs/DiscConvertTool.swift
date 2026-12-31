import SwiftUI

/// Converts BIN/CUE dumps: tracks to ISO and WAV, all tracks into one BIN and back, TOC for the PS4.
@MainActor @Observable
final class DiscConvertTool: DiscTool {
    /// A disc image of the list.
    struct Disc: Identifiable {
        let file: StorageFile
        /// The folder of the file, nil when the app cannot look into it.
        let folder: StorageFolder?
        /// Files that the user has chosen with it.
        let others: [StorageFile]
        let near: Neighbours
        /// Nil when the app could not read it, then `problem` says why.
        let sheet: CueSheet?
        let problem: Error?
        /// Size of all its files.
        let size: Int

        /// A chosen file and the same file in a folder that the user has opened are one disc image.
        var id: String { AppFolders.clean(file.identity) }

        var missing: MissingFilesException? { problem as? MissingFilesException }
    }

    private(set) var discs: [Disc] = []
    private(set) var task = DiscConvertTask.export
    var data = DataTrackOutput.iso
    var audio = AudioTrackOutput.wave
    private(set) var error: String?
    /// Changes when the user has to do something at the list. The page scrolls to it.
    private(set) var calls = 0
    /// The user has started the conversion before all files were there.
    private var isWaiting = false

    override var page: AnyView { AnyView(DiscConvertPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        if !isFree() { return }
        // Images of a finished conversion make room for the new ones.
        if result != nil { discs = [] }
        let single = files.onlyFiles
        if !single.isEmpty { add(single) } else if let folder = files.first as? StorageFolder { add(folder) }
    }

    /// Sheets and BIN files that the user chooses together belong together.
    func add(_ files: [StorageFile]) {
        let waiting = discs.filter { $0.missing != nil }
        // Each folder is only listed once, so its files share one object.
        var known: [String: Neighbours] = [:]
        let chosen = files.map { file in
            let folder = OpenFolders.folderOf(file)
            let near = known[folder?.identity ?? ""] ?? Neighbours(folder: folder, files: files)
            known[folder?.identity ?? ""] = near
            return (file: file, folder: folder, near: near)
        }
        update { operation in
            let sheets = try chosen.filter { CueSheet.isSheet($0.file.name) }.map { try Self.inspect($0.file, $0.folder, files, $0.near, operation) }
            let completed = try waiting.map { try Self.inspect($0.file, $0.folder, $0.others + files, Neighbours(folder: $0.folder, files: $0.others + files), operation) }
            // A BIN file without a sheet is an image of its own.
            let used = Set(try (sheets + completed).flatMap(Self.namesIn))
            let single = chosen.filter { !CueSheet.isSheet($0.file.name) && !used.contains($0.file.name.lowercased()) }
            return try completed + sheets + single.map { try Self.inspect($0.file, $0.folder, files, $0.near, operation) }
        }
    }

    func add(_ folder: StorageFolder) {
        OpenFolders.add(folder)
        let waiting = placed(in: folder)
        update { operation in
            let found = try Self.discsIn(folder, 0, operation)
            if found.isEmpty { throw UserException(t("{0} contains no CUE sheets or BIN files.", folder.location)) }
            return try waiting.map { try Self.complete($0, $1, operation) } + found
        }
    }

    /// Looks for missing files in a folder.
    func search(_ folder: StorageFolder) {
        let waiting = placed(in: folder)
        update { operation in try waiting.map { try Self.complete($0, $1, operation) } }
    }

    /// The images with missing files and their places in a folder that the user has opened.
    private func placed(in folder: StorageFolder) -> [(disc: Disc, folder: StorageFolder)] {
        discs.filter { $0.missing != nil }.map { ($0, OpenFolders.open(folder, for: $0.file)) }
    }

    private nonisolated static func complete(_ disc: Disc, _ folder: StorageFolder, _ operation: Operation) throws -> Disc {
        try inspect(disc.file, folder, disc.others, Neighbours(folder: folder, files: disc.others), operation)
    }

    /// Reads images in the background and puts them into the list. They replace the entries of the same files.
    private func update(_ work: @escaping (Operation) throws -> [Disc]) {
        clearJob()
        error = nil
        read(work) { [self] result in
            switch result {
            case let .success(found):
                let new = found.distinctBy(\.id), old = Set(discs.map(\.id))
                let changed = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                discs = discs.map { changed[$0.id] ?? $0 } + new.filter { !old.contains($0.id) }
                if discs.contains(where: { $0.missing != nil }) { calls += 1 } else if isWaiting { convert() }
            case let .failure(problem):
                error = describe(problem)
                calls += 1
            }
        }
    }

    /// The CUE sheets in a folder and up to two levels below, or the BIN files of a folder without sheets.
    private nonisolated static func discsIn(_ folder: StorageFolder, _ level: Int, _ operation: Operation) throws -> [Disc] {
        try operation.throwIfCancelled()
        let near = Neighbours(folder: folder)
        let files = try near.files()
        var sheets = files.filter { CueSheet.isSheet($0.name) }
        if sheets.isEmpty { sheets = files.filter { [".bin", ".img"].contains(FileNames.ending($0.name)) } }
        let own = try sheets.map { try inspect($0, folder, [], near, operation) }
        if level == 2 { return own }
        let folders = try folder.list().compactMap { $0 as? StorageFolder }.sortedBy { $0.name.lowercased() }
        return try own + folders.flatMap { try discsIn($0, level + 1, operation) }
    }

    private nonisolated static func inspect(
        _ file: StorageFile, _ folder: StorageFolder?, _ others: [StorageFile], _ near: Neighbours, _ operation: Operation
    ) throws -> Disc {
        try operation.throwIfCancelled()
        do {
            let sheet = try CueSheet.open(file, near: near)
            return Disc(file: file, folder: folder, others: others, near: near, sheet: sheet, problem: nil, size: sheet.files.reduce(0) { $0 + $1.size })
        } catch let error where !(error is CancellationException) {
            return Disc(file: file, folder: folder, others: others, near: near, sheet: nil, problem: error, size: 0)
        }
    }

    /// Names of the files that belong to a sheet, in lower case. When some of its files are missing, the text of the sheet tells which of the chosen ones belong to it.
    private nonisolated static func namesIn(_ disc: Disc) throws -> [String] {
        if let sheet = disc.sheet { return sheet.files.map { $0.name.lowercased() } }
        if disc.missing == nil { return [] }
        let text = try use(disc.file.open()) { try $0.readUpTo(0, 1 << 20) }.text().lowercased()
        return disc.others.map { $0.name.lowercased() }.filter { text.contains($0) }
    }

    func remove(_ disc: Disc) {
        clearJob()
        isWaiting = false
        discs.removeAll { $0.id == disc.id }
    }

    func choose(_ task: DiscConvertTask) {
        self.task = task
        isWaiting = false
        clearJob()
    }

    /// Why the task does not fit one of the images, nil when there is nothing to say.
    var problem: String? {
        let sheets = discs.compactMap(\.sheet)
        switch task {
        case .export: return nil
        case .merge: return sheets.first { $0.files.count == 1 }.map { t("{0} already has all tracks in one BIN file.", $0.name) }
        case .split:
            if let sheet = sheets.first(where: { $0.tracks.count == 1 }) { return t("{0} has only one track.", sheet.name) }
            return sheets.first { $0.files.count > 1 }.map { t("{0} already has one file per track.", $0.name) }
        case .toc: return sheets.first { $0.files.count > 1 }.map { t("{0} has one BIN file per track. Merge the tracks first.", $0.name) }
        }
    }

    /// Number of files that belong to a finished image.
    private func fileCount(_ sheet: CueSheet?) -> Int {
        guard let sheet else { return 0 }
        switch task {
        case .export: return TrackExporter.targets(sheet, "", data, audio).count
        case .merge: return 2
        case .split: return sheet.tracks.count + 1
        case .toc: return 1
        }
    }

    func convert() {
        start { [self] in
            isWaiting = false
            if discs.isEmpty {
                error = t("Add at least one file.")
                calls += 1
                return
            }
            if discs.contains(where: { $0.missing != nil }) {
                isWaiting = true
                calls += 1
                return
            }
            let chosen = discs, counts = chosen.map { fileCount($0.sheet) }, name = folderName, output = AppHost.shared.output
            let converter = DiscConverter(task: task, data: data, audio: audio)
            let target = try await findTarget()
            let existing = try await inBackgroundThrowing {
                try target.flatMap { folder in try converter.existing(chosen.map { DiscConvertJob(source: $0.file, near: $0.near, folder: folder) }, Operation()) }
            }
            var answer = Existing.replace
            if let existing {
                let title = existing.paths.count == 1 ? t("File already exists") : t("Files already exist")
                guard let choice = await AppHost.shared.dialogs.askToReplace(title, existing.question) else { return }
                answer = choice
            }
            await run(chosen.count == 1 ? Texts.titled(t("Converting the image"), chosen[0].file.name) : task.label) { operation in
                let output = JobFolder(try output.open()), target = try output.shared(name).target
                let folders = chosen.map { _ in JobFolder(target) }
                // Finished images stay when a later one fails or the user cancels. An incomplete image leaves nothing behind, and a new folder only stays with something in it.
                defer {
                    zip(folders, counts).filter { $0.fileCount < $1 }.forEach { $0.0.undo() }
                    output.undo()
                }
                return try converter.run(zip(chosen, folders).map { DiscConvertJob(source: $0.file, near: $0.near, folder: $1) }, operation, keepBoth: answer == .keepBoth)
            }
        }
    }
}

private struct DiscConvertPage: View {
    @Bindable var tool: DiscConvertTool

    var body: some View {
        let enabled = !tool.isLocked
        ToolPage(tool) {
            DiscList(tool: tool)
            CardSection(t("Task")) {
                ChipChoice(selected: Binding { tool.task } set: { tool.choose($0) }, choices: DiscConvertTask.allCases, enabled: enabled) { $0.label }
                Hint(tool.task.help)
                if let problem = tool.problem { Notice(problem, .triangleExclamationPoint, palette.warn, palette.warnSoft) }
            }
            if tool.task == .export {
                ExpandCard(t("Options"), summary: Texts.listOf([Texts.titled(t("Data tracks"), tool.data.label), Texts.titled(t("Sound tracks"), tool.audio.label)])) {
                    ChoiceInput(
                        t("Data tracks"), selected: $tool.data, choices: DataTrackOutput.allCases, help: tool.data.help, enabled: enabled, detail: { $0.help }
                    ) { $0.label }
                    ChoiceInput(t("Sound tracks"), selected: $tool.audio, choices: AudioTrackOutput.allCases, enabled: enabled) { $0.label }
                }
            }
            SaveCard(tool.task.action, .arrowRight, enabled: enabled && !tool.isReading) { tool.convert() }
        }
    }
}

/// The card with the chosen images. The names of a very long list are only counted.
private struct DiscList: View {
    private static let mostRows = 50
    let tool: DiscConvertTool

    var body: some View {
        let discs = tool.discs, enabled = !tool.isLocked && !tool.isReading
        let help = t("Choose CUE sheets together with their BIN files, or the folder with them. A BIN file without a CUE sheet counts as one data track.")
        CardSection(t("Disc images"), help: discs.isEmpty ? help : "") {
            if !discs.isEmpty { list(discs, enabled) }
            VStack(alignment: .leading, spacing: 12) {
                ErrorText(tool.error)
                if let disc = discs.first(where: { $0.missing != nil }), let missing = disc.missing {
                    MissingFiles(missing: missing, file: disc.file, hasFolder: disc.folder != nil, enabled: enabled) { tool.search($0) } onFiles: { tool.add($0) }
                }
                if tool.isReading { ReadingRow(t("Reading the files")) }
                FlowRow {
                    SecondaryButton(t("Add files"), icon: .filePlus, enabled: enabled) {
                        Task {
                            let files = await AppHost.shared.pickers.files()
                            if !files.isEmpty { tool.add(files) }
                        }
                    }
                    SecondaryButton(t("Add folder"), icon: .folderPlus, enabled: enabled) {
                        Task { if let folder = await AppHost.shared.pickers.folder() { tool.add(folder) } }
                    }
                }
            }
            .comesIntoView(on: tool.calls)
        }
    }

    private func list(_ discs: [DiscConvertTool.Disc], _ enabled: Bool) -> some View {
        let rest = discs.dropFirst(Self.mostRows).map(\.file.name)
        // The notice below the list names the missing files of the first image.
        let showsMissing = discs.filter { $0.missing != nil }.count > 1
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(discs.prefix(Self.mostRows).enumerated()), id: \.element.id) { i, disc in
                if i > 0 { RowDivider() }
                DiscRow(disc: disc, showsMissing: showsMissing, enabled: enabled) { tool.remove(disc) }
            }
            if !rest.isEmpty {
                RowDivider()
                Hint(Texts.firstOf(rest, most: 2)).padding(.horizontal, 14).padding(.vertical, 10)
            }
        }
        .background(palette.bgSunken, in: .rect(cornerRadius: Metrics.controlCorner))
        .overlay { RoundedRectangle(cornerRadius: Metrics.controlCorner).strokeBorder(palette.lineStrong) }
    }
}

private struct DiscRow: View {
    let disc: DiscConvertTool.Disc
    let showsMissing: Bool
    let enabled: Bool
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            IconView(disc.sheet == nil ? .circleExclamationPoint : .disc3).foregroundStyle(disc.sheet == nil ? palette.bad : palette.accentText)
            VStack(alignment: .leading, spacing: 1) {
                Text(Texts.inOrder(disc.file.name)).font(.body).foregroundStyle(palette.fg).lineLimit(2)
                if let sheet = disc.sheet {
                    Hint(Texts.listOf([t(sheet.tracks.count, "{0} track", "{0} tracks", sheet.tracks.count), Msf.format(sheet.sectorCount), ByteSize.format(disc.size)]))
                } else if let missing = disc.missing {
                    if showsMissing { ErrorText(t("Files are missing: {0}.", Texts.firstOf(missing.names, most: 2))) }
                } else if let problem = disc.problem {
                    ErrorText(describe(problem))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            IconAction(.x, t("Remove"), enabled: enabled, action: onRemove)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: 60)
    }
}
