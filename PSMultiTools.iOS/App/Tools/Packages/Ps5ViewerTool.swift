import SwiftUI

/// Shows title, pictures, param.json, tables and files of PS5 packages and saves single parts.
@MainActor @Observable
final class Ps5ViewerTool: PackageTool {
    @ObservationIgnored private(set) lazy var passcode = PasscodeState { [weak self] in self?.readAgain() }
    private(set) var viewed: ViewedPackage?

    override var page: AnyView { AnyView(Ps5ViewerPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        launch { [self] in if let folder = files.first as? StorageFolder { try await show(packagesIn(folder)) } else { try await show(files.onlyFiles) } }
    }

    /// Reads a package. The one before stays visible until then.
    private func show(_ files: [StorageFile]) async throws {
        guard isFree(), let chosen = try await choosePackage(files, viewed?.chosen) else { return }
        guard let read = await load(t("Reading {0}", chosen.file.name), work: { _ in try Ps5Content(chosen) }) else { return }
        passcode.clear()
        let shown = ViewedPackage(chosen, read)
        viewed = shown
        if read.isDebug && chosen.problem == nil { await readFiles(shown) }
        passcode.judge()
    }

    /// Lists the files of the app. This needs the passcode of the package.
    private func readFiles(_ shown: ViewedPackage) async {
        let key = passcode.text.nilIfEmpty ?? usualPasscode, chosen = shown.chosen
        shown.files = nil
        let files = await load(t("Reading the files")) { operation in
            try readQuietly(operation) { quiet in try use(Self.openImage(chosen, key, quiet)) { SortedFiles($0.files.map { ListedFile(path: $0.path, size: $0.size) }) } }
        }
        passcode.problem = files == nil ? takeError() : nil
        shown.files = files.map { PackageFileList($0) }
    }

    private func readAgain() {
        guard let shown = viewed, shown.content.isDebug, shown.chosen.problem == nil, !isBusy else { return }
        launch { [self] in await readFiles(shown) }
    }

    private nonisolated static func openImage(_ chosen: ChosenPackage, _ passcode: String, _ operation: Operation) throws -> Ps5Image {
        try Ps5Image.open(chosen.whole(), passcode, operation)
    }

    /// Saves the selected files of the open section.
    func save(_ shown: ViewedPackage) {
        launch { [self] in
            guard let list = shown.list else { return }
            let files = list.chosen, count = files.count
            if files.isEmpty { return }
            let isImage = shown.section == .files, chosen = shown.chosen
            let targets = files.map { isImage ? $0.path : Ps5Content.fileNameOf($0.path) }
            guard let folder = await folderFor(shown.folderName, targets, isAll: false) else { return }
            let key = passcode.text.nilIfEmpty ?? usualPasscode, output = AppHost.shared.output
            let done = await perform(count == 1 ? t("Saving {0}", files[0].path) : t(count, "Saving {0} file", "Saving {0} files", count)) { operation in
                let target = try packagesFolder(output).folder(folder)
                if isImage {
                    try use(Self.openImage(chosen, key, operation)) { _ = try $0.extract(target, operation, selection: Set(files.map(\.path))) }
                } else {
                    try Self.saveEntries(chosen, files, key, target, operation)
                }
                let saved = count == 1 ? try target.at(placeOf(targets[0])) ?? target : target
                return ToolResult(count == 1 ? t("{0} was saved.", files[0].path) : t(count, "{0} file was saved.", "{0} files were saved.", count), files: [saved])
            }
            if done != nil { list.clear() }
        }
    }

    private nonisolated static func saveEntries(_ source: ChosenPackage, _ chosen: [ListedFile], _ passcode: String, _ target: StorageFolder, _ operation: Operation) throws {
        try source.read { file, neighbours in
            try use(Ps5Package.open(file, folder: neighbours)) { package in
                // The same name can exist twice, so the place counts as well.
                let wanted = Set(chosen.map { $0.path + "\n" + $0.detail })
                let total = chosen.reduce(0) { $0 + $1.size }
                try target.requireSpace(total)
                let writer = FolderWriter(target)
                var before = 0
                for entry in package.entries where wanted.contains(entry.name + "\n" + Ps5Content.placeOf(entry)) {
                    try operation.throwIfCancelled()
                    let decrypted = entry.isEncrypted ? try package.decrypt(entry, passcode) : nil, name = Ps5Content.fileNameOf(entry.name)
                    if let decrypted {
                        try writer.write(name, decrypted)
                    } else {
                        try use(package.openFile(entry)) { source in
                            try writer.write(name) { try source.copyTo($0, operation, doneBefore: before, total: max(1, total), status: entry.name) }
                        }
                    }
                    before += entry.size
                    if entry.isEncrypted && decrypted == nil { operation.log(t("{0} is encrypted. It is saved as it is.", entry.name)) }
                }
            }
        }
    }

    /// Lets the user choose one of the small parts that one tap saves.
    func savePart(_ shown: ViewedPackage) {
        launch { [self] in
            let choices = shown.content.parts.map { DialogChoice(value: $0, title: $0.label, icon: $0.icon) }
            if let part = await AppHost.shared.dialogs.choose(t("Save part"), choices) { await save(shown, part) }
        }
    }

    func saveJson(_ shown: ViewedPackage) { if let part = shown.content.parts.first(where: { $0.name == Ps5Content.param }) { launch { [self] in await save(shown, part) } } }

    private func save(_ shown: ViewedPackage, _ part: Ps5Content.Part) async { await saveSmall(shown.folderName, part.name, part.data, t("Saving {0}", part.name)) }
}

/// Everything that the page reads of a package at first. This opens many small files, so it belongs on a worker thread.
struct Ps5Content {
    static let param = "param.json"

