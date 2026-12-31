import SwiftUI

/// Creates, extracts, patches, splits, joins and decrypts PS3 disc images. The user can start with the job or with the image. An image only leaves the jobs that make
/// sense with it.
@MainActor @Observable
final class Ps3IsoTool: DiscTool {
    /// What the app knows about the chosen file or folder.
    struct Details {
        /// Nil for parts of a game file and of other images. The app can only join them.
        let game: Ps3GameSummary?
        /// Number of parts, 1 for a complete file.
        let parts: Int
        /// True for a part without the others.
        let isAlone: Bool
        let size: Int
        /// Size that the image should have, 0 when it is not known.
        let expectedSize: Int

        var isEncrypted: Bool { game?.isEncrypted == true }

        var isIncomplete: Bool { isAlone || size < expectedSize }
    }

    let source = DiscSource()
    let gameFolder = FolderState()
    private(set) var details: Details?
    private(set) var task = Ps3IsoTask.extract
    /// The job that the user has chosen before the image.
    private var wanted: Ps3IsoTask?
    let name = NameState()
    let key = DiscKeyState()
    /// Number of discs in the key table at the last search.
    private var searchedDiscs: Int?
    var splitsImage = false
    var splitsFiles = false
    var version = Ps3IsoTools.patchVersions[0]

    override var page: AnyView { AnyView(Ps3IsoPage(tool: self)) }

    private var isPart: Bool { source.file.map { SplitFiles.isPart($0.name) } ?? false }

    /// True for a job that makes sense with the chosen file or folder. Before the choice, all of them are possible.
    func fits(_ task: Ps3IsoTask) -> Bool {
        if gameFolder.folder != nil { return task == .create }
        guard let details else { return source.file == nil || task != .create }
        guard let game = details.game else { return task == .join }
        switch task {
        case .create: return false
        case .join: return isPart
        case .extract, .patch: return true
        case .split: return !isPart && details.size > SplitFiles.isoPartSize
        case .decrypt: return game.isEncrypted != false
        }
    }

    override func open(_ files: [StorageEntry]) {
        if !isFree() { return }
        if let folder = files.first as? StorageFolder { choose(folder) } else if !files.onlyFiles.isEmpty { choose(files.onlyFiles) }
    }

    /// - Parameter next: The job that the user has decided on already.
    func choose(_ files: [StorageFile], _ next: Ps3IsoTask? = nil) {
        let sorted = files.sortedBy { $0.name.lowercased() }
        let main = sorted.first { FileNames.ending($0.name) == ".iso" } ?? sorted.first { SplitFiles.isPart($0.name) && !SplitFiles.isLaterPart($0.name) }
            ?? sorted.first { SplitFiles.isPart($0.name) } ?? sorted.first
        clear()
        source.set(main, files)
        // The page shows the field for a folder with this job, and an error of the image would stay out of sight.
        if task == .create { aim(.extract) }
        readImage(next)
    }

    func choose(_ folder: StorageFolder) {
        clear()
        gameFolder.set(folder)
        aim(.create)
        read({ try Ps3IsoJobs.readGame(folder, operation: $0) }) { [self] result in
            switch result {
            case let .success(game):
                details = Details(game: game, parts: 1, isAlone: false, size: game.size, expectedSize: 0)
                aim(.create)
            case let .failure(error):
                gameFolder.set(nil)
                gameFolder.error = describe(error)
            }
        }
    }

    /// Forgets the chosen file or folder. A key belongs to one disc, so it goes, too.
    func clear() {
        stopReading()
        clearJob()
        source.set(nil)
        gameFolder.set(nil)
        details = nil
        key.set("")
    }

    /// The user has added files to the image or removed it.
    func sourceChanged() { if source.file == nil { clear() } else { readImage() } }

    /// Reads the image with the files that have come to it. The job stays.
    func readAgain() { readImage(task) }

    /// - Parameter next: The job to select, nil for the one that fits best.
    private func readImage(_ next: Ps3IsoTask? = nil) {
        guard let file = source.file else { return clear() }
        let near = source.near
        details = nil
        read({ try Self.detailsOf(file, near, $0) }) { [self] result in
            switch result {
            case let .success(found):
                details = found
                let usual: Ps3IsoTask = found.isEncrypted && !isPart ? .decrypt : Ps3IsoJobs.taskFor(file, task)
                aim([next, wanted, usual].compactMap { $0 }.first(where: fits) ?? (isPart ? .join : .extract))
                wanted = nil
                if let game = found.game, game.isEncrypted != false { findKey() }
            case let .failure(error):
                source.refuse(error)
            }
        }
    }

