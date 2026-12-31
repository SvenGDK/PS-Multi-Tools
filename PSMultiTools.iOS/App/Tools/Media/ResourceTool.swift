import SwiftUI

/// Shows and extracts pictures, sounds and texts in resource files (*.rco) of PS Vita, PS4 and PS5.
@Observable
final class ResourceTool: MediaTool {
    /// What the user wants to extract.
    struct Extraction: Identifiable {
        let id = UUID()
        let files: [ResourceFile]
        /// Nil for complete resource files.
        var entries: [RcoEntry]?
    }

    /// Folder for the downloaded files below the output folder.
    private nonisolated static let downloads = "Resource files"

    @ObservationIgnored let console = ConsoleState(.ps5, port: .ftp)
    private(set) var files: [ResourceFile] = []
    /// The place of the file in the list whose entries the page shows.
    private(set) var current: Int?
    private(set) var content: RcoFile?
    /// What the open window extracts.
    var order: Extraction?
    var texturesAsPng = true
    var textAsXml = true
    var isDownloadOpen = false

    override var page: AnyView { AnyView(ResourcePage(tool: self)) }

    var currentFile: ResourceFile? { current.flatMap { files.at($0) } }

    /// The same folders that the extraction uses, so everything of a resource file is in one place.
    override var target: [String] { currentFile.flatMap { try? Self.foldersOf($0) } ?? [] }

    private nonisolated static func foldersOf(_ file: ResourceFile) throws -> [String] {
        let parts = try FileNames.partsInside(file.path)
        return [ResourceFiles.outputFolder] + parts.dropLast() + [FileNames.stem(parts.last ?? "")]
    }

    override func open(_ files: [StorageEntry]) { launch { [self] in if isFree() { await read(files) } } }

    func openFiles() { launch { [self] in open(await AppHost.shared.pickers.files()) } }

    func openFolder() { launch { [self] in if let folder = await AppHost.shared.pickers.folder() { open([folder]) } } }

    private func read(_ entries: [StorageEntry]) async {
        if entries.isEmpty { return }
        let found = await load(t("Reading the files")) { operation in
            let chosen = entries.onlyFiles
            var all = try entries.compactMap { $0 as? StorageFolder }.flatMap { try ResourceFiles.find($0, operation) }
            if !chosen.isEmpty { all += ResourceFiles.of(chosen) }
            let first = try Self.openFirst(all, operation)
            return (files: all, index: first.0, content: first.1)
        }
        guard let found else { return }
        files = found.files
        show(found.index, found.content)
    }

    /// The first file that the app can read. The others tell their reason when the user chooses them.
    private nonisolated static func openFirst(_ files: [ResourceFile], _ operation: Operation) throws -> (Int, RcoFile) {
        var problem: Error?
        for (index, file) in files.enumerated() {
            do {
                return (index, try RcoFile.open(file.file, operation: operation))
            } catch let error where !(error is CancellationException) {
                problem = problem ?? error
            }
        }
        throw problem ?? UserException(t("There are no resource files (*.rco) in this folder."))
    }

    private func show(_ index: Int, _ opened: RcoFile?) {
        current = index
        content = opened
        browser.show(opened.map { file in file.entries.map { EntryItem(file, $0) } } ?? [])
        if let damage = opened.flatMap(ResourceFiles.damageOf) { result = ToolResult(damage, state: .warning) }
    }

    func choose(_ index: Int) {
        guard index != current, !isBusy, let file = files.at(index)?.file else { return }
        launch { [self] in show(index, await load(t("Reading {0}", file.name)) { try RcoFile.open(file, operation: $0) }) }
    }

    func download() {
        guard let address = console.require() else { return }
        isDownloadOpen = false
        let output = AppHost.shared.output, dialogs = AppHost.shared.dialogs
        launch { [self] in
            await MediaWindows.waitForEnd()
            let done = await perform(t("Downloading resource files"), kind: .console) { operation in
                let root = try output.open()
                let free = try root.uniqueName(Self.downloads, isFolder: true)
                let isFree = free == Self.downloads
                let name = try isFree || Self.isReplaced(dialogs, [Self.downloads], root.location, free, operation) ? Self.downloads : free
                return ToolResult(try ResourceFiles.download(address.ftp, root.folder(name), operation))
            }
            guard let done else { return }
            await read(done.files.onlyFiles)
            // The message of the download is worth more than the empty one of the last step.
            if result == nil { result = done }
        }
    }

