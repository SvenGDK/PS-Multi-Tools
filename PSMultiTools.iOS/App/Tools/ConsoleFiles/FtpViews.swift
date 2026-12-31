import QuickLook
import SwiftUI

/// An action for one or several entries.
struct FtpAction: Identifiable {
    let label: String
    let icon: AppIcon
    var isDangerous = false
    /// Short words that fit below an icon in the bar for the selection.
    var isMain = false
    let run: @MainActor () -> Void

    var id: String { label }

    @MainActor
    static func of(_ tool: FtpTool, _ session: FtpTool.Session, _ entries: [FtpEntry]) -> [FtpAction] {
        var actions: [FtpAction] = []
        let single = entries.count == 1 ? entries[0] : nil
        if let single, !single.isFolder {
            actions.append(FtpAction(label: t("Open"), icon: .externalLink) { tool.open(single) })
            if tool.canEdit(single) { actions.append(FtpAction(label: t("Edit"), icon: .pencil) { tool.edit(single) }) }
        }
        actions.append(FtpAction(label: t("Download"), icon: .download, isMain: true) { tool.download(entries) })
        if let single, !single.isFolder { actions.append(FtpAction(label: t(mark("button", "Share")), icon: .share2) { tool.share(single) }) }
        if let single { actions.append(FtpAction(label: t("Rename"), icon: .textCursorInput) { tool.rename(single) }) }
        actions.append(FtpAction(label: t("Copy path"), icon: .copy, isMain: true) { tool.copyPath(entries) })
        if session.offersRights { actions.append(FtpAction(label: t("Permissions"), icon: .keyRound) { tool.changeRights(entries) }) }
        actions.append(FtpAction(label: t("Delete"), icon: .trash, isDangerous: true, isMain: true) { tool.delete(entries) })
        return actions
    }
}

struct FtpPage: View {
    let tool: FtpTool

    var body: some View { if let session = tool.session { BrowserPage(tool: tool, session: session) } else { ConnectPage(tool: tool) } }
}

/// The first page: which console, and how to reach it.
private struct ConnectPage: View {
    let tool: FtpTool

    var body: some View {
        let state = tool.console
        let address = Binding { state.address } set: { AppHost.shared.settings.setConsole(state.console, $0) }
        ToolPage(tool, hasPanel: false) {
            if let draft = tool.draft {
                Notice(t("The changes to {0} are not saved.", "\(draft.name) (\(draft.address ?? ""))"), .pencil, palette.warn, palette.warnSoft) {
                    LinkButton(t("Discard changes"), icon: .trash, enabled: !tool.isReading) { tool.discardDraft() }
                }
            }
            AppCard {
                let help = t("Start {0} on the {1}, enter its IP address and connect.", FtpServer.of(state.console).name, ConsoleInfo.of(state.console).name)
                ConsoleField(state: state, enabled: !tool.isReading, help: help) { tool.problem = nil }
                if let problem = tool.problem { Notice(problem.text, .circleExclamationPoint, palette.bad, palette.badSoft) }
                if tool.isReading {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Hint(t("Connecting"))
                            JobBar(fraction: nil)
                        }
                        SecondaryButton(t("Cancel")) { tool.stopReading() }
                    }
                } else {
                    PrimaryButton(t("Connect"), icon: .plugZap, isWide: true) { tool.connect() }
                }
            }
            ExpandCard(t("User name and password"), summary: state.address.user.nilIfEmpty ?? t("Most consoles accept any name.")) {
                Hint(t("Most consoles accept any name."))
                TextInput(t("User name"), text: address.user, placeholder: "anonymous", enabled: !tool.isReading, isCode: true)
                PasswordInput(t("Password"), text: address.password, enabled: !tool.isReading)
            }
            Transfers(tool: tool)
        }
    }
}

/// The files of the console.
private struct BrowserPage: View {
    let tool: FtpTool
    let session: FtpTool.Session

    var body: some View {
        let folder = tool.folder
        let count = folder.selected.count
        PageFrame(folder.isSelecting ? t(count, "{0} selected", "{0} selected", count) : tool.info.name) {
            BrowserContent(tool: tool, session: session)
        } actions: {
            if folder.isSelecting {
                BarAction(.listChecks, t("Select all")) { folder.selectAll() }.disabled(count == folder.shown.count)
                BarAction(.x, t("Select none")) { folder.endSelection() }
            } else {
                BarAction(.search, t("Filter by name")) { withAnimation(.snappy) { folder.setFilter(folder.filter == nil ? "" : nil) } }
                SortMenu(folder: folder)
                MoreMenu(tool: tool, session: session)
            }
        }
    }
}

