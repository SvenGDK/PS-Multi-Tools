import SwiftUI

struct LibraryPage: View {
    let tool: LibraryTool
    @State private var showsFolders = false

    var body: some View {
        PageFrame(tool.info.name) {
            if tool.folders.isEmpty {
                ScrollContent {
                    EmptyState(.layoutGrid, t("Add a folder with backups"), t("The app finds games, packages and disc images of all consoles in it, also in subfolders.")) {
                        PrimaryButton(t("Add folder"), icon: .folderPlus) { Task { await tool.addFolder() } }
                    }
                    if let result = tool.result, !result.isEmpty { ResultCard(result: result) { tool.result = nil } }
                }
            } else {
                LibraryContent(tool: tool)
            }
        } actions: {
            if !tool.folders.isEmpty {
                BarAction(.folderOpen, t("Folders")) { showsFolders = true }
                Menu {
                    Picker(t("Sort: {0}", tool.order.label), selection: Binding { tool.order } set: { tool.sort($0) }) {
                        ForEach(LibraryOrder.allCases, id: \.self) { Text(t("Sort: {0}", $0.label)).tag($0) }
                    }
                    Divider()
                    EditorCommand(t("Read again"), .refreshCw) { tool.readAgain() }.disabled(tool.isBusy)
                } label: {
                    Image(icon: .ellipsisVertical)
                }
                .accessibilityLabel(t("More options"))
            }
        }
        .window(isPresented: $showsFolders) { LibraryFolders(tool: tool) }
        .onChange(of: [DataFile.ps1Titles, .ps2Titles].map { AppHost.shared.dataFiles.countOf($0) }) { tool.readNewTitles() }
    }
}

private struct ShownBackup: Identifiable {
    let entry: LibraryEntry

    var id: ObjectIdentifier { ObjectIdentifier(entry) }
}

/// The covers, and the details of one backup: beside them on wide pages, in a window over them on narrow ones.
private struct LibraryContent: View {
    /// Pages from this width on show the details beside the covers.
    private static let detailsPage: CGFloat = 840
    private static let detailsWidth: CGFloat = 380
    let tool: LibraryTool
    @Environment(\.pageWidth) private var width
    /// What the user wants to do as soon as the window is closed.
    @State private var next: (() -> Void)?

    var body: some View {
        let isWide = width >= Self.detailsPage
        let side = isWide ? tool.selected : nil
        HStack(alignment: .top, spacing: 0) {
            LibraryGrid(tool: tool, open: side).environment(\.pageWidth, width - (side == nil ? 0 : Self.detailsWidth))
            if let side {
                ScrollView {
                    AppCard {
                        LibraryDetails(tool: tool, entry: side, onClose: { tool.select(nil) }) { action in
                            tool.select(nil)
                            action()
                        }
                    }
                    .padding(EdgeInsets(top: 6, leading: 0, bottom: 20, trailing: Metrics.edge))
                }
                .frame(width: Self.detailsWidth)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: side == nil)
        .searchable(text: Binding { tool.search } set: { tool.find($0) }, placement: .navigationBarDrawer(displayMode: .automatic), prompt: t("Filter by title or ID"))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .window(Binding { isWide ? nil : tool.selected.map(ShownBackup.init) } set: { if $0 == nil { tool.select(nil) } }, onDismiss: runNext) { shown in
            EditorSheet(shown.entry.console.label) {
                LibraryDetails(tool: tool, entry: shown.entry) { action in
                    // Another page or question can only appear when this window is gone.
                    next = action
                    tool.select(nil)
                }
            }
        }
    }

    private func runNext() {
        let action = next
        next = nil
        action?()
    }
}

/// The folders of the library.
private struct LibraryFolders: View {
    let tool: LibraryTool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        EditorSheet(t("Folders")) {
            if !tool.folders.isEmpty {
                ListCard {
                    ForEach(Array(tool.folders.enumerated()), id: \.element) { i, folder in
                        let problem = tool.missing[folder.address]
                        if i > 0 { RowDivider() }
                        ListRow(folder.name, text: problem ?? "", maxTextLines: nil) {
                            IconView(problem == nil ? .folder : .triangleExclamationPoint, size: 20).foregroundStyle(problem == nil ? palette.fgDim : palette.warn)
                        } trailing: {
                            HStack(spacing: 0) {
                                if problem != nil { IconAction(.folderOpen, t("Choose folder"), enabled: !tool.isBusy) { add(insteadOf: folder) } }
                                IconAction(.x, t(mark("button", "Remove {0}"), folder.name), enabled: !tool.isBusy) { tool.removeFolder(folder) }
                            }
                            .padding(.trailing, -10)
                        }
                    }
                }
            }
            Hint(t("A folder that you remove only leaves this list. The app deletes no files."))
            PrimaryButton(t("Add folder"), icon: .folderPlus, enabled: !tool.isBusy, isWide: true) { add() }
        }
    }

    private func add(insteadOf old: LibraryFolder? = nil) {
        // The page behind this window shows what is found.
        Task { if await tool.addFolder(insteadOf: old) { dismiss() } }
    }
}

// The covers

