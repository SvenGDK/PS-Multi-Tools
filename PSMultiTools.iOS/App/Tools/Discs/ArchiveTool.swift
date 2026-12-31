import SwiftUI

/// The functions of the core for one kind of archive. They run on worker threads.
struct ArchiveKind {
    let read: (StorageFile) throws -> [ArchiveRow]
    /// Name of the folder for the files of an archive.
    let folderName: (String) -> String
    let existing: (StorageFile, StorageFolder, Set<Int>?, Operation) throws -> ExistingFiles?
    let extract: (StorageFile, JobFolder, Set<Int>?, Operation) throws -> JobOutcome
}

/// Base of the pages that list, extract and create archives. An archive can have 100,000 files, so its list creates rows only when they come into view.
@MainActor @Observable
class ArchiveTool: DiscTool {
    @ObservationIgnored private let kind: ArchiveKind

    let archive = FileState()
    private(set) var isCreating = false
    /// Nil without an open archive.
    private(set) var rows: [ArchiveRow]?
    /// Size of all files in the archive.
    private(set) var size = 0
    private(set) var query = ""
    /// Positions of the rows that fit the search.
    private(set) var shown: [Int] = []
    /// Changes when a search has new results. The list then starts at the first one.
    private(set) var searches = 0
    /// Positions of the ticked rows. Without a tick, the app extracts everything that the list shows.
    private(set) var selection: Set<Int> = []
    /// Name of the archive to create.
    let name = NameState()
    /// Changes when the user has to do something at the fields for creating. The page scrolls to them.
    private(set) var calls = 0

    init(_ info: ToolInfo, _ kind: ArchiveKind) {
        self.kind = kind
        super.init(info)
    }

    override var folderName: String { "Archives" }

    override var page: AnyView { AnyView(ArchivePage(tool: self)) }

    /// The fields for creating an archive.
    var createFields: AnyView { AnyView(EmptyView()) }

    /// More actions for an open archive, nil when there are none.
    var archiveActions: AnyView? { nil }

    /// Checks the fields for creating and starts the job.
    func create() {}

    func callFields() { calls += 1 }

    override func open(_ files: [StorageEntry]) {
        guard isFree(), let file = files.onlyFiles.first else { return }
        show(isCreating: false)
        archive.set(file)
        readArchive()
    }

    func show(isCreating: Bool) {
        if self.isCreating == isCreating { return }
        self.isCreating = isCreating
        clearJob()
    }

    func readArchive() {
        clearJob()
        showRows(nil)
        guard let file = archive.file else { return stopReading() }
        read({ [kind] _ in
            let rows = try kind.read(file)
            return (rows, rows.reduce(0) { $0 + $1.size })
        }) { [self] result in
            switch result {
            case let .success((rows, size)): showRows(rows, size)
            case let .failure(error): archive.error = describe(error)
            }
        }
    }

    private func showRows(_ found: [ArchiveRow]?, _ size: Int = 0) {
        rows = found
        self.size = size
        query = ""
        shown = Array((found ?? []).indices)
        selection = []
    }

    func search(_ text: String) {
        let text = Texts.withoutMarks(text)
        if text == query { return }
        query = text
        guard let rows else { return }
        let words = text.trim().lowercased()
        if words.isEmpty { return showFound(Array(rows.indices)) }
        Task {
            let found = await inBackground { rows.indices.filter { rows[$0].path.lowercased().contains(words) } }
            // The user may have typed another letter in the meantime.
            if query == text { showFound(found) }
        }
    }

    private func showFound(_ positions: [Int]) {
        shown = positions
        searches += 1
    }

    func select(_ position: Int, _ isOn: Bool) { if isOn { selection.insert(position) } else { selection.remove(position) } }

    /// Ticks the rows that the search shows.
    func selectAll() { selection.formUnion(shown) }

    func selectNone() { selection = [] }

    var canSelectMore: Bool { !isLocked && shown.contains { !selection.contains($0) } }

    /// Number of files to extract, nil for all of the archive.
    var chosenCount: Int? {
        if !selection.isEmpty { return selection.count < rows?.count ?? 0 ? selection.count : nil }
        return query.isBlank ? nil : shown.count
    }

    func extractFiles() {
        start { [self] in
            guard let file = archive.file else { return }
            let kind = kind, folder = kind.folderName(file.name)
            let positions = chosenCount == nil ? nil : selection.isEmpty ? Set(shown) : selection
            let target = try await findTarget()
            let question = try await inBackgroundThrowing {
                try (target?.find(folder) as? StorageFolder).flatMap { try kind.existing(file, $0, positions, Operation()) }
            }
            if let question {
                let action = question.paths.count == 1 ? t("Replace file") : t("Replace files")
                if await !AppHost.shared.dialogs.confirm(t("Replace files?"), question.question, action) { return }
            }
            await write(t("Extracting {0}", file.name)) { operation, output in try kind.extract(file, output.below(folder), positions, operation) }
        }
    }
}

private struct ArchivePage: View {
    let tool: ArchiveTool

    var body: some View {
        if tool.isCreating || tool.rows?.isEmpty != false {
            ToolPage(tool) {
                ArchiveTasks(tool: tool)
                if tool.isCreating {
                    AppCard { tool.createFields }.comesIntoView(on: tool.calls)
                    SaveCard(t("Create"), .packagePlus, enabled: !tool.isLocked) { tool.create() } content: { NameInput(tool.name, enabled: !tool.isLocked) }
                } else {
                    ArchiveCard(tool: tool)
                }
            }
        } else {
            ArchiveListPage(tool: tool)
        }
    }
}

private struct ArchiveTasks: View {
    let tool: ArchiveTool