private struct SortMenu: View {
    let folder: FtpFolder

    var body: some View {
        Menu {
            ForEach(FtpOrder.allCases, id: \.self) { order in
                let isUsed = order == folder.sorting.order
                Button { folder.sort(order) } label: {
                    // The arrow shows the direction. A second tap on the same order turns it around.
                    if isUsed { Label { Text(order.label) } icon: { Image(icon: folder.sorting.isDescending ? .arrowDown : .arrowUp) } } else { Text(order.label) }
                }
                .accessibilityAddTraits(isUsed ? .isSelected : [])
            }
        } label: {
            Image(icon: .arrowUpDown)
        }
        .accessibilityLabel(t("Sort"))
    }
}

private struct MoreMenu: View {
    let tool: FtpTool
    let session: FtpTool.Session

    var body: some View {
        let folder = tool.folder
        let isFavorite = session.favorites.has(folder.path)
        Menu {
            Section {
                item(t("Select"), .circleCheck) { folder.startSelection() }.disabled(folder.shown.isEmpty)
                item(t("Select all"), .listChecks) { folder.selectAll() }.disabled(folder.shown.isEmpty)
                item(t("New folder"), .folderPlus) { tool.addFolder() }
                if folder.path != "/" { item(isFavorite ? t("Remove from favorites") : t("Add to favorites"), .star) { session.favorites.set(folder.path, isFavorite: !isFavorite) } }
                item(t("Read again"), .refreshCw) { tool.refresh() }
            }
            Section {
                item(t("Send FTP command"), .terminal) { tool.sendCommand() }
                if session.console != .ps3 { item(t("Make system folders writable"), .lockOpen) { tool.remount() } }
                item(t("Disconnect"), .unplug) { tool.disconnect() }
            }
        } label: {
            Image(icon: .ellipsisVertical)
        }
        .accessibilityLabel(t("More options"))
    }

    private func item(_ text: String, _ icon: AppIcon, action: @escaping () -> Void) -> some View { Button(action: action) { Label { Text(text) } icon: { Image(icon: icon) } } }
}

/// An entry that is open in a window.
private struct ShownEntry: Identifiable {
    let entry: FtpEntry

    var id: String { entry.path }
}

private struct BrowserContent: View {
    let tool: FtpTool
    let session: FtpTool.Session
    @State private var hasPlaces = false
    /// Runs when the window with the details is closed. A question of the action could not appear before.
    @State private var next: FtpAction?
    @Environment(\.pageWidth) private var width

    var body: some View {
        @Bindable var tool = tool
        let isWide = width >= Metrics.widePage
        // The list keeps its place in both forms of the page, so nothing jumps when the user unfolds or turns the device.
        HStack(spacing: 0) {
            FileArea(tool: tool, session: session, isWide: isWide) { hasPlaces = true }
            if isWide { SideArea(tool: tool, session: session).frame(width: (width * 0.4).rounded()) }
        }
        .window(Binding { isWide ? nil : tool.details.map(ShownEntry.init) } set: { if $0 == nil { tool.details = nil } }, onDismiss: runNext) { shown in
            EntrySheet(tool: tool, session: session, entry: shown.entry) { action in
                next = action
                tool.details = nil
            }
            .themed
        }
        .window(isPresented: Binding { hasPlaces && !isWide } set: { hasPlaces = $0 }) { PlacesSheet(tool: tool, session: session).themed }
        .cover(Binding { tool.editor } set: { _ in }) { FtpEditor(tool: tool, open: $0).themed }
        .preview($tool.preview)
    }

    private func runNext() {
        let action = next
        next = nil
        action?.run()
    }
}

/// The way to the open folder, the list, and the button for uploads.
private struct FileArea: View {
    let tool: FtpTool
    let session: FtpTool.Session
    let isWide: Bool
    let onPlaces: () -> Void
    @State private var hasKeyboard = false