    override func save(_ items: [MediaItem]) { order = Extraction(files: [currentFile].compactMap { $0 }, entries: items.compactMap { ($0 as? EntryItem)?.entry }) }

    func extract(_ order: Extraction) {
        self.order = nil
        if !isFree() || order.files.isEmpty { return }
        let options = RcoOptions(texturesAsPng: texturesAsPng, textAsXml: textAsXml)
        let opened = content, output = AppHost.shared.output, dialogs = AppHost.shared.dialogs
        launch { [self] in
            await MediaWindows.waitForEnd()
            let done = await perform(t("Extracting resource files")) { operation in
                let root = try output.open()
                let files = try Self.placesFor(order.files, root, dialogs, operation)
                guard let entries = order.entries, let opened else { return ToolResult(try ResourceFiles.extract(files, root, options, operation)) }
                let folder = try Self.foldersOf(files[0]).reduce(root) { try $0.folder(FileNames.clean($1)) }
                return ToolResult(try ResourceFiles.extract(opened, entries, folder, options, operation))
            }
            if done != nil && order.entries != nil { browser.selectNone() }
        }
    }

    /// The files with paths that name the folders for their content. Files with a folder from before get a second one when the user wants to keep the first one.
    private nonisolated static func placesFor(_ files: [ResourceFile], _ output: StorageFolder, _ dialogs: Dialogs, _ operation: Operation) throws -> [ResourceFile] {
        var others: [Int: ResourceFile] = [:]
        for (index, file) in files.enumerated() where try ResourceFiles.isExtracted([file], output) {
            let (stem, ending) = FileNames.split(file.path)
            var number = 2
            while true {
                let other = ResourceFile(file: file.file, path: "\(stem) (\(number))\(ending)")
                if try !ResourceFiles.isExtracted([other], output) {
                    others[index] = other
                    break
                }
                number += 1
            }
        }
        guard let first = others.keys.min(), let free = others[first] else { return files }
        let names = try others.keys.sorted().map { try foldersOf(files[$0]).last ?? "" }
        if try isReplaced(dialogs, names, output.location + "/" + ResourceFiles.outputFolder, foldersOf(free).last ?? "", operation) { return files }
        return files.enumerated().map { others[$0] ?? $1 }
    }

    /// Asks what to do with folders that exist already.
    private nonisolated static func isReplaced(_ dialogs: Dialogs, _ folders: [String], _ place: String, _ free: String, _ operation: Operation) throws -> Bool {
        let choice = try dialogs.ask(operation) { dialogs in
            if folders.count == 1 { return await dialogs.askToReplace(t("Folder already exists"), t("{0} is already in {1}.", folders[0], place), free: free) }
            return await dialogs.askToReplace(t("Folders already exist"), t(folders.count, "{0} of these names is already in {1}.", "{0} of these names are already in {1}.", folders.count, place))
        }
        guard let choice else { throw CancellationException() }
        return choice == .replace
    }
}

private struct ResourcePage: View {
    @Bindable var tool: ResourceTool

    var body: some View {
        PageFrame(tool.info.name) {
            if tool.files.isEmpty {
                ResourceStart(tool: tool)
            } else {
                MediaPage(tool, saveLabel: t("Extract")) {
                    FileChoice(tool: tool)
                    JobPanel(tool: tool)
                    if !tool.browser.items.isEmpty { MediaFilter(browser: tool.browser, placeholder: t("Filter by name")) }
                }
            }
        } actions: {
            if !tool.files.isEmpty {
                if !tool.browser.isSelecting && !tool.browser.items.isEmpty { BarAction(.listChecks, t("Select")) { tool.browser.startSelecting() } }
                Menu {
                    Button { tool.openFiles() } label: { Label { Text(t("Open files")) } icon: { Image(icon: .file) } }
                    Button { tool.openFolder() } label: { Label { Text(t("Open folder")) } icon: { Image(icon: .folderOpen) } }
                    Button { tool.isDownloadOpen = true } label: { Label { Text(t("Get from PS5")) } icon: { Image(icon: .download) } }
                } label: {
                    Image(icon: .ellipsisVertical)
                }
                .disabled(tool.isBusy)
                .accessibilityLabel(t("Open files"))
            }
        }
        .window(isPresented: $tool.isDownloadOpen) { DownloadSheet(tool: tool) }
        .window($tool.order) { ExtractSheet(tool: tool, order: $0) }
    }
}

private struct ResourceStart: View {
    let tool: ResourceTool

