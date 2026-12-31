import SwiftUI

/// The page for images of memory cards: first the choice of an image, then its folders and files.
struct MemoryCardPage: View {
    @Bindable var tool: MemoryCardTool

    var body: some View {
        Group {
            if let card = tool.card, let folder = tool.folder { OpenMemoryCard(tool: tool, card: card, folder: folder) } else { MemoryCardStart(tool: tool) }
        }
        .window($tool.draft, onDismiss: tool.createConfirmed) { MemoryCardDraft(tool: tool, image: $0) }
    }
}

// MARK: Without a card

private struct MemoryCardStart: View {
    let tool: MemoryCardTool

    var body: some View {
        if tool.recent.isEmpty {
            ToolPage(tool) { start }
        } else {
            ToolPage(tool) { start } side: { MemoryCardRecent(tool: tool) }
        }
    }

    private var start: some View {
        AppCard {
            EmptyState(.memoryStick, t("Open a PS2 memory card"), t("Image files of PCSX2, the PS3 and Open PS2 Loader, for example Mcd001.ps2.")) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { buttons }
                    VStack(spacing: 8) { buttons }
                }
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        PrimaryButton(t("Open image"), icon: .folderOpen, enabled: !tool.isBusy) { tool.chooseImage() }
        SecondaryButton(t("New image"), icon: .filePlus, enabled: !tool.isBusy) { tool.startDraft() }
    }
}

private struct MemoryCardRecent: View {
    let tool: MemoryCardTool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupTitle(t("Recently used"))
            ListCard {
                ForEach(Array(tool.recent.enumerated()), id: \.element.id) { i, image in
                    if i > 0 { RowDivider() }
                    HStack(spacing: 0) {
                        ListRow(
                            image.name, text: image.place == image.name ? "" : image.place, enabled: !tool.isBusy,
                            leading: { IconView(.memoryStick).foregroundStyle(palette.accentText) }, action: { tool.openRecent(image) }
                        )
                        IconAction(.x, t("Remove {0}", image.name)) { tool.forget(image) }.padding(.trailing, 4)
                    }
                }
            }
        }
    }
}

private struct MemoryCardDraft: View {
    let tool: MemoryCardTool
    @Bindable var image: MemoryCardTool.NewImage

    var body: some View {
        SlidingPage(t("New memory card image")) {
            ChoiceInput(t("For use with"), selected: Binding { image.kind } set: { image.choose($0) }, choices: CardKind.allCases) { $0.label }
            if image.kind.sizes.count > 1 {
                let help = image.megabytes > 8 ? t("Games are made for cards with 8 MB. Some report an error with larger ones.") : ""
                ChoiceInput(t("Size"), selected: $image.megabytes, choices: image.kind.sizes, help: help) { CardKind.sizeLabel($0) }
            }
            TextInput(t("Name"), text: $image.name)
            OutputRow()
            PrimaryButton(t("Create"), icon: .filePlus, enabled: !tool.isBusy, isWide: true) { tool.confirmDraft() }
        }
    }
}

// MARK: An open card

private struct OpenMemoryCard: View {
    let tool: MemoryCardTool
    let card: ImageCard
    let folder: CardFolder

    var body: some View {
        let count = tool.selection.count
        PageFrame(count > 0 ? t(count, "{0} selected", "{0} selected", count) : Texts.inOrder(card.name)) {
            MemoryCardColumns(tool: tool, card: card, folder: folder)
        } actions: {
            if count > 0 {
                BarAction(.listChecks, t("Select all or none")) { tool.selectAll() }
                BarAction(.x, t("Close")) { tool.selectNone() }
            } else {
                BarAction(.folderPlus, t("New folder")) { tool.createFolder() }.disabled(tool.isBusy)
                MemoryCardMenu(tool: tool, card: card)
            }
        }
    }
}

private struct MemoryCardMenu: View {
    let tool: MemoryCardTool
    let card: ImageCard