    var body: some View {
        let folder = tool.folder
        let hasPanel = (tool.isBusy && tool.job?.isShown == true) || tool.result != nil || !tool.waiting.isEmpty || !tool.sideJobs.isEmpty
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                if folder.filter != nil {
                    HStack(spacing: 4) {
                        SearchInput(text: Binding { folder.filter ?? "" } set: { folder.setFilter($0) }, placeholder: t("Filter by name"), takesFocus: true)
                        IconAction(.x, t("Close")) { withAnimation(.snappy) { folder.setFilter(nil) } }
                    }
                    .padding(EdgeInsets(top: 4, leading: Metrics.edge, bottom: 4, trailing: 8))
                } else {
                    HStack(spacing: 0) {
                        IconAction(.arrowUp, t("Parent folder"), enabled: folder.path != "/", tint: palette.accentText) { tool.goUp() }
                        PathLine(console: ConsoleInfo.of(session.console).name, path: folder.path) { tool.go($0) }
                        if !isWide { IconAction(.star, t("Frequently used folders"), action: onPlaces) }
                    }
                    .padding(.horizontal, 8)
                }
                ZStack { if tool.isReading && !tool.isPulled { JobBar(fraction: nil).padding(.horizontal, Metrics.edge) } }.frame(height: 6)
                if let text = tool.readingText { WaitingRow(text: text) { tool.stopReading() } }
                if let problem = tool.problem { ProblemNotice(tool: tool, problem: problem).padding(EdgeInsets(top: 4, leading: Metrics.edge, bottom: 6, trailing: Metrics.edge)) }
                if !isWide && folder.path == "/" && folder.filter == nil && !folder.isSelecting {
                    ChipLine { ForEach(FtpServer.of(session.console).places) { place in Chip(place.name, isSelected: false) { tool.go(place.path) } } }.padding(.vertical, 6)
                }
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) { RowDivider() }
            FtpEntryList(tool, session, isWide: isWide)
                .overlay(alignment: .top) { if folder.shown.isEmpty { EmptyList(folder: folder).allowsHitTesting(false) } }
                .ignoresSafeArea(.container, edges: .bottom)
                .overlay(alignment: .bottomTrailing) { if !folder.isSelecting && folder.filter == nil { UploadButton(tool: tool).padding(Metrics.edge) } }
            if !isWide {
                if folder.isSelecting { SelectionBar(actions: FtpAction.of(tool, session, folder.selected), enabled: !folder.selected.isEmpty) } else if hasPanel && !hasKeyboard { TransferPanel(tool: tool) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in hasKeyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in hasKeyboard = false }
    }
}

/// A console that sleeps or has a slow drive can need many seconds for an answer. After a moment, the user can stop that and stay where they are.
private struct WaitingRow: View {
    let text: String
    let onCancel: () -> Void
    @State private var isShown = false

    var body: some View {
        ZStack {
            Color.clear.frame(height: 0)
            if isShown {
                HStack(spacing: 12) {
                    Hint(text, maxLines: 2).frame(maxWidth: .infinity, alignment: .leading)
                    LinkButton(t("Cancel"), icon: .x, action: onCancel)
                }
                .padding(.horizontal, Metrics.edge)
            }
        }
        .task(id: text) {
            isShown = false
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { withAnimation(.snappy) { isShown = true } }
        }
    }
}

private struct EmptyList: View {
    let folder: FtpFolder

    var body: some View { if folder.isEmpty { EmptyState(.folderOpen, t("The folder is empty.")) } else { EmptyState(.search, t("Nothing matches the filter.")) } }
}

private struct ProblemNotice: View {
    let tool: FtpTool
    let problem: FtpTool.Problem

    var body: some View {
        Notice(problem.text, .circleExclamationPoint, palette.bad, palette.badSoft) {
            FlowRow(spacing: 20) {
                if let folder = problem.folder { LinkButton(t("Read again"), icon: .refreshCw) { tool.go(folder) } }
                LinkButton(t("Close"), icon: .x) { tool.problem = nil }
            }
        }
    }
}

/// Every folder on the way is a button.
private struct PathLine: View {
    let console: String
    let path: String
    let onOpen: (String) -> Void

