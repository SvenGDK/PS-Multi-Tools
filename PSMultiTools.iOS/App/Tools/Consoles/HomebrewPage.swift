import SwiftUI

/// The list of the homebrew. On wide screens the open one stands beside it, on narrow ones it has a page of its own.
struct HomebrewPage: View {
    let tool: HomebrewTool

    var body: some View { PageFrame(tool.info.name) { HomebrewColumns(tool: tool) } }
}

private struct HomebrewColumns: View {
    let tool: HomebrewTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        let isWide = width >= Metrics.widePage && tool.state.isConnected
        let entry = tool.entry
        HStack(alignment: .top, spacing: 0) {
            HomebrewList(tool: tool, isWide: isWide, hasPanel: !isWide || entry == nil).frame(width: isWide ? width * 0.42 : nil)
            if isWide {
                if let entry {
                    HomebrewDetails(tool: tool, entry: entry, isWide: true)
                } else {
                    EmptyState(.gamepad2, t("Choose a homebrew"), t("Its settings and files appear here."))
                }
            }
        }
        .onChange(of: width, initial: true) { tool.isWide = width >= Metrics.widePage }
    }
}

/// The open homebrew on a narrow screen.
struct HomebrewDetailsPage: View {
    let tool: HomebrewTool
    /// Stays on the page while it slides away.
    @State private var last: HomebrewEntry?

    var body: some View {
        let entry = tool.entry ?? last
        PageFrame(entry?.name ?? tool.info.name) { if let entry { DetailsColumn(tool: tool, entry: entry) } }
            .onChange(of: tool.entry.map(ObjectIdentifier.init), initial: true) { if let entry = tool.entry { last = entry } }
    }
}

/// Notices when the user unfolds the device. Then the list shows this homebrew beside itself.
private struct DetailsColumn: View {
    let tool: HomebrewTool
    let entry: HomebrewEntry
    @Environment(\.pageWidth) private var width

    var body: some View { HomebrewDetails(tool: tool, entry: entry).onChange(of: width) { tool.isWide = width >= Metrics.widePage } }
}

// MARK: The list

private struct HomebrewList: View {
    let tool: HomebrewTool
    let isWide: Bool
    let hasPanel: Bool

    var body: some View {
        let state = tool.state
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        Hint(tool.info.summary)
                        if state.isConnected {
                            ExpandCard(ConsoleInfo.of(.ps5).name, summary: state.text) { ConnectionFields(tool: tool) }
                        } else {
                            AppCard { ConnectionFields(tool: tool) }
                        }
                        if hasPanel { JobPanel(tool: tool).id(PanelPlace.id) }
                    }
                    if let entries = state.entries { installed(entries) }
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        WebPagesCard(tool: tool)
                        ConsoleBackupCard(backups: tool.backups, enabled: !tool.isBusy) { tool.restore() }
                    }
                    .padding(.top, Metrics.gap)
                }
                .listMargins(isWide: isWide, trailing: isWide ? Metrics.gap / 2 : Metrics.edge)
            }
            .scrollDismissesKeyboard(.interactively)
            .pullToRefresh(state.isConnected) { await tool.refresh() }
            .movesToPanel(of: tool, reader, isOn: hasPanel)
            // The start of the list tells what has become of a homebrew that the user has deleted on its own page.
            .onChange(of: tool.opened) { if tool.opened == nil && tool.hasPanel { DispatchQueue.main.async { reader.scrollTo(PanelPlace.id) } } }
        }
    }

    @ViewBuilder
    private func installed(_ entries: [HomebrewEntry]) -> some View {
        GroupTitle(t("Installed")) { LinkButton(t("Add or update"), icon: .folderPlus, enabled: !tool.isBusy) { tool.install() } }
        if entries.isEmpty {
            EmptyState(.gamepad2, t("No homebrew in /data/homebrew or on USB drives."), t("\"Add or update\" copies a homebrew folder from this device to /data/homebrew."))
        }
        ForEach(entries, id: \.item.path) { entry in
            HomebrewRow(tool: tool, entry: entry, isSelected: isWide && entry.item.path == tool.opened)
                .cardPart(isFirst: entry === entries.first, isLast: entry === entries.last)
        }
    }
}