    /// A small part of the package that one tap saves.
    struct Part {
        let label: String
        let name: String
        let icon: AppIcon
        let data: [UInt8]
    }

    let head: GameHead
    let warning: String?
    let isDebug: Bool
    let entries: SortedFiles
    let json: String
    let parts: [Part]
    /// The tables of the configuration. The one with the entries is not among them, because the user can choose from the entries.
    let tables: [Ps5PackageTable]

    init(_ chosen: ChosenPackage) throws {
        self = try chosen.read { file, neighbours in try use(Ps5Package.open(file, folder: neighbours)) { try Ps5Content(chosen, $0) } }
    }

    private init(_ chosen: ChosenPackage, _ package: Ps5Package) throws {
        let icon = try package.readFile("icon0.png") ?? package.readIcon()
        let background = try package.readFile("pic0.png") ?? package.readBackground()
        let firmware = package.requiredFirmware
        let card = try cardOf(chosen, more: [package.version.isEmpty ? "" : t("version {0}", package.version), firmware.isEmpty ? "" : t("needs firmware {0}", firmware)])
        head = card.head
        isDebug = package.type == .debug
        entries = SortedFiles(package.entries.map { ListedFile(path: $0.name, size: $0.size, isEncrypted: $0.isEncrypted, detail: Self.placeOf($0)) })
        json = package.paramJson ?? ""
        let configuration = try Ps5PackageTables.readConfiguration(package)
        var damage: String?
        do {
            tables = Array(try Ps5PackageTables.read(package, configuration).dropFirst())
        } catch let error as UserException {
            damage = describe(error)
            tables = []
        }
        warning = damage ?? card.warning
        parts = [
            icon.map { Part(label: t("Icon (PNG)"), name: "icon0" + Self.endingOf($0), icon: .image, data: $0) },
            background.map { Part(label: t("Background (PNG)"), name: "pic0" + Self.endingOf($0), icon: .image, data: $0) },
            json.isEmpty ? nil : Part(label: Self.param, name: Self.param, icon: .fileBraces, data: json.utf8Bytes),
            configuration.map { Part(label: t("Configuration (XML)"), name: "package-configuration.xml", icon: .fileCode, data: $0.utf8Bytes) },
        ].compactMap { $0 }
    }

    private static func endingOf(_ picture: [UInt8]) -> String { Pictures.isPng(picture) ? ".png" : ".jpg" }

    /// The name of a saved entry. The names of tables begin with a point, and the Files app does not show such files.
    static func fileNameOf(_ name: String) -> String { name.hasPrefix(".") ? String(name.dropFirst()) : name }

    /// The place of an entry in the package.
    static func placeOf(_ entry: Ps5Entry) -> String { "0x" + hex(entry.offset, digits: 8).uppercased() }
}

/// An open package with what the page shows of it.
@MainActor @Observable
final class ViewedPackage {
    enum Section: Hashable {
        case entries
        /// The files of the app, which only packages for debug mode show.
        case files
        case json
        case table(Int)
    }

    @ObservationIgnored let chosen: ChosenPackage
    @ObservationIgnored let content: Ps5Content
    @ObservationIgnored let entries: PackageFileList
    @ObservationIgnored let lines: [String]
    @ObservationIgnored let tables: [SearchedTable]
    @ObservationIgnored let sections: [Section]

    var section = Section.entries
    /// The files of the app, nil until the page has read them.
    var files: PackageFileList?

    init(_ chosen: ChosenPackage, _ content: Ps5Content) {
        self.chosen = chosen
        self.content = content
        entries = PackageFileList(content.entries)
        lines = content.json.isEmpty ? [] : content.json.lines()
        tables = content.tables.map { SearchedTable($0) }
        sections = [.entries] + (content.isDebug ? [.files] : []) + (content.json.isEmpty ? [] : [.json]) + content.tables.indices.map { .table($0) }
    }