    var body: some View {
        let names = path.components(separatedBy: "/").filter { !$0.isEmpty }
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    Crumb(name: console, isLast: names.isEmpty) { onOpen("/") }
                    ForEach(names.indices, id: \.self) { i in
                        IconView(.chevronRight, size: 14).foregroundStyle(palette.fgMuted)
                        Crumb(name: names[i], isLast: i == names.count - 1) { onOpen("/" + names[...i].joined(separator: "/")) }
                    }
                    Color.clear.frame(width: 1, height: 1).id("end")
                }
            }
            .onChange(of: path, initial: true) {
                // The new buttons get their size with the next frame.
                DispatchQueue.main.async { withAnimation(.snappy) { reader.scrollTo("end", anchor: .trailing) } }
            }
        }
        .frame(height: 48)
    }
}

/// A folder on the way. The last one is open already, so it is only a name.
private struct Crumb: View {
    let name: String
    let isLast: Bool
    let action: () -> Void

    var body: some View {
        if isLast { label.accessibilityAddTraits(.isHeader) } else { Button(action: action) { label }.buttonStyle(.borderless) }
    }

    private var label: some View {
        AtMost(width: 240) { Text(Texts.inOrder(name)).font(.subheadline.weight(.semibold)).foregroundStyle(isLast ? palette.fg : palette.accentText).lineLimit(1).truncationMode(.middle) }
            .padding(.horizontal, 8)
            .frame(minWidth: 40, minHeight: 44)
            .contentShape(.rect)
    }
}

/// Gives a view the width that it needs, up to a limit.
private struct AtMost: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(.unspecified)
        return size.width <= width ? size : subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
}

private struct UploadButton: View {
    let tool: FtpTool

    var body: some View {
        let isLarge = tool.folder.isAtTop
        Menu {
            Button { tool.chooseUpload(isFolder: false) } label: { Label { Text(t("Upload files")) } icon: { Image(icon: .filePlus) } }
            Button { tool.chooseUpload(isFolder: true) } label: { Label { Text(t("Upload folder")) } icon: { Image(icon: .folderInput) } }
            Button { tool.addFolder() } label: { Label { Text(t("New folder")) } icon: { Image(icon: .folderPlus) } }
        } label: {
            HStack(spacing: 8) {
                IconView(.upload, size: 20)
                if isLarge { Text(t("Upload")).font(.subheadline.weight(.semibold)).lineLimit(1) }
            }
            .foregroundStyle(palette.fgOnAccent)
            .padding(.horizontal, isLarge ? 20 : 16)
            .frame(minHeight: 52)
            .background(palette.accent, in: .capsule)
            .contentShape(.capsule)
        }
        .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
        .animation(.snappy, value: isLarge)
        .accessibilityLabel(t("Upload"))
    }
}

/// The actions for the selection, below the list where the thumb is.
private struct SelectionBar: View {
    let actions: [FtpAction]
    let enabled: Bool

    var body: some View {
        // Five buttons fit next to each other on the smallest phones only with short words.
        let first = actions.count <= 4 ? actions : actions.filter(\.isMain)
        let rest = actions.count <= 4 ? [] : actions.filter { !$0.isMain }
        VStack(spacing: 0) {
            RowDivider()
            HStack(alignment: .top, spacing: 0) {
                ForEach(first) { action in ActionButton(action: action) { action.run() } }
                if !rest.isEmpty {
                    Menu {
                        ForEach(rest) { action in Button { action.run() } label: { Label { Text(action.label) } icon: { Image(icon: action.icon) } } }
                    } label: {
                        ActionLabel(label: t("More options"), icon: .ellipsis, isDangerous: false)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.45)
        }
        .background { palette.solid.overlay(palette.bgCard).ignoresSafeArea(edges: .bottom) }
    }
}

private struct ActionButton: View {
    let action: FtpAction
    let run: () -> Void

    var body: some View { Button(action: run) { ActionLabel(label: action.label, icon: action.icon, isDangerous: action.isDangerous) }.buttonStyle(RowButtonStyle()).clipShape(.rect(cornerRadius: 12)) }
}

/// An icon with its word below.
private struct ActionLabel: View {
    let label: String
    let icon: AppIcon
    let isDangerous: Bool

    var body: some View {
        VStack(spacing: 5) {
            IconView(icon, size: 22).foregroundStyle(isDangerous ? palette.bad : palette.accentText)
            Text(label).font(.caption).foregroundStyle(isDangerous ? palette.bad : palette.fg).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .top)
        .contentShape(.rect)
    }
}

/// All actions at once, so nothing hides in a menu.
private struct ActionGrid: View {
    let actions: [FtpAction]
    let onAction: (FtpAction) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 130 : textSize > .xLarge ? 96 : 76), spacing: 4, alignment: .top)], spacing: 4) {
            ForEach(actions) { action in ActionButton(action: action) { onAction(action) } }
        }
    }
}