    var body: some View {
        Menu {
            Group {
                IconMenuItem(t("Read the card again"), .refreshCw) { Task { await tool.readAgain() } }
                IconMenuItem(t("Save card as image"), .save) { tool.saveImage() }
                if FileActions.canShare(card.file) { IconMenuItem(t(mark("button", "Share")), .share2) { tool.share() } }
            }
            .disabled(tool.isBusy)
            IconMenuItem(t("Details"), .info) { tool.showDetails() }
            Divider()
            Group {
                IconMenuItem(t("Format card"), .trash, isDangerous: true) { tool.format() }
                IconMenuItem(t("Close"), .x) { tool.close() }
            }
            .disabled(tool.isBusy)
        } label: {
            Image(icon: .ellipsisVertical)
        }
        .accessibilityLabel(t("More options"))
    }
}

/// Phones have the space of the card above the list and the buttons at the lower edge, wide screens have both beside the list.
private struct MemoryCardColumns: View {
    let tool: MemoryCardTool
    let card: ImageCard
    let folder: CardFolder
    @Environment(\.pageWidth) private var width

    var body: some View {
        if width >= Metrics.widePage {
            let left = min(width * 0.42, 400)
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        MemoryCardSpace(card: card, info: folder.info)
                        MemoryCardButtons(tool: tool, width: left - Metrics.edge - Metrics.gap / 2)
                        JobPanel(tool: tool)
                    }
                    .padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: Metrics.gap / 2))
                }
                .frame(width: left)
                MemoryCardList(tool: tool, folder: folder, leading: Metrics.gap / 2) { EmptyView() }
            }
        } else {
            MemoryCardList(tool: tool, folder: folder) { MemoryCardSpace(card: card, info: folder.info).padding(.bottom, Metrics.gap) }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        JobDock(tool: tool)
                        RowDivider()
                        MemoryCardButtons(tool: tool, width: width - 2 * Metrics.edge).padding(.horizontal, Metrics.edge).padding(.vertical, 10)
                    }
                    .background(palette.bgCard, ignoresSafeAreaEdges: .bottom)
                }
        }
    }
}

/// Place and free space of the card.
private struct MemoryCardSpace: View {
    let card: ImageCard
    let info: CardInfo

    var body: some View {
        let used = info.size - info.free
        AppCard(spacing: 10) {
            HStack(spacing: 12) {
                IconPlate(.memoryStick, palette.accentText, palette.accentSoft)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("{0} used, {1} free of {2}", ByteSize.format(used), ByteSize.format(info.free), ByteSize.format(info.size)))
                        .font(.subheadline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                    if card.file.location != card.name { Hint(card.file.location, maxLines: 2) }
                }
            }
            let part = Double(used) / Double(max(1, info.size))
            JobBar(fraction: part, color: part > 0.95 ? palette.warn : palette.accent).accessibilityHidden(true)
        }
    }
}

/// The main actions: for the open folder, or for the selected entries.
private struct MemoryCardButtons: View {
    /// The room that a button needs beside its text.
    private static let frame: CGFloat = 62

    let tool: MemoryCardTool
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let words = WordWidth.longest([t("Add files"), t("Add folder"), t("Extract"), t("Delete")], .subheadline, textSize)
        let layout = (width - 8) / 2 >= words + Self.frame ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
        layout {
            if tool.selection.isEmpty {
                PrimaryButton(t("Add files"), icon: .filePlus, enabled: !tool.isBusy, isWide: true) { tool.addFiles() }
                SecondaryButton(t("Add folder"), icon: .folderInput, enabled: !tool.isBusy, isWide: true) { tool.addFolder() }
            } else {
                PrimaryButton(t("Extract"), icon: .download, enabled: !tool.isBusy, isWide: true) { tool.extract() }
                SecondaryButton(t("Delete"), icon: .trash, enabled: !tool.isBusy, isDangerous: true, isWide: true) { tool.delete() }
            }
        }
    }
}

private struct MemoryCardList<Head: View>: View {
    let tool: MemoryCardTool
    let folder: CardFolder
    var leading = Metrics.edge
    @ViewBuilder let head: Head