    private nonisolated static func detailsOf(_ file: StorageFile, _ near: Neighbours, _ operation: Operation) throws -> Details {
        if !SplitFiles.isPart(file.name) { return try detailsOf(Ps3IsoJobs.readGame(file, near: near, operation: operation), file, near) }
        let parts = try SplitFiles.partsOf(file, near: near)
        do {
            return try detailsOf(Ps3IsoJobs.readGame(file, near: near, operation: operation), file, near)
        } catch is UserException {
            // Large files of a game and images for other consoles have the same kind of parts.
            return Details(game: nil, parts: parts.count, isAlone: parts.count == 1, size: parts.reduce(0) { $0 + $1.size }, expectedSize: 0)
        }
    }

    private nonisolated static func detailsOf(_ game: Ps3GameSummary, _ file: StorageFile, _ near: Neighbours) throws -> Details {
        try use(Ps3Iso.open(file, near: near)) {
            Details(game: game, parts: $0.parts.count, isAlone: $0.parts.count == 1 && SplitFiles.isPart(file.name), size: $0.data.size, expectedSize: $0.expectedSize)
        }
    }

    private func aim(_ task: Ps3IsoTask) {
        self.task = task
        let file = source.file?.name ?? ""
        switch task {
        case .create: name.set(details?.game.map(Ps3IsoJobs.imageName) ?? "")
        case .join: name.set(SplitFiles.joinedName(file))
        case .decrypt: name.set(Ps3IsoDecryption.suggestName(file))
        case .extract, .patch, .split: name.set("")
        }
    }

    /// The user has chosen another job. The result of the last one does not belong to it.
    func change(_ task: Ps3IsoTask) {
        if !fits(task) { return }
        clearJob()
        if details == nil { wanted = task }
        aim(task)
    }

    /// Looks for the key next to the image, in the folder with key files and in the key table.
    func findKey() {
        guard let file = source.file else { return }
        let near = source.near, folder = key.folder.folder, lists = AppHost.shared.dataFiles
        let table = lists.find(.redump)
        searchedDiscs = lists.countOf(.redump)
        read({ _ in try Ps3IsoJobs.findKey(file, near, keyFolder: folder, table: table) }) { [self] result in
            switch result {
            case let .success((found, note)):
                key.set(found?.key ?? "", note: note)
                if found != nil { checkKey() }
            case let .failure(error):
                key.note = describe(error)
            }
        }
    }

    /// The user may have added the table in the meantime, here or in the settings.
    func tableChanged() { if source.file != nil && key.text.isBlank && AppHost.shared.dataFiles.countOf(.redump) != searchedDiscs { findKey() } }

    func enterKey(_ text: String, note: String = "") {
        key.set(text, note: note)
        if key.isMissing { stopReading() } else { checkKey() }
    }

    func chooseKeyFile() {
        launch { [self] in
            guard let file = await AppHost.shared.pickers.file() else { return }
            read({ _ in try DiscKeys.readFile(file) }) { [self] result in
                switch result {
                case let .success(text): enterKey(text, note: t("Found in {0}.", file.location))
                case let .failure(error): key.refuse(error)
                }
            }
        }
    }

    /// A wrong key gives a useless image, so the page tries the key at once.
    private func checkKey() {
        guard let file = source.file else { return }
        let near = source.near, text = key.text
        read({ _ in try Ps3IsoDecryption.isRightKey(file, near, text) }) { [self] result in
            switch result {
            case let .success(isRight): key.check(isRight)
            case let .failure(error): key.refuse(error)
            }
        }
    }

    func startTask() {
        start { [self] in
            if let folder = gameFolder.folder { return try await create(folder) }
            guard let file = source.require() else { return }
            let near = source.near
            switch task {
            case .extract: try await extract(file, near)
            case .patch:
                let version = version
                if await run(t("Patching {0}", file.name), work: { try Ps3IsoJobs.patch(file, near, version, $0) }) == nil { return }
                // The card shows the new firmware.
                read({ try Self.detailsOf(file, near, $0) }) { [self] result in if case let .success(found) = result { details = found } }
            case .split:
                if try await canReplaceParts(file.name) { await write(t("Splitting {0}", file.name)) { operation, target in try Ps3IsoJobs.split(file, target, operation) } }
            case .join:
                guard let wanted = name.require(FileNames.ending(SplitFiles.joinedName(file.name))), let target = try await chooseName(wanted) else { return }
                await write(t("Creating {0}", target)) { operation, output in try Ps3IsoJobs.join(file, near, output, target, operation) }
            case .decrypt: try await decrypt(file, near)
            case .create: break
            }
        }
    }