/// The right part of a wide page: what can be done with the selection or an entry, the transfers, and the folders that people look for.
private struct SideArea: View {
    let tool: FtpTool
    let session: FtpTool.Session

    var body: some View {
        let folder = tool.folder
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.gap) {
                if !folder.selected.isEmpty {
                    SelectionCard(tool: tool, session: session, entries: folder.selected)
                } else if let entry = tool.details {
                    AppCard { EntryDetails(tool: tool, session: session, entry: entry, onAction: { $0.run() }, onClose: { tool.details = nil }) }
                }
                Transfers(tool: tool)
                Places(tool: tool, session: session) { tool.go($0) }
            }
            .padding(EdgeInsets(top: 6, leading: Metrics.gap / 2, bottom: 20, trailing: Metrics.edge))
        }
        .scrollDismissesKeyboard(.immediately)
    }
}

private struct SelectionCard: View {
    let tool: FtpTool
    let session: FtpTool.Session
    let entries: [FtpEntry]

    var body: some View {
        let files = entries.filter { !$0.isFolder && !$0.isLink }
        AppCard {
            VStack(alignment: .leading, spacing: 2) {
                Heading(t(entries.count, "{0} selected", "{0} selected", entries.count))
                if !files.isEmpty { Hint(ByteSize.format(files.reduce(0) { $0 + $1.size })) }
            }
            ActionGrid(actions: FtpAction.of(tool, session, entries)) { $0.run() }
        }
    }
}

private struct EntryDetails: View {
    let tool: FtpTool
    let session: FtpTool.Session
    let entry: FtpEntry
    let onAction: (FtpAction) -> Void
    var onClose: (() -> Void)?

    var body: some View {
        HStack(spacing: FtpEntryRow.gap) {
            FtpEntryIcon(entry: entry)
            Text(Texts.inOrder(entry.name)).font(.headline).foregroundStyle(palette.fg).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if let onClose { IconAction(.x, t("Close"), action: onClose) }
        }
        .task(id: entry.path) { await tool.loadRights(entry) }
        ActionGrid(actions: FtpAction.of(tool, session, [entry]), onAction: onAction)
        DetailList(rows: rows)
    }

    private var rows: [DetailRow] {
        let details = Details()
        details.add(t("Type"), entry.isLink ? t("Link") : entry.isFolder ? t("Folder") : t("File"))
        if !entry.isFolder && !entry.isLink { details.add(t("Size"), ByteSize.format(entry.size)) }
        details.add(t("Modified"), entry.date)
        details.add(t("Permissions"), entry.rights)
        details.add(t("Owner"), entry.owner)
        details.add(t("Path"), entry.path)
        return details.rows
    }
}

/// The details of an entry as a window over the list.
private struct EntrySheet: View {
    let tool: FtpTool
    let session: FtpTool.Session
    let entry: FtpEntry
    let onAction: (FtpAction) -> Void

    var body: some View {
        SheetPage(title: t("Details")) { EntryDetails(tool: tool, session: session, entry: entry, onAction: onAction) }
    }
}

private struct PlacesSheet: View {
    let tool: FtpTool
    let session: FtpTool.Session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetPage(title: t("Folders")) {
            Places(tool: tool, session: session) {
                dismiss()
                tool.go($0)
            }
        }
    }
}

/// Own favorites and the folders that most people need.
private struct Places: View {
    let tool: FtpTool
    let session: FtpTool.Session
    let onOpen: (String) -> Void

    var body: some View {
        let favorites = session.favorites.paths
        if !favorites.isEmpty {
            Heading(t("Favorites"))
            ListCard {
                ForEach(favorites.indices, id: \.self) { i in
                    if i > 0 { RowDivider() }
                    let path = favorites[i]
                    HStack(spacing: 0) {
                        ListRow(RemotePath.nameOf(path), text: path, leading: { IconView(.star, size: 22).foregroundStyle(palette.accentText) }, action: { onOpen(path) })
                        IconAction(.x, t("Remove from favorites")) { session.favorites.set(path, isFavorite: false) }.padding(.trailing, 6)
                    }
                }
            }
        }
        Heading(t("Frequently used folders"))
        ListCard {
            let places = FtpServer.of(session.console).places
            ForEach(places.indices, id: \.self) { i in
                if i > 0 { RowDivider() }
                ListRow(places[i].name, text: places[i].path, leading: { IconView(.folder, size: 22).foregroundStyle(palette.accentText) }, action: { onOpen(places[i].path) })
            }
        }
    }
}