    var body: some View {
        ScrollContent {
            Hint(tool.info.summary)
            EmptyState(.images, t("Open a resource file"), t("Resource files (*.rco) contain the pictures, sounds and texts of system apps. They are in dumps of the PS Vita, PS4 and PS5 firmware.")) {
                VStack(spacing: 10) {
                    PrimaryButton(t("Open files"), icon: .file, enabled: !tool.isBusy, isWide: true) { tool.openFiles() }
                    SecondaryButton(t("Open folder"), icon: .folderOpen, enabled: !tool.isBusy, isWide: true) { tool.openFolder() }
                    SecondaryButton(t("Get from PS5"), icon: .download, enabled: !tool.isBusy, isWide: true) { tool.isDownloadOpen = true }
                }
                .frame(maxWidth: 320)
                .padding(.top, 6)
            }
            JobPanel(tool: tool)
        }
    }
}

/// The open resource file, with the buttons to extract it or all of them.
private struct FileChoice: View {
    let tool: ResourceTool

    var body: some View {
        let files = tool.files
        if let index = tool.current, let file = tool.currentFile {
            if files.count > 1 {
                ChoiceInput(t("Resource file"), selected: Binding { index } set: { tool.choose($0) }, choices: Array(files.indices), enabled: !tool.isBusy) { files.at($0)?.path ?? "" }
            } else {
                Hint(file.path, maxLines: 2)
            }
            if tool.content != nil && tool.browser.items.isEmpty { Hint(t("This file is empty.")) }
            FlowRow(spacing: 10) {
                if !tool.browser.items.isEmpty { SecondaryButton(t("Extract"), icon: .folderOutput, enabled: !tool.isBusy) { tool.order = .init(files: [file]) } }
                if files.count > 1 { SecondaryButton(t("Extract all ({0})", files.count), icon: .folderOutput, enabled: !tool.isBusy) { tool.order = .init(files: files) } }
            }
        }
    }
}

private struct ExtractSheet: View {
    @Bindable var tool: ResourceTool
    let order: ResourceTool.Extraction

    var body: some View {
        let names = order.entries?.map(\.name) ?? order.files.map(\.path)
        MediaSheet(t("Extract")) {
            Hint(names.count == 1 ? names[0] : Texts.titled(t(names.count, "{0} file", "{0} files", names.count), Texts.firstOf(names, most: 3)))
            SwitchRow(t("Also save textures as PNG"), isOn: $tool.texturesAsPng)
            SwitchRow(t("Also save string tables as XML"), isOn: $tool.textAsXml)
            OutputRow(enabled: !tool.isBusy)
            PrimaryButton(t("Extract"), icon: .folderOutput, enabled: !tool.isBusy, isWide: true) { tool.extract(order) }
        }
    }
}

private struct DownloadSheet: View {
    let tool: ResourceTool

    var body: some View {
        MediaSheet(t("Get from PS5")) {
            Hint(t("Downloads the resource files of the home screen over FTP"))
            ConsoleField(state: tool.console, enabled: !tool.isBusy)
            OutputRow(enabled: !tool.isBusy)
            PrimaryButton(t("Download"), icon: .download, enabled: !tool.isBusy, isWide: true) { tool.download() }
        }
    }
}

/// An entry of a resource file. It is small, so it fits into the memory.
private final class EntryItem: MediaItem, @unchecked Sendable {
    let entry: RcoEntry
    private let source: RcoFile

    init(_ source: RcoFile, _ entry: RcoEntry) {
        self.source = source
        self.entry = entry
        super.init(key: entry.path, path: entry.path, size: entry.size, kind: Self.kindOf(entry.kind))
    }

    private static func kindOf(_ kind: RcoKind) -> MediaKind {
        switch kind {
        case .picture: .picture
        case .sound: .sound
        case .text: .text
        case .other: .other
        }
    }

    override var view: MediaKind {
        switch ending {
        case ".png", ".jpg", ".dds": .picture
        case ".at9", ".wav": .sound
        case ".cxml", ".xml", ".json", ".svg": .text
        default: .other
        }
    }

    override var playable: Playable? {
        if view != .sound { return nil }
        let source = source, entry = entry
        return Playable(key: key, name: name, isVideo: false, samples: { try PcmReader.open(MemorySource(source.read(entry)), entry.name) }, address: { nil })
    }

    override func open() throws -> RandomSource { MemorySource(try source.read(entry)) }

    override func text() -> ShownText {
        let preview = ResourceFiles.preview(source, entry)
        return ShownText(text: preview.text, note: preview.note)
    }
}
