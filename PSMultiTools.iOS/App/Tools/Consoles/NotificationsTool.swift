import SwiftUI

/// Adds shortcuts to the notification list of a PS5 and removes notifications.
@MainActor @Observable
final class NotificationsTool: Ps5FilesTool {
    let console = ConsoleState(.ps5, port: .ftp)
    let backups = ConsoleBackupList(NotificationDatabase.toolId)

    /// Exists from the first visit of a console on. By then the app knows the address of the start page for the browser.
    @ObservationIgnored private var editor: NotificationEditor?
    /// What the editor shows. It is loaded when there is a list.
    private(set) var state = NotificationState()
    var linkName = "" { didSet { linkError = nil } }
    var linkAddress = "" { didSet { linkError = nil } }
    private(set) var linkError: String?
    var pageName = "" { didSet { pageError = nil } }
    var pageAddress = "" { didSet { pageError = nil } }
    private(set) var pageError: String?
    var isListOpen = false
    var filter = ""

    override var page: AnyView { AnyView(NotificationsPage(tool: self)) }

    override func onShown() { launch { [self] in await backups.refresh() } }

    /// - Parameter isPulled: The user has pulled the list down.
    func read(isPulled: Bool = false) async {
        guard isFree(), let address = addressOf(console, isHidden: state.isLoaded)?.ftp else { return }
        let host = AppHost.shared.downloadServer.map { NotificationBookmark(name: "PS Multi Tools Host", url: $0 + "/ps5ex/") }
        let current = editor ?? NotificationEditor(backups: AppHost.shared.backups, host: host)
        if await !read(t("Load the notifications"), isPulled: isPulled, { try current.load(address, $0) }) { return }
        editor = current
        state = current.state.value
    }

    func save() {
        launch { [self] in
            guard let current = editor, let address = addressOf(console, isHidden: true)?.ftp else { return }
            if await !AppHost.shared.dialogs.confirm(t("Write the notifications"), current.saveQuestion(address.host), t("Write")) { return }
            await perform(t(mark("name of a running job", "Write the notifications")), kind: .console) { operation in
                let change = try current.save(address, operation)
                return ToolResult(change.message, files: [change.backup.folder])
            }
            state = current.state.value
            await backups.refresh()
        }
    }

    func restore() {
        launch { [self] in
            guard let address = addressOf(console, isHidden: state.isLoaded)?.ftp, let backup = await backups.choose() else { return }
            let isLoaded = editor != nil
            let current = editor ?? NotificationEditor(backups: AppHost.shared.backups)
            let question = current.restoreQuestion(backup, address.host)
            if await !AppHost.shared.dialogs.confirm(t("Restore the notifications"), question, t("Restore"), isDangerous: true) { return }
            await perform(t(mark("name of a running job", "Restore the notifications")), kind: .console) { operation in
                let message = try current.restore(backup, address, operation)
                if isLoaded {
                    // The list on the page shows what is on the console now. The console has its old list already, so a failure here is only worth a line in the log.
                    do { try current.load(address, operation) } catch where error is UserException || error is IOException { operation.log(describe(error)) }
                }
                return ToolResult(message)
            }
            if isLoaded { state = current.state.value }
            await backups.refresh()
        }
    }

    // MARK: Changes

    func edit(_ change: (NotificationEditor) -> Void) {
        guard let editor else { return }
        change(editor)
        state = editor.state.value
    }

    func addOwn() {
        edit { editor in
            let problem = editor.addLink(linkName, linkAddress)
            if problem == nil {
                linkName = ""
                linkAddress = ""
            }
            linkError = problem
        }
    }

    func addPage() {
        edit { editor in
            let problem = editor.addPage(pageName, pageAddress)
            if problem == nil {
                pageName = ""
                pageAddress = ""
            }
            pageError = problem
        }
    }

    /// Takes over one of the known addresses.
    func take(_ address: String) {
        linkAddress = address
        isListOpen = false
    }

    var knownAddresses: [String] { editor?.addresses(filter: filter) ?? [] }
}

private struct NotificationsPage: View {
    @Bindable var tool: NotificationsTool