    var body: some View {
        let hasParent = !folder.path.isEmpty, last = folder.entries.count - 1
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                head
                MemoryCardReadingBar(isReading: tool.isReading)
                LazyVStack(alignment: .leading, spacing: 0) {
                    if hasParent { MemoryCardParentRow(tool: tool, path: folder.path).cardPart(isFirst: true, isLast: folder.entries.isEmpty) }
                    ForEach(Array(folder.entries.enumerated()), id: \.element.path) { i, entry in
                        MemoryCardRow(tool: tool, entry: entry)
                            .cardPart(isFirst: i == 0 && !hasParent, isLast: i == last)
                            .contextMenu { MemoryCardRowMenu(tool: tool, entry: entry) }
                    }
                }
                .scrollTargetLayout()
                if folder.entries.isEmpty {
                    let help = hasParent ? t("Add the files of a saved game.") : t("Add the folder of a saved game, for example BASLUS-20062.")
                    EmptyState(.folderOpen, t("Nothing here yet"), help)
                }
            }
            .frame(maxWidth: Metrics.column)
            .padding(EdgeInsets(top: 6, leading: leading, bottom: 20, trailing: Metrics.edge))
            .frame(maxWidth: .infinity)
        }
        .scrollPosition(id: Binding { tool.place } set: { tool.keep($0, folder) }, anchor: .top)
        .refreshable { await tool.readAgain() }
        // Each folder has a list of its own, which starts at the top or at the place where the user has left it.
        .id(folder.path)
    }
}

private struct MemoryCardParentRow: View {
    let tool: MemoryCardTool
    let path: String

    var body: some View {
        ListRow(
            t("Parent folder"), text: "/" + path, enabled: !tool.isBusy, leading: { IconView(.arrowUp, size: 24).foregroundStyle(palette.accentText) },
            action: { tool.openParent() }
        )
    }
}

/// A tap opens a folder and selects a file. While something is selected, it selects everything.
private struct MemoryCardRow: View {
    let tool: MemoryCardTool
    let entry: CardEntry

    var body: some View {
        let isSelecting = !tool.selection.isEmpty, isSelected = tool.selection.contains(entry.path)
        HStack(spacing: 0) {
            Button { if entry.isFolder && !isSelecting { tool.openFolder(entry.path) } else { tool.toggle(entry) } } label: {
                HStack(spacing: 14) {
                    if isSelecting {
                        CheckMark(isOn: isSelected, enabled: !tool.isBusy)
                    } else {
                        IconView(entry.isFolder ? .folder : .file, size: 24).foregroundStyle(entry.isFolder ? palette.accentText : palette.fgDim)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Texts.inOrder(entry.name)).font(.body).foregroundStyle(palette.fg).lineLimit(2)
                        Hint(Texts.listOf([entry.size.map { Texts.inOrder(ByteSize.format($0)) }, entry.modified.map { Dates.dateTime($0) }]), maxLines: 2)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 8))
                .frame(minHeight: 56)
                .contentShape(.rect)
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityHint(entry.isFolder && !isSelecting ? t("Open") : t("Select"))
            if !isSelecting {
                Menu { MemoryCardRowMenu(tool: tool, entry: entry) } label: {
                    Image(icon: .ellipsisVertical).foregroundStyle(palette.fgDim).frame(width: 48, height: 48).contentShape(.rect)
                }
                .accessibilityLabel(t("More options"))
            }
        }
        .disabled(tool.isBusy)
    }
}

private struct MemoryCardRowMenu: View {
    let tool: MemoryCardTool
    let entry: CardEntry

    var body: some View {
        Group {
            IconMenuItem(t("Extract"), .download) { tool.extract([entry]) }
            IconMenuItem(t("Select"), .listChecks) { tool.toggle(entry) }
            IconMenuItem(t("Delete"), .trash, isDangerous: true) { tool.delete([entry]) }
        }
        .disabled(tool.isBusy)
    }
}

/// Shows that the app is still reading, but only when it takes longer than usual.
private struct MemoryCardReadingBar: View {
    let isReading: Bool
    @State private var isShown = false

    var body: some View {
        ZStack { if isShown { JobBar(fraction: nil).padding(.bottom, Metrics.gap) } }
            .task(id: isReading) {
                if isReading { try? await Task.sleep(for: .milliseconds(400)) }
                if !Task.isCancelled { isShown = isReading }
            }
    }
}