    var body: some View {
        ChipChoice(
            selected: Binding { tool.isCreating } set: { tool.show(isCreating: $0) }, choices: [false, true], enabled: !tool.isLocked, icon: { $0 ? .packagePlus : .folderOpen }
        ) { $0 ? t("Create archive") : t("Open archive") }
    }
}

private struct ArchiveCard: View {
    let tool: ArchiveTool

    var body: some View {
        AppCard {
            FileInput(t(mark("PAK or STAR file", "Archive")), tool.archive, enabled: !tool.isLocked, canClear: true) { _ in tool.readArchive() }
            if tool.isReading { ReadingRow(t("Reading the file list")) }
            if tool.rows?.isEmpty == true { Hint(Counts.files(0)) }
            if tool.rows?.isEmpty == false, let actions = tool.archiveActions { actions }
            OutputRow(enabled: !tool.isLocked)
        }
    }
}

/// The page of an open archive. Wide screens show the list beside the cards, narrow ones below them.
private struct ArchiveListPage: View {
    let tool: ArchiveTool

    var body: some View {
        PageFrame(tool.info.name) { ArchiveColumns(tool: tool).editorBar { ExtractButton(tool: tool) } } actions: {
            if !tool.selection.isEmpty { BarAction(.x, t("Select none")) { tool.selectNone() }.disabled(tool.isLocked) }
            BarAction(.listChecks, t("Select all")) { tool.selectAll() }.disabled(!tool.canSelectMore)
        }
        .searchable(text: Binding { tool.query } set: { tool.search($0) }, placement: .navigationBarDrawer(displayMode: .always), prompt: t("Search"))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }
}

private struct ArchiveColumns: View {
    let tool: ArchiveTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        let isWide = width >= Metrics.widePage
        ScrollViewReader { reader in
            HStack(alignment: .top, spacing: 0) {
                if isWide {
                    ScrollContent(maxWidth: .infinity, trailing: Metrics.gap / 2) {
                        cards
                        JobPanel(tool: tool).id("panel")
                    }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if !isWide {
                            // The results of a search start at the top, right below the words.
                            if tool.query.isBlank { VStack(alignment: .leading, spacing: Metrics.gap) { cards }.padding(.bottom, Metrics.gap) }
                            JobPanel(tool: tool).padding(.bottom, tool.hasPanel ? Metrics.gap : 0).id("panel")
                        }
                        ArchiveTitle(tool: tool).id("list")
                        if let rows = tool.rows { ArchiveRows(tool: tool, rows: rows, shown: tool.shown) }
                    }
                    .frame(maxWidth: isWide ? .infinity : Metrics.column)
                    .padding(EdgeInsets(top: 6, leading: isWide ? Metrics.gap / 2 : Metrics.edge, bottom: 20, trailing: Metrics.edge))
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            // The list has its new length with the next frame.
            .onChange(of: tool.searches) { DispatchQueue.main.async { reader.scrollTo("list", anchor: .top) } }
            .onChange(of: tool.job?.id) { if tool.job?.kind != .short { showPanel(reader) } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { showPanel(reader) } }
        }
    }

    @ViewBuilder
    private var cards: some View {
        Hint(tool.info.summary)
        ArchiveTasks(tool: tool)
        ArchiveCard(tool: tool)
    }

    private func showPanel(_ reader: ScrollViewProxy) {
        Keyboard.close()
        // The panel gets its size with the next frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo("panel", anchor: .top) } }
    }
}

/// The number of files and their size, or those of the ticked ones.
private struct ArchiveTitle: View {
    let tool: ArchiveTool

    var body: some View {
        let rows = tool.rows ?? [], count = tool.selection.count
        GroupTitle(t("Content")) {
            if count == 0 {
                Hint(Texts.listOf([Counts.files(rows.count), ByteSize.format(tool.size)]))
            } else {
                Hint(t("{0} selected, {1}", Texts.number(count), ByteSize.format(tool.selection.reduce(0) { $0 + (rows.at($1)?.size ?? 0) })))
            }
        }
    }
}

private struct ArchiveRows: View {
    let tool: ArchiveTool
    let rows: [ArchiveRow]
    let shown: [Int]

    var body: some View {
        if shown.isEmpty { Hint(t("Nothing found.")).padding(.vertical, 8) }
        ForEach(shown.indices, id: \.self) { i in
            ArchiveRowView(tool: tool, row: rows[shown[i]], position: shown[i]).cardPart(isFirst: i == 0, isLast: i == shown.count - 1)
        }
    }
}

private struct ArchiveRowView: View {
    /// Longer checksums get a line of their own.
    private static let shortChecksum = 8

    let tool: ArchiveTool
    let row: ArchiveRow
    let position: Int

    var body: some View {
        let isTicked = Binding { tool.selection.contains(position) } set: { tool.select(position, $0) }
        CheckRow(row.path.substringAfterLast("/"), isOn: isTicked, text: details, enabled: !tool.isLocked)
    }

    /// The row has room for three lines, and a long checksum may need two of them.
    private var details: String {
        let folder = row.path.contains("/") ? row.path.substringBeforeLast("/") + "/" : nil, kind = row.kind.nilIfBlank, size = ByteSize.format(row.size)
        if row.checksum.count > Self.shortChecksum { return Texts.listOf([folder, kind, size]) + "\n" + row.checksum }
        return [folder, Texts.listOf([kind, size, row.checksum])].compactMap { $0 }.joined(separator: "\n")
    }
}

private struct ExtractButton: View {
    let tool: ArchiveTool

    var body: some View {
        let count = tool.chosenCount
        let text = count.map { t($0, "Extract {0} file", "Extract {0} files", $0) } ?? t("Extract all")
        PrimaryButton(text, icon: .folderOutput, enabled: !tool.isLocked && count != 0, isWide: true) { tool.extractFiles() }
    }
}