    var body: some View {
        if tool.state.isLoaded {
            ListPage(tool, hasList: true) {
                ExpandCard(ConsoleInfo.of(.ps5).name, summary: tool.console.host) {
                    ConsoleField(state: tool.console, enabled: !tool.isBusy)
                    SecondaryButton(t("Read again"), icon: .refreshCw, enabled: !tool.isBusy) { tool.launch { await tool.read() } }
                }
                ShortcutCards(tool: tool)
                ConsoleBackupCard(backups: tool.backups, enabled: !tool.isBusy) { tool.restore() }
            } list: {
                NotificationRows(tool: tool)
            } bar: {
                let count = tool.state.changes.count
                ChangesBar(t(count, "{0} change", "{0} changes", count), isShown: count > 0) {
                    PrimaryButton(t("Write to console"), icon: .upload, enabled: !tool.isBusy) { tool.save() }.keyboardShortcut("s")
                }
            }
            .refreshable { await tool.read(isPulled: true) }
            .window(isPresented: $tool.isListOpen) { KnownAddresses(tool: tool) }
        } else {
            ToolPage(tool) {
                AppCard {
                    ConsoleField(state: tool.console, enabled: !tool.isBusy)
                    Hint(t("Start an FTP server on the console, for example etaHEN or the ftpsrv payload. Nothing changes before you write the new list."))
                    PrimaryButton(t("Load notifications"), icon: .bell, enabled: !tool.isBusy, isWide: true) { tool.launch { await tool.read() } }
                }
                ConsoleBackupCard(backups: tool.backups, enabled: !tool.isBusy) { tool.restore() }
            }
        }
    }
}

/// The ways to a new shortcut: the ready ones, an own one and the web browser.
private struct ShortcutCards: View {
    @Bindable var tool: NotificationsTool

    var body: some View {
        let state = tool.state
        CardSection(t("Add a shortcut"), help: t("Shortcuts are entries of the notification list that open a page of the PS5.")) {
            // With one user on the console there is nobody to choose.
            if state.users.count > 2, let user = state.user {
                ChoiceInput(
                    t("Who gets the new notifications"), selected: Binding { user } set: { user in tool.edit { $0.choose(user) } }, choices: state.users, enabled: !tool.isBusy
                ) { $0.label }
            }
            FlowRow {
                ForEach(NotificationDatabase.readyLinks, id: \.self) { link in
                    SecondaryButton(link.name.trimStart("\u{2605}"), icon: .plus, enabled: !tool.isBusy) { tool.edit { $0.add(link) } }
                }
            }
        }
        // The card opens again when the user has already typed something.
        ExpandCard(t("Custom shortcut"), summary: t("Opens another page of the system or a web page."), isOpenAtFirst: !tool.linkName.isEmpty || !tool.linkAddress.isEmpty) {
            TextInput(t("Name"), text: $tool.linkName, enabled: !tool.isBusy)
            TextInput(
                t("Address"), text: $tool.linkAddress, placeholder: "pssettings:play?function=network", error: tool.linkError, enabled: !tool.isBusy, isCode: true, keyboard: .URL
            )
            FlowRow {
                SecondaryButton(t("Known addresses"), icon: .list, enabled: !tool.isBusy) { tool.isListOpen = true }
                SecondaryButton(t("Add"), icon: .plus, enabled: !tool.isBusy) { tool.addOwn() }
            }
        }
        ExpandCard(t("Web browser"), summary: Texts.listOf(state.pages.map(\.name)), isOpenAtFirst: !tool.pageName.isEmpty || !tool.pageAddress.isEmpty) {
            Hint(t("Adds a notification that opens the web browser of the PS5 with these pages."))
            ForEach(Array(state.pages.enumerated()), id: \.offset) { _, page in
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Texts.inOrder(page.name)).font(.body).foregroundStyle(palette.fg).lineLimit(1)
                        Hint(page.url, maxLines: 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    IconAction(.x, t("Remove {0}", page.name), enabled: !tool.isBusy) { tool.edit { $0.removePage(page) } }
                }
            }
            if state.pages.isEmpty { Hint(t("Add at least one page for the web browser.")) }
            TextInput(t("Name of a new page"), text: $tool.pageName, enabled: !tool.isBusy)
            TextInput(t("Address"), text: $tool.pageAddress, placeholder: "https://", error: tool.pageError, enabled: !tool.isBusy, isCode: true, keyboard: .URL)
            FlowRow {
                LinkButton(t("Add page"), icon: .plus, enabled: !tool.isBusy) { tool.addPage() }
                SecondaryButton(t("Add web browser"), icon: .globe, enabled: !tool.isBusy && !state.pages.isEmpty) { tool.edit { $0.addBrowser() } }
            }
        }
    }
}

