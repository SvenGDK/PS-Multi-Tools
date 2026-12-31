import SwiftUI

/// The work of an extractor with the options that the page has now. All functions run on a worker thread, so every job gets its own object.
protocol PackageExtraction {
    /// Reads what the page shows of the package. Fails with the reason why the package does not belong here.
    func read(_ chosen: ChosenPackage) throws -> PackageCard

    /// Lists the files for the selection.
    func list(_ chosen: ChosenPackage, _ operation: Operation) throws -> [ListedFile]

    /// Writes the files.
    /// - Parameters:
    ///   - paths: The chosen files, nil for all.
    ///   - target: Creates the folder. The tool calls it after opening the package, so a wrong passcode leaves no empty folder.
    func extract(_ chosen: ChosenPackage, _ paths: Set<String>?, _ operation: Operation, _ target: () throws -> StorageFolder) throws -> ToolResult

    /// The place of a file in the new folder.
    func targetOf(_ path: String) -> String
}

extension PackageExtraction {
    func targetOf(_ path: String) -> String { path }
}

/// Extracts a package: the file, its card, the options of the tool, and a list for those who only need some of the files.
@MainActor @Observable
class ExtractorTool: PackageTool {
    let source = PackageState()
    @ObservationIgnored private(set) lazy var passcode = PasscodeState { [weak self] in self?.update() }

    private(set) var card: PackageCard?
    /// All files of the package, nil until the page has read them.
    private(set) var content: PackageFileList?
    private(set) var isListShown = false

    /// An option has changed while the page was reading the files.
    @ObservationIgnored private var isOutdated = false

    /// Name of the field for the package.
    var label: String { "" }

    /// A sentence below the field, nil for the usual one about split packages.
    var help: String? { nil }

    var extraction: PackageExtraction { preconditionFailure("Every extractor has its own work.") }

    /// Inputs between the card and the button, nil when there are none.
    var options: AnyView? { nil }

    override var page: AnyView { AnyView(ExtractorPage(tool: self)) }

    /// Parts of the package are missing, and the files are in them.
    private var isIncomplete: Bool { source.value?.problem != nil && card?.isLocked != true }

    /// False when the app cannot extract the files. The page says why.
    var isReadable: Bool { card != nil && passcode.problem == nil && passcode.error == nil && !isIncomplete }

    /// Fields stay usable while the page only reads.
    var isWorking: Bool { isBusy && job?.kind != .short }

    override func open(_ files: [StorageEntry]) {
        launch { [self] in
            guard isFree(), try await source.choose(files.onlyFiles), let chosen = source.value else { return }
            card = nil
            content = nil
            isListShown = false
            passcode.clear()
            let work = extraction
            card = await load(t("Reading {0}", chosen.file.name)) { _ in try work.read(chosen) }
            // An error about the chosen file belongs to its field.
            if card == nil { source.error = takeError() } else if !isIncomplete { await readFiles() }
            passcode.judge()
        }
    }

    private func readFiles() async {
        repeat {
            guard let chosen = source.value else { return }
            isOutdated = false
            content = nil
            let work = extraction
            let read = await load(t("Reading the files")) { operation in try readQuietly(operation) { SortedFiles(try work.list(chosen, $0)) } }
            passcode.problem = read == nil ? takeError() : nil
            content = read.map { PackageFileList($0) }
        } while isOutdated
    }

    /// Reads the files again after a change of an option.
    func update() {
        isOutdated = true
        if !isBusy && !isIncomplete && card != nil { launch { [self] in await readFiles() } }
    }

    func showFiles() {
        launch { [self] in
            if content == nil { await readFiles() }
            isListShown = content != nil
        }
    }

    /// Extracts the selected files, or all of them without a selection.
    func start() {
        launch { [self] in
            guard let chosen = source.require() else { return }
            let some = content?.chosen ?? []
            let paths = some.isEmpty ? nil : Set(some.map(\.path))
            let work = extraction, output = AppHost.shared.output
            let files = (paths == nil ? content?.files ?? [] : some).map { work.targetOf($0.path) }
            guard let name = await folderFor(folderNameOf(chosen.file.name), files, isAll: true) else { return }
            let done = await perform(t("Extracting the package")) { operation in try work.extract(chosen, paths, operation) { try packagesFolder(output).folder(name) } }
            if done != nil { content?.clear() }
        }
    }
}

private struct ExtractorPage: View {
    private static let search = "files.search"
    let tool: ExtractorTool
    /// The user has scrolled further than the beginning of the list.
    @State private var isScrolled = false

    var body: some View {
        let list = tool.isListShown ? tool.content : nil
        ScrollViewReader { reader in
            ListPage(tool, hasList: list != nil) {
                ExtractorCards(tool: tool)
            } list: {
                if let list {
                    VStack(alignment: .leading, spacing: 0) {
                        GroupTitle(t("Files"))
                        Hint(t("Select the files that you need. Without a selection the app extracts everything."))
                    }
                    .padding(.bottom, 8)
                    PackageFileSearch(list: list, enabled: !tool.isBusy) { move(reader, Self.search) }
                        .padding(.bottom, 8)
                        .id(Self.search)
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -1 } action: { isScrolled = $0 }
                    PackageFileRows(list: list, enabled: !tool.isBusy)
                }
            } bar: {
                if let list { PackageSelectionBar(list: list, action: t("Extract"), icon: .packageOpen, enabled: !tool.isBusy && tool.isReadable) { tool.start() } }
            }
            .onChange(of: list?.place) { old, new in
                guard let new, old?.list == new.list else { return }
                if let row = new.row { move(reader, row, .center) } else if isScrolled { move(reader, Self.search) }
            }
        }
    }

    private func move(_ reader: ScrollViewProxy, _ part: some Hashable, _ anchor: UnitPoint = .top) {
        DispatchQueue.main.async { withAnimation(.snappy) { reader.scrollTo(part, anchor: anchor) } }
    }
}

private struct ExtractorCards: View {
    let tool: ExtractorTool

    var body: some View {
        AppCard { PackageField(tool.source, tool.label, enabled: !tool.isBusy, help: tool.help) { tool.open($0) } }
        if let card = tool.card {
            GameCard(card.head) {
                if let content = tool.content { Hint(Texts.titled(t("Unpacked"), Texts.listOf([Counts.files(content.files.count), ByteSize.format(content.size)]))) }
            }
            if let warning = card.warning { WarningNotice(warning) }
            // An incomplete package gives an error for its files, too. One message is enough then.
            if let notice = tool.passcode.notice, card.warning == nil || tool.passcode.isNeeded { WarningNotice(notice) }
            if let options = tool.options { options }
        }
        AppCard {
            OutputRow(enabled: !tool.isBusy)
            if tool.card != nil, let chosen = tool.source.value { Hint(t("The files go into the folder {0}.", "\(packages)/\(folderNameOf(chosen.file.name))")) }
            PrimaryButton(t("Extract"), icon: .packageOpen, enabled: !tool.isBusy && (tool.source.value == nil || tool.isReadable), isWide: true) { tool.start() }
            if tool.isReadable && !tool.isListShown { SecondaryButton(t("Choose files"), icon: .listChecks, enabled: !tool.isBusy, isWide: true) { tool.showFiles() } }
        }
    }
}