    private func create(_ folder: StorageFolder) async throws {
        guard let wanted = name.require(".iso") else { return }
        let splits = splitsImage
        if splits, try await !canReplaceParts(wanted) { return }
        guard let target = try await chooseName(wanted) else { return }
        await write(t("Creating {0}", target)) { operation, output in try Ps3IsoJobs.create(folder, output, target, splits, operation) }
    }

    /// Asks when the parts of an image exist already. True when the job can start.
    private func canReplaceParts(_ image: String) async throws -> Bool {
        let target = try await findTarget()
        let question = try await inBackgroundThrowing { try target.flatMap { try Ps3IsoJobs.questionBeforeSplitting($0, image) } }
        guard let question else { return true }
        return await AppHost.shared.dialogs.confirm(t("Replace parts"), question, t("Replace"))
    }

    private func extract(_ file: StorageFile, _ near: Neighbours) async throws {
        let folder = Ps3IsoJobs.folderName(file.name), splits = splitsFiles, target = try await findTarget()
        let question = try await inBackgroundThrowing { try (target?.find(folder) as? StorageFolder).flatMap(Ps3IsoJobs.questionBeforeExtracting) }
        if let question, await !AppHost.shared.dialogs.confirm(t("Folder is not empty"), question, t("Extract")) { return }
        let next = ResultAction(label: t("Decrypt the image"), icon: .lockOpen) { self.change(.decrypt) }
        await write(t("Extracting {0}", file.name), actions: { $0.isWarning ? [next] : [] }) { operation, output in
            try Ps3IsoJobs.extract(file, near, output.below(folder), splits, operation)
        }
    }

    private func decrypt(_ file: StorageFile, _ near: Neighbours) async throws {
        let text: String
        do { text = try DiscKeys.fromInput(key.text) } catch { return key.refuse(error, isCall: true) }
        guard let wanted = name.require(".iso"), let target = try await chooseName(wanted) else { return }
        await write(t("Decrypting {0}", file.name), actions: nextSteps) { operation, output in try Ps3IsoJobs.decrypt(file, near, text, output, target, operation) }
    }

    /// What to do with the decrypted image.
    private nonisolated func nextSteps(_ outcome: JobOutcome) -> [ResultAction] {
        let image = outcome.files.onlyFiles
        return [
            ResultAction(label: t("Extract it"), icon: .folderOutput) { self.choose(image, .extract) },
            ResultAction(label: t("Patch it"), icon: .wrench) { self.choose(image, .patch) },
        ]
    }
}

private struct Ps3IsoPage: View {
    let tool: Ps3IsoTool

    var body: some View {
        let enabled = !tool.isLocked
        ToolPage(tool) {
            CardSection(t("What to do")) {
                FlowRow {
                    ForEach(Ps3IsoTask.allCases, id: \.self) { task in
                        Chip(task.label, isSelected: task == tool.task, enabled: enabled && tool.fits(task), icon: iconOf(task)) { tool.change(task) }
                    }
                }
                Hint(tool.task.help)
            }
            Ps3Source(tool: tool, enabled: enabled)
            if let details = tool.details {
                Ps3Options(tool: tool, details: details, enabled: enabled)
                // The card above says why the app cannot patch an encrypted image, and has the button for the next step.
                if !(tool.task == .patch && details.isEncrypted) {
                    SaveCard(tool.task.action, iconOf(tool.task), enabled: enabled && !tool.isReading, hasOutput: tool.task != .patch) { tool.startTask() } content: {
                        if [.create, .join, .decrypt].contains(tool.task) { NameInput(tool.name, enabled: enabled) }
                    }
                }
            }
        }
    }

    private func iconOf(_ task: Ps3IsoTask) -> AppIcon {
        switch task {
        case .create: .disc3
        case .extract: .folderOutput
        case .patch: .wrench
        case .split: .split
        case .join: .merge
        case .decrypt: .lockOpen
        }
    }
}

/// The card with the chosen image or game folder, or with the field to choose it.
private struct Ps3Source: View {
    let tool: Ps3IsoTool
    let enabled: Bool