private struct ConnectionFields: View {
    let tool: HomebrewTool

    var body: some View {
        let isOther = tool.state.isConnected && tool.console.host != tool.connected?.host
        ConsoleField(state: tool.console, enabled: !tool.isBusy)
        if isOther { Hint(tool.state.text) }
        Hint(t("Send the ftpsrv payload or turn on the FTP server of etaHEN. Its port is found automatically. The start page and the file browser need the websrv payload."))
        if tool.state.isConnected && !isOther {
            SecondaryButton(t("Read again"), icon: .refreshCw, enabled: !tool.isBusy) { tool.connect() }
        } else {
            PrimaryButton(t("Connect"), icon: .plugZap, enabled: !tool.isBusy, isWide: true) { tool.connect() }
        }
    }
}

private struct HomebrewRow: View {
    let tool: HomebrewTool
    let entry: HomebrewEntry
    let isSelected: Bool

    var body: some View {
        ListRow(entry.name, text: entry.item.path, leading: { GameIcon(entry.icon, .gamepad2, size: 48) }, trailing: {
            if tool.drafts[entry.item.path] != nil { Text(t("not saved")).font(.footnote).foregroundStyle(palette.warn) }
            IconView(.chevronRight, size: 18).foregroundStyle(palette.fgMuted)
        }, action: { tool.open(entry) })
            .background(isSelected ? palette.accentSoft : .clear)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .contextMenu {
                if let command = entry.command {
                    Button { tool.start(entry, command) } label: { Label { Text(t("Start on the console")) } icon: { Image(icon: .play) } }.disabled(tool.isBusy)
                }
                Button(role: .destructive) { tool.delete(entry) } label: { Label { Text(t("Delete")) } icon: { Image(icon: .trash) } }.disabled(tool.isBusy)
            }
    }
}

/// The pages of websrv for the browser of this device.
private struct WebPagesCard: View {
    let tool: HomebrewTool

    var body: some View {
        ListCard {
            CardRow(t("Start page"), t("Starts homebrew and games from the browser"), .circlePlay, trailing: .externalLink) { tool.browse(WebSrv.startPage) }
            RowDivider()
            CardRow(t("File browser"), t("Shows the files of the PS5 in the browser, read-only"), .folderTree, trailing: .externalLink) { tool.browse(WebSrv.fileBrowser) }
        }
    }
}

// MARK: One homebrew

/// Everything about one homebrew, with the bar that saves its changes.
private struct HomebrewDetails: View {
    let tool: HomebrewTool
    let entry: HomebrewEntry
    /// True beside the list.
    var isWide = false

    var body: some View {
        let content = tool.part.content
        let parts = tool.partsOf(entry)
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        if !isInRow { JobPanel(tool: tool).id(PanelPlace.id) }
                        HeaderCard(tool: tool, entry: entry)
                        if parts.count > 1 { ChipChoice(selected: Binding { tool.part } set: { tool.choose($0, entry) }, choices: parts) { $0.label } }
                        if content == nil { ValuesCard(tool: tool, entry: entry) }
                    }
                    .padding(.bottom, Metrics.gap)
                    if let content { FileList(tool: tool, entry: entry, content: content) { file in show(file, reader) } }
                }
                .listMargins(isWide: isWide, leading: isWide ? Metrics.gap / 2 : Metrics.edge)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { if let content { await tool.loadFiles(entry, content) } else { await tool.refresh() } }
            .movesToPanel(of: tool, reader, isOn: tool.jobFile == nil)
            // There is more room for the files that the filter finds.
            .onChange(of: tool.filter.isEmpty) { if !tool.filter.isEmpty { withAnimation(.snappy) { reader.scrollTo(FileList.filterId, anchor: .top) } } }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            let count = tool.drafts[entry.item.path]?.count ?? 0
            ChangesBar(t(count, "{0} change", "{0} changes", count), isShown: count > 0) {
                IconAction(.undo2, t("Undo all"), enabled: !tool.isBusy) { tool.undoAll(entry) }
                PrimaryButton(t("Save homebrew.js"), icon: .save, enabled: !tool.isBusy) { tool.save(entry) }.keyboardShortcut("s")
            }
        }
        // Another homebrew starts at the top.
        .id(entry.item.path)
    }

    /// True while the row of a file shows the progress of its job.
    private var isInRow: Bool {
        guard let file = tool.jobFile, tool.part.content != nil else { return false }
        return tool.listing?.files?.contains { $0.path == file } == true
    }

    /// Shows a file as a whole after the user has opened it.
    private func show(_ file: FtpEntry, _ reader: ScrollViewProxy) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(file.path) } }
    }
}