/// The transfers at the lower edge of a narrow page. The panel is only as high as its content, and the list keeps most of the room.
private struct TransferPanel: View {
    private static let most: CGFloat = 260

    let tool: FtpTool
    @State private var height: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            RowDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) { Transfers(tool: tool) }
                    .padding(.horizontal, Metrics.edge)
                    .padding(.vertical, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .frame(height: min(max(height, 60), Self.most))
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// The running transfer, the ones after it, and what has become of the last one.
private struct Transfers: View {
    let tool: FtpTool

    var body: some View {
        if tool.isBusy, let job = tool.job { ProgressCard(job: job) { tool.cancel() } }
        if let result = tool.result, !result.isEmpty { ResultCard(result: result) { tool.result = nil } }
        ForEach(tool.sideJobs) { job in ProgressCard(job: job) { AppHost.shared.jobs.cancel(job) } }
        if !tool.waiting.isEmpty { WaitingTransfers(tool: tool) }
        // The log needs room that the list could use, so it has to say more than the result.
        if tool.result != nil && tool.hasLog { LogCard(log: tool.log) }
    }
}

private struct WaitingTransfers: View {
    let tool: FtpTool

    var body: some View {
        AppCard(spacing: 4) {
            Heading(t("Waiting"))
            ForEach(tool.waiting) { transfer in
                HStack(spacing: 12) {
                    IconView(transfer.isUpload ? .upload : .download, size: 20).foregroundStyle(palette.fgDim).accessibilityHidden(false).accessibilityLabel(transfer.isUpload ? t("Upload") : t("Download"))
                    Text(Texts.inOrder(transfer.names)).font(.body).foregroundStyle(palette.fg).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    IconAction(.x, t("Remove")) { tool.remove(transfer) }
                }
            }
            if !tool.isTransferring { SecondaryButton(t("Continue"), icon: .play) { tool.runTransfers() } }
        }
    }
}

/// A text file of the console. It fills the screen and has its own way back, so nobody leaves it by accident.
private struct FtpEditor: View {
    let tool: FtpTool
    let open: FtpTool.OpenText
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        let document = open.document
        NavigationStack {
            VStack(spacing: 0) {
                // A phone that is turned sideways has only room for a few lines above an open keyboard.
                if height != .compact { Hint(open.entry.path, maxLines: 1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Metrics.edge).padding(.bottom, 4) }
                ZStack { if tool.isReading { JobBar(fraction: nil).padding(.horizontal, Metrics.edge) } }.frame(height: 6)
                if let problem = tool.problem { ProblemNotice(tool: tool, problem: problem).padding(.horizontal, Metrics.edge).padding(.bottom, 6) }
                LongTextField(document, open.entry.name).background(palette.bgSunken)
            }
            .background { palette.background.ignoresSafeArea() }
            .navigationTitle(open.entry.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("Close")) { tool.closeEditor() } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    BarAction(.undo2, t("Undo")) { document.undo() }.disabled(!document.canUndo)
                    BarAction(.redo2, t("Redo")) { document.redo() }.disabled(!document.canRedo)
                    Menu {
                        Button { document.find() } label: { Label { Text(t("Search")) } icon: { Image(icon: .search) } }
                        Button { document.wrapsLines.toggle() } label: { if document.wrapsLines { Label { Text(t("Wrap lines")) } icon: { Image(icon: .check) } } else { Text(t("Wrap lines")) } }
                            .accessibilityAddTraits(document.wrapsLines ? .isSelected : [])
                    } label: {
                        Image(icon: .ellipsisVertical)
                    }
                    .accessibilityLabel(t("More options"))
                    BarAction(.save, t("Save")) { tool.save(open) }.disabled(!document.hasChanges || tool.isReading).keyboardShortcut("s")
                }
            }
        }
        .overlay(alignment: .bottom) { ToastView() }
        .task(id: document.version) {
            if document.version == 0 { return }
            try? await Task.sleep(for: DraftStore.wait)
            if !Task.isCancelled { tool.keepDraft() }
        }
    }
}