    var body: some View {
        let folder = tool.gameFolder.folder, file = tool.source.file, details = tool.details
        AppCard {
            if let details, let game = details.game, let entry = folder as StorageEntry? ?? file {
                let place = details.parts > 1 ? Texts.listOf([entry.location, t(details.parts, "{0} part", "{0} parts", details.parts)]) : entry.location
                GameRow(game: game, fallback: folder == nil ? .disc3 : .folder, place: place, enabled: enabled) { tool.clear() }
            } else if tool.task == .create {
                let help = t("The folder that contains PS3_GAME. The firmware in PS3_UPDATE is left out. Backups do not need it.")
                FolderInput(t("Game folder"), tool.gameFolder, help: help, enabled: enabled, canClear: true) { if let folder = $0 { tool.choose(folder) } else { tool.clear() } }
            } else {
                let help = t("A complete image, or the first part of a split one (.iso.0 or .66600).")
                DiscInput(t("ISO file"), tool.source, help: help, enabled: enabled, onFiles: { tool.choose($0) }, onChange: tool.sourceChanged)
                if let details {
                    FactRow(.circleCheck, Texts.listOf([t(details.parts, "{0} part", "{0} parts", details.parts), ByteSize.format(details.size)]), color: palette.ok)
                }
            }
            if tool.isReading { ReadingRow(details == nil ? t("Reading the disc") : t("Searching")) }
            if let file, let details, details.isIncomplete { incomplete(file, details) }
        }
    }

    /// The image is shorter than its file system says, or the app has only found one of its parts. For a split file both mean that parts are missing.
    @ViewBuilder
    private func incomplete(_ file: StorageFile, _ details: Ps3IsoTool.Details) -> some View {
        let whole = SplitFiles.joinedName(file.name)
        let text = details.size < details.expectedSize
            ? t("{0} is incomplete: {1} of {2}.", whole, ByteSize.format(details.size), ByteSize.format(details.expectedSize))
            : t("{0} has no second part. All parts have to be in the same folder.", file.name)
        if whole == file.name {
            Notice(text, .triangleExclamationPoint, palette.warn, palette.warnSoft)
        } else {
            let next = whole + (file.name.dropFirst(whole.count).hasPrefix(".666") ? ".666" + two(details.parts) : ".\(details.parts)")
            MissingFiles(missing: MissingFilesException(names: [next], message: text), file: file, hasFolder: tool.source.folder != nil, enabled: enabled) {
                tool.source.use($0)
                tool.readAgain()
            } onFiles: {
                tool.source.add($0)
                tool.readAgain()
            }
        }
    }
}

/// The card with the options of a job. Splitting and joining have none.
private struct Ps3Options: View {
    @Bindable var tool: Ps3IsoTool
    let details: Ps3IsoTool.Details
    let enabled: Bool

    var body: some View {
        switch tool.task {
        case .create: AppCard { SwitchRow(t("Split into parts of 4 GB for FAT32 drives"), isOn: $tool.splitsImage, enabled: enabled) }
        case .extract:
            AppCard {
                if details.isEncrypted { encrypted(t("The image is encrypted, so the game files cannot be used until the image is decrypted.")) }
                SwitchRow(
                    t("Split files over 4 GB for FAT32 drives"), isOn: $tool.splitsFiles,
                    help: t("Large files become parts with the extensions .66600, .66601 and so on. Backup managers on the console read them."), enabled: enabled
                )
            }
        case .patch:
            AppCard {
                if details.isEncrypted {
                    encrypted(t("The image is encrypted. Decrypt it first, then change the firmware version."))
                } else {
                    ChoiceInput(
                        t("Lowest firmware"), selected: $tool.version, choices: Ps3IsoTools.patchVersions,
                        help: t("Higher requirements in PARAM.SFO and in the programs of the game are lowered to this version."), enabled: enabled
                    ) { $0 }
                    Notice(t("The ISO file itself is changed. Copy it first if you may need the original."), .triangleExclamationPoint, palette.warn, palette.warnSoft)
                }
            }
        case .decrypt:
            AppCard { KeyInput(state: tool.key, enabled: enabled, onText: { tool.enterKey($0) }, onChooseFile: tool.chooseKeyFile, onFolder: tool.findKey) }
                .task(id: AppHost.shared.dataFiles.countOf(.redump)) { tool.tableChanged() }
        case .split, .join: EmptyView()
        }
    }

    private func encrypted(_ text: String) -> some View {
        Notice(text, .lock, palette.warn, palette.warnSoft) {
            SecondaryButton(t("Decrypt the image"), icon: .lockOpen, enabled: enabled) { tool.change(.decrypt) }.padding(.top, 2)
        }
    }
}