private struct HeaderCard: View {
    let tool: HomebrewTool
    let entry: HomebrewEntry

    var body: some View {
        AppCard {
            HStack(spacing: 14) {
                GameIcon(entry.icon, .gamepad2, size: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text(Texts.inOrder(entry.name)).font(.headline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                    Hint(entry.item.path).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let command = entry.command {
                PrimaryButton(t("Start on the console"), icon: .play, enabled: !tool.isBusy) { tool.start(entry, command) }
            } else {
                PrimaryButton(t("Open websrv"), icon: .externalLink, enabled: !tool.isBusy) { tool.browse(WebSrv.startPage) }
                Hint(t("The script of this homebrew starts it on the start page of websrv."))
            }
            FlowRow {
                SecondaryButton(t("Replace icon"), icon: .image, enabled: !tool.isBusy) { tool.replaceIcon(entry) }
                SecondaryButton(t("Delete"), icon: .trash, enabled: !tool.isBusy, isDangerous: true) { tool.delete(entry) }
            }
        }
    }
}

/// The values of homebrew.js.
private struct ValuesCard: View {
    let tool: HomebrewTool
    let entry: HomebrewEntry

    var body: some View {
        let fields = ScriptField.allCases.filter { entry.values[$0] != nil }
        AppCard {
            if !entry.item.hasScript {
                Hint(t("This homebrew has no homebrew.js, so there is nothing to set. websrv starts its eboot.elf directly."))
            } else if fields.isEmpty {
                if tool.isBusy { JobBar(fraction: nil) } else { Hint(t("This homebrew.js has no values that you can change here.")) }
            } else {
                ForEach(fields, id: \.self) { field in
                    let draft = tool.draftOf(entry, field)
                    EditorInput(
                        field.label, text: Binding { tool.draftOf(entry, field) ?? entry.values[field] ?? "" } set: { tool.edit(entry, field, $0) },
                        help: entry.helpOf(field, draft ?? entry.values[field] ?? ""),
                        error: draft.flatMap { HomebrewTool.problemOf(field, $0) }, enabled: !tool.isBusy, isCode: field.isCode, lines: field == .arguments || field == .environment ? 8 : 1
                    )
                }
                let missing = ScriptField.allCases.filter { entry.values[$0] == nil }
                if !missing.isEmpty { Hint(Texts.titled(t("Not in this script"), Texts.listOf(missing.map(\.label)))) }
            }
        }
    }
}

// MARK: ROMs and media files

private struct FileList: View {
    static let filterId = "filter"
    /// Longer lists have a filter.
    private static let many = 15

    let tool: HomebrewTool
    let entry: HomebrewEntry
    let content: HomebrewContent
    /// The user has opened a file.
    let onOpen: (FtpEntry) -> Void

    var body: some View {
        let listing = tool.listing
        let files = listing?.files
        let hasFilter = (files?.count ?? 0) > Self.many
        VStack(alignment: .leading, spacing: 8) {
            Hint(entry.folderOf(content) ?? "")
            SecondaryButton(t("Add files"), icon: .plus, enabled: !tool.isBusy && files != nil) { tool.upload(entry, content) }
        }
        .padding(.bottom, Metrics.gap)
        if hasFilter {
            SearchInput(text: Binding { tool.filter } set: { tool.filter = $0 }, placeholder: t("Filter")).padding(.bottom, Metrics.gap).id(Self.filterId)
        }
        if let error = listing?.error {
            AppCard {
                ErrorText(error)
                SecondaryButton(t("Try again"), icon: .refreshCw) { tool.launch { await tool.loadFiles(entry, content) } }
            }
        } else if let files, let folder = listing?.folder {
            let shown = hasFilter ? files.filter { $0.path == tool.jobFile || $0.path.containsIgnoreCase(tool.filter.trim()) } : files
            if files.isEmpty {
                EmptyState(.folderOpen, t("The folder is empty."), t("Add files from this device."))
            } else if shown.isEmpty {
                Hint(t("Nothing matches the filter.")).padding(.vertical, 12)
            }
            ForEach(shown, id: \.path) { file in
                FileRow(tool: tool, entry: entry, content: content, file: file, folder: folder, onOpen: onOpen)
                    .cardPart(isFirst: file.path == shown.first?.path, isLast: file.path == shown.last?.path)
            }
        } else {
            JobBar(fraction: nil)
        }
    }
}

/// A ROM or media file on the console. A tap opens it.
private struct FileRow: View {
    let tool: HomebrewTool
    let entry: HomebrewEntry
    let content: HomebrewContent
    let file: FtpEntry
    let folder: String
    let onOpen: (FtpEntry) -> Void

    var body: some View {
        let hasPictures = content == .roms
        let picture = hasPictures ? tool.pictures.cached(file) : nil
        let isWorking = tool.jobFile == file.path
        let isOpen = isWorking || tool.openFile == file.path
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { tool.toggle(file) }
                if tool.openFile == file.path { onOpen(file) }
            } label: {
                HStack(spacing: 12) {
                    if hasPictures { RomPicture(picture: picture, size: 44) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Texts.inOrder(file.name)).font(.body).foregroundStyle(palette.fg).lineLimit(isOpen ? 5 : 2)
                        Hint(Texts.listOf([ByteSize.format(file.size), place]), maxLines: isOpen ? 5 : 1)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    IconView(.chevronDown, size: 20).foregroundStyle(palette.fgDim).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 60)
                .contentShape(.rect)
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityHint(isOpen ? t("Close") : t("Open"))
            if isOpen {
                HStack(alignment: .top, spacing: 12) {
                    if let picture { RomPicture(picture: picture, size: 112) }
                    VStack(alignment: .leading, spacing: 8) {
                        if isWorking { FileProgress(tool: tool) } else { buttons(hasPicture: picture != nil) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(EdgeInsets(top: 4, leading: 12, bottom: 12, trailing: 12))
            }
        }
        .task(id: "\(tool.pictures.version) \(file.path)") { if hasPictures { await tool.pictures.load(entry, file) } }
    }

    /// The subfolder of the file.
    private var place: String { RemotePath.folderOf(file.path).removePrefix(folder.trimEnd("/")).trimEnd("/").trimStart("/") }

    @ViewBuilder
    private func buttons(hasPicture: Bool) -> some View {
        ErrorText(tool.fileProblem)
        FlowRow {
            if content == .roms {
                SecondaryButton(hasPicture ? t("Replace picture") : t("Add picture"), icon: .image, enabled: !tool.isBusy) { tool.replacePicture(entry, file) }
            }
            SecondaryButton(t("Delete"), icon: .trash, enabled: !tool.isBusy, isDangerous: true) { tool.deleteFile(content, file) }
        }
    }
}

private struct FileProgress: View {
    let tool: HomebrewTool

    var body: some View {
        if let job = tool.job {
            Hint(job.status, maxLines: 3)
            JobBar(fraction: job.progress.fraction)
            if !job.isStopping {
                if !job.amount.isEmpty { Hint(job.amount).monospacedDigit() }
                SecondaryButton(t("Cancel")) { tool.cancel() }
            }
        }
    }
}

/// Covers have many different forms, so the whole picture is visible.
private struct RomPicture: View {
    let picture: CGImage?
    let size: CGFloat

    var body: some View {
        ZStack {
            palette.bgControl
            if let picture {
                Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFit()
            } else {
                IconView(.gamepad2, size: size * 0.45).foregroundStyle(palette.fgMuted)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