private struct LibraryGrid: View {
    let tool: LibraryTool
    /// The backup with its details beside the covers.
    let open: LibraryEntry?
    @Environment(\.pageWidth) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let shown = tool.shown
        let showsConsole = shown.consoles.count > 1 && tool.console == nil
        // Two columns on a phone, more on wide pages.
        let least: CGFloat = textSize.isAccessibilitySize ? 240 : width >= Metrics.widePage ? 138 : 150
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.gap) {
                    LibraryTop(tool: tool)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: least), spacing: Metrics.gap, alignment: .top)], alignment: .leading, spacing: 16) {
                        ForEach(shown.entries, id: \.key) { CoverTile(tool: tool, entry: $0, showsConsole: showsConsole, isOpen: $0.key == open?.key) }
                    }
                    .padding(.horizontal, Metrics.edge)
                    if shown.entries.isEmpty && shown.isComplete && !tool.isBusy && (shown.total > 0 || tool.missing.isEmpty) { LibraryNothing(tool: tool) }
                }
                .padding(EdgeInsets(top: 6, leading: 0, bottom: 24, trailing: 0))
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await tool.readAll() }
            .onChange(of: open?.key) {
                guard let key = open?.key else { return }
                // The details take room from the covers, and the open one can move out of sight.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { withAnimation(.snappy) { reader.scrollTo(key) } }
            }
        }
    }
}

/// Everything above the covers.
private struct LibraryTop: View {
    let tool: LibraryTool
    @State private var showsSkipped = false

    var body: some View {
        let shown = tool.shown
        VStack(alignment: .leading, spacing: 10) {
            if shown.consoles.count > 1 {
                ChipLine {
                    Chip(t("All consoles"), isSelected: tool.console == nil) { tool.show(nil) }
                    ForEach(shown.consoles, id: \.id) { item in Chip("\(item.id.label) (\(item.count))", isSelected: tool.console == item.id) { tool.show(item.id) } }
                }
            }
            // With one group there is nothing to choose.
            if shown.filters.count > 2 {
                ChipLine {
                    ForEach(shown.filters, id: \.name) { filter in
                        Chip("\(filter.label) (\(filter.count))", isSelected: tool.filter == filter.name) { tool.choose(filter.name) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                if tool.isBusy, let job = tool.job { ProgressCard(job: job) { tool.cancel() } }
                if let result = tool.result, !result.isEmpty { ResultCard(result: result) { tool.result = nil } }
                ForEach(tool.folders.filter { tool.missing[$0.address] != nil }, id: \.self) { folder in
                    WarningNotice(Texts.titled(folder.name, tool.missing[folder.address] ?? "")) {
                        FlowRow(spacing: 20) {
                            LinkButton(t("Read again"), icon: .refreshCw, enabled: !tool.isBusy) { tool.readAgain() }
                            LinkButton(t("Choose folder"), icon: .folderOpen, enabled: !tool.isBusy) { Task { await tool.addFolder(insteadOf: folder) } }
                        }
                    }
                }
                if !tool.skipped.isEmpty && !tool.isBusy {
                    Button { showsSkipped = true } label: {
                        HStack(spacing: 12) {
                            IconView(.info, size: 20).foregroundStyle(palette.fgDim)
                            Text(t(tool.skipped.count, "{0} item was skipped", "{0} items were skipped", tool.skipped.count)).font(.subheadline).foregroundStyle(palette.fgDim)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            IconView(.chevronRight, size: 18).foregroundStyle(palette.fgMuted)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(minHeight: 48)
                        .background(palette.bgControl, in: .rect(cornerRadius: Metrics.controlCorner))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Metrics.edge)
        }
        .window(isPresented: $showsSkipped) { SkippedSheet(items: tool.skipped) }
    }
}

private struct SkippedSheet: View {
    let items: [LibraryTool.Skipped]

    var body: some View {
        EditorSheet(t("Skipped items")) {
            Hint(t("These files look like backups but could not be read."))
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Texts.inOrder(item.path)).font(.subheadline).foregroundStyle(palette.fg).textSelection(.enabled)
                        Hint(item.reason)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct LibraryNothing: View {
    let tool: LibraryTool

    var body: some View {
        if tool.shown.total > 0 {
            EmptyState(.listFilter, t("Nothing matches the filter.")) {
                SecondaryButton(t("Show all")) {
                    tool.find("")
                    tool.show(nil)
                }
            }
        } else {
            EmptyState(.folderSearch, t("The app found no backups and no packages."), t("Choose another folder or copy backups into this one."))
        }
    }
}

private struct CoverTile: View {
    let tool: LibraryTool
    let entry: LibraryEntry
    let showsConsole: Bool
    let isOpen: Bool

    var body: some View {
        Button { tool.select(entry) } label: {
            VStack(alignment: .leading, spacing: 2) {
                CoverView(tool.covers, entry)
                    .overlay { if isOpen { RoundedRectangle(cornerRadius: Metrics.controlCorner).strokeBorder(palette.accent, lineWidth: 2) } }
                    .overlay(alignment: .topLeading) {
                        if showsConsole { CoverBadge { Text(entry.console.label).font(.caption2.weight(.semibold)).foregroundStyle(palette.fgDim) } }
                    }
                    .overlay(alignment: .topTrailing) {
                        if let note = entry.note {
                            CoverBadge { IconView(.triangleExclamationPoint, size: 15).foregroundStyle(palette.warn) }.accessibilityElement().accessibilityLabel(note)
                        }
                    }
                Text(Texts.inOrder(entry.title)).font(.subheadline).foregroundStyle(palette.fg).lineLimit(2).padding(.top, 4)
                Hint(entry.subtitle, maxLines: 2)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .contextMenu { LibraryCommands(tool: tool, entry: entry) }
    }
}

/// A small sign in a corner of a cover.
private struct CoverBadge<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background { palette.solid.overlay(palette.bgPopup) }
            .clipShape(.rect(cornerRadius: 6))
            .padding(6)
    }
}