    var folderName: String { folderNameOf(chosen.file.name) }

    /// The list with check boxes in the open section.
    var list: PackageFileList? { section == .entries ? entries : section == .files ? files : nil }

    var table: SearchedTable? { if case let .table(i) = section { tables[i] } else { nil } }

    func nameOf(_ section: Section) -> String {
        switch section {
        case .entries: countedName(t("Entries"), entries.files.count)
        case .files: files.map { countedName(t("Files"), $0.files.count) } ?? t("Files")
        case .json: Ps5Content.param
        case let .table(i): countedName(tables[i].title, tables[i].count)
        }
    }
}

private struct Ps5ViewerPage: View {
    let tool: Ps5ViewerTool

    var body: some View {
        let pickers = SourcePickers { tool.open($0) } onFolder: { tool.open([$0]) }
        PageFrame(tool.info.name) {
            if let shown = tool.viewed {
                ViewedPackagePage(tool: tool, shown: shown, pickers: pickers)
            } else {
                ScrollContent {
                    JobPanel(tool: tool)
                    OpenPackageCard(
                        title: t("Open a PS5 package"),
                        text: t("Games, updates and add-ons from the store, fake-signed packages, packages for debug mode and the parts _0.pkg and _sc.pkg of split packages."),
                        pickers: pickers, enabled: !tool.isBusy
                    )
                }
            }
        } actions: { if tool.viewed != nil { OpenPackageActions(pickers: pickers, enabled: !tool.isBusy) } }
    }
}

private struct ViewedPackagePage: View {
    let tool: Ps5ViewerTool
    let shown: ViewedPackage
    let pickers: SourcePickers

    var body: some View {
        let isSearching = (shown.list?.search ?? shown.table?.search)?.isEmpty == false
        SectionPage(tool, names: shown.sections.map(shown.nameOf), selected: selected, isSearching: isSearching, place: shown.list?.place ?? ListPlace()) {
            GameCard(shown.content.head) {
                FlowRow {
                    PrimaryButton(t("Extract"), icon: .packageOpen, enabled: !tool.isBusy) { AppHost.shared.openTool("ps5.pkg.extractor", shown.chosen.entries) }
                    if !shown.content.parts.isEmpty { SecondaryButton(t("Save part"), icon: .save, enabled: !tool.isBusy) { tool.savePart(shown) } }
                }
            }
            if let missing = shown.chosen.problem {
                MissingPartNotice(problem: missing, pickers: pickers, enabled: !tool.isBusy)
            } else if let warning = shown.content.warning {
                WarningNotice(warning)
            }
        } pinned: {
            if let list = shown.list { PackageFileSearch(list: list, enabled: !tool.isBusy) } else if let table = shown.table { TableSearch(table: table) }
        } rows: { ViewerRows(tool: tool, shown: shown) }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let list = shown.list { PackageSelectionBar(list: list, action: t("Save"), icon: .save, enabled: !tool.isBusy) { tool.save(shown) } }
            }
            // Another package starts at the top of the page.
            .id(ObjectIdentifier(shown))
    }

    private var selected: Binding<Int> { Binding { shown.sections.firstIndex(of: shown.section) ?? 0 } set: { shown.section = shown.sections[$0] } }
}

/// The rows of the open section.
private struct ViewerRows: View {
    let tool: Ps5ViewerTool
    let shown: ViewedPackage

    var body: some View {
        switch shown.section {
        case .entries: PackageFileRows(list: shown.entries, enabled: !tool.isBusy)
        case .files: if let files = shown.files { PackageFileRows(list: files, enabled: !tool.isBusy) } else { LockedFiles(tool: tool, shown: shown) }
        case .json: JsonLines(text: shown.content.json, lines: shown.lines, enabled: !tool.isBusy) { tool.saveJson(shown) }
        case let .table(i): TableRows(table: shown.tables[i])
        }
    }
}

/// Why the page has no list of the files of the app, with the field for the passcode.
private struct LockedFiles: View {
    let tool: Ps5ViewerTool
    let shown: ViewedPackage

    var body: some View {
        let missing = shown.chosen.problem
        VStack(alignment: .leading, spacing: Metrics.gap) {
            if tool.passcode.problem == nil && missing == nil {
                ProgressView().frame(maxWidth: .infinity).padding(24)
            } else {
                if let text = missing ?? tool.passcode.notice { WarningNotice(text) }
                if tool.passcode.isNeeded {
                    AppCard { PasscodeInput(tool.passcode, help: t("The creator of a package chooses its passcode. Most packages use 32 zeros, and the app tries those first.")) }
                }
            }
        }
    }
}
