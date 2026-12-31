import SwiftUI

/// Shows the header of signed programs of the PS3.
@MainActor @Observable
final class SelfTool: Tool {
    /// The report of one file.
    struct Report: Identifiable {
        let id = UUID()
        let file: String
        let text: String
        let place: String
        let blocks: [Block]

        init(file: String, text: String) {
            self.file = file
            self.text = text
            place = text.substringBefore("\n")
            let content = text.substringAfter("\n", "").trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
            blocks = content.components(separatedBy: "\n\n").enumerated().map { Block(id: $0, text: $1) }
        }
    }

    /// A part of a report. Its first line is the title.
    struct Block: Identifiable {
        let id: Int
        let title: String
        let text: String
        /// Number of lines, to divide the blocks between columns.
        let size: Int

        init(id: Int, text: String) {
            self.id = id
            title = text.substringBefore("\n")
            self.text = text.substringAfter("\n", "").trimEnd()
            size = self.text.utf8.count { $0 == 10 } + 4
        }
    }

    /// Everything that was read, the newest file at the end.
    private(set) var reports: [Report] = []
    /// The first report of the last files, nil when the page shows their errors first.
    private(set) var newest: UUID?

    override var page: AnyView { AnyView(SelfPage(tool: self)) }

    var text: String { reports.map(\.text).joined(separator: SelfReport.separator) }

    override func open(_ files: [StorageEntry]) {
        if isFree() { read(files.onlyFiles) }
    }

    func choose() {
        launch { self.open(await AppHost.shared.pickers.files()) }
    }

    private func read(_ files: [StorageFile]) {
        if files.isEmpty { return }
        launch {
            guard let (new, errors) = await self.load(t("Reading the files"), work: { try Self.read(files, $0) }) else { return }
            if !errors.isEmpty { self.result = ToolResult(errors.joined(separator: "\n"), state: .bad) }
            if new.isEmpty { return }
            self.reports += new
            // The new report comes into view, and the errors above it when there are some.
            self.newest = errors.isEmpty ? new[0].id : nil
        }
    }

    private nonisolated static func read(_ files: [StorageFile], _ operation: Operation) throws -> (reports: [Report], errors: [String]) {
        var reports: [Report] = []
        var errors: [String] = []
        for file in files {
            let found = try SelfReport.of([file], operation: operation)
            errors += found.errors
            if !found.text.isEmpty { reports.append(Report(file: file.name, text: found.text)) }
        }
        return (reports, errors)
    }

    func save() {
        guard let last = reports.last else { return }
        let name = FileNames.clean(last.file + ".txt"), content = text, output = AppHost.shared.output, dialogs = AppHost.shared.dialogs
        launch {
            await self.perform(t("Saving {0}", name), kind: .short) { operation in
                let folder = try output.open()
                guard let free = try dialogs.ask(operation, { await $0.nameFor(folder, name) }) else { return nil }
                return ToolResult(t("The report was saved."), files: [try folder.write(free, content.utf8Bytes)])
            }
        }
    }

    func clear() {
        reports = []
        newest = nil
        clearResult()
    }
}

private struct SelfPage: View {
    let tool: SelfTool

    var body: some View {
        PageFrame(tool.info.name) {
            if tool.reports.isEmpty {
                ScrollContent {
                    Hint(tool.info.summary)
                    AppCard {
                        let help = t("EBOOT.BIN, SELF, SPRX and EDAT files. The page lists header, control information, segments and sections.")
                        EmptyState(.fileSearch, t("Choose a signed program"), help) {
                            PrimaryButton(t("Choose files"), icon: .folderOpen, enabled: !tool.isBusy) { tool.choose() }
                        }
                    }
                    JobPanel(tool: tool)
                }
            } else {
                SelfReports(tool: tool)
            }
        } actions: {
            if !tool.reports.isEmpty { SelfActions(tool: tool) }
        }
    }
}

private struct SelfActions: View {
    let tool: SelfTool

    var body: some View {
        BarAction(.plus, t("Add files")) { tool.choose() }.disabled(tool.isBusy)
        BarAction(.copy, t("Copy")) { FileActions.copy(tool.text) }
        Menu {
            IconMenuItem(t("Save as text"), .save) { tool.save() }.disabled(tool.isBusy)
            IconMenuItem(t(mark("button", "Share")), .share2) { FileActions.shareText(tool.text) }
            IconMenuItem(t("Clear"), .trash, isDangerous: true) { tool.clear() }.disabled(tool.isBusy)
        } label: {
            Image(icon: .ellipsisVertical)
        }
        .accessibilityLabel(t("More options"))
    }
}

private struct SelfReports: View {
    let tool: SelfTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        // Every column has room for the lines of the tables.
        let columns = max(1, Int((width - 2 * Metrics.edge + Metrics.gap) / (340 + Metrics.gap)))
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.gap) {
                    if tool.hasPanel { JobPanel(tool: tool).id("panel") }
                    ForEach(tool.reports) { SelfReportView(report: $0, columns: columns).id($0.id) }
                }
                .padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: Metrics.edge))
            }
            .onChange(of: tool.reports.count) { if let newest = tool.newest { show(newest, reader) } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { show("panel", reader) } }
        }
    }

    private func show(_ part: some Hashable, _ reader: ScrollViewProxy) {
        // The new part gets its size with the next frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(part, anchor: .top) } }
    }
}

private struct SelfReportView: View {
    let report: SelfTool.Report
    let columns: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            VStack(alignment: .leading, spacing: 2) {
                Heading(report.file)
                if report.place != report.file { Hint(report.place) }
            }
            .padding(.top, 4)
            HStack(alignment: .top, spacing: Metrics.gap) {
                ForEach(Array(divided.enumerated()), id: \.offset) { _, blocks in VStack(spacing: Metrics.gap) { ForEach(blocks) { SelfBlock(block: $0) } } }
            }
        }
    }

    /// The blocks of each column. A block goes where most room is left.
    private var divided: [[SelfTool.Block]] {
        var parts = [[SelfTool.Block]](repeating: [], count: columns)
        for block in report.blocks {
            let sizes = parts.map { $0.reduce(0) { $0 + $1.size } }
            parts[sizes.firstIndex(of: sizes.min() ?? 0) ?? 0].append(block)
        }
        return parts
    }
}

private struct SelfBlock: View {
    let block: SelfTool.Block

    var body: some View {
        AppCard(spacing: 8) {
            Heading(block.title)
            // The columns only stand below each other when the lines do not wrap.
            ScrollView(.horizontal) { CodeText(block.text) }.scrollBounceBehavior(.basedOnSize, axes: .horizontal).environment(\.layoutDirection, .leftToRight)
        }
    }
}