/// The changes that are not on the console yet, and the notifications that are.
private struct NotificationRows: View {
    let tool: NotificationsTool

    var body: some View {
        let state = tool.state
        if !state.changes.isEmpty {
            CardSection(t("Not written yet")) {
                ForEach(state.changes, id: \.identity) { change in ChangeRow(change: change, enabled: !tool.isBusy) { tool.edit { $0.takeBack(change) } } }
            }
            .padding(.bottom, Metrics.gap)
        }
        GroupTitle(t("On the console")) { Hint(state.countText) }
        if state.entries.isEmpty { EmptyState(.bellOff, t("This console has no notifications."), t("Add a shortcut and write it to the console.")) }
        ForEach(state.entries, id: \.id) { entry in
            let removal = state.changes.first { $0.entry == entry.id }
            EntryRow(entry: entry, isRemoved: removal != nil, enabled: !tool.isBusy) { tool.edit { if let removal { $0.takeBack(removal) } else { $0.remove(entry) } } }
                .cardPart(isFirst: entry.id == state.entries.first?.id, isLast: entry.id == state.entries.last?.id)
        }
    }
}

private extension PendingChange {
    var identity: ObjectIdentifier { ObjectIdentifier(self) }
}

private struct ChangeRow: View {
    let change: PendingChange
    let enabled: Bool
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            IconView(change.isRemoval ? .trash : .plus, size: 18).foregroundStyle(change.isRemoval ? palette.bad : palette.accentText).accessibilityHidden(false)
                .accessibilityLabel(change.isRemoval ? t("Remove") : t("Add"))
            VStack(alignment: .leading, spacing: 1) {
                Text(Texts.inOrder(change.text)).font(.body).foregroundStyle(palette.fg).lineLimit(2)
                Hint(change.detail, maxLines: 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            IconAction(.undo2, t("Undo this change"), enabled: enabled, action: onUndo)
        }
    }
}

private struct EntryRow: View {
    let entry: NotificationEntry
    let isRemoved: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Texts.inOrder(entry.text)).font(.body).foregroundStyle(isRemoved ? palette.fgMuted : palette.fg).lineLimit(2)
                if isRemoved { Hint(t("Will be removed.")) } else if !entry.address.isEmpty { Hint(entry.address, maxLines: 1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isRemoved {
                IconAction(.undo2, t("Undo this change"), enabled: enabled, tint: palette.accentText, action: action)
            } else {
                IconAction(.trash, t("Remove"), enabled: enabled, action: action)
            }
        }
        .padding(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 4))
        .frame(minHeight: 60)
    }
}

/// The list with the addresses of system pages.
private struct KnownAddresses: View {
    @Bindable var tool: NotificationsTool

    var body: some View {
        let found = tool.knownAddresses
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Hint(found.isEmpty ? t("Nothing matches the filter.") : t("Addresses that end with = need a value, for example a title ID.")).padding(.bottom, Metrics.gap)
                    ForEach(found, id: \.self) { address in
                        Button { tool.take(address) } label: {
                            Text(address)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(palette.fg)
                                .multilineTextAlignment(.leading)
                                .environment(\.layoutDirection, .leftToRight)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .buttonStyle(RowButtonStyle())
                        .cardPart(isFirst: address == found.first, isLast: address == found.last)
                    }
                }
                .padding(EdgeInsets(top: 8, leading: Metrics.edge, bottom: 20, trailing: Metrics.edge))
            }
            .background(palette.solid)
            .searchable(text: $tool.filter, placement: .navigationBarDrawer(displayMode: .always), prompt: t("Filter"))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .navigationTitle(t("Known addresses"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("Close")) { tool.isListOpen = false } } }
        }
        .themed
        .presentationDetents([.medium, .large])
    }
}
