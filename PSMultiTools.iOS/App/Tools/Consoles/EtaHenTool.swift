import SwiftUI

/// Edits the settings of etaHEN on a PS5.
@MainActor @Observable
final class EtaHenTool: Ps5FilesTool {
    let console = ConsoleState(.ps5, port: .ftp)
    let backups = ConsoleBackupList(EtaHenEditor.toolId)
    @ObservationIgnored private let editor = EtaHenEditor(backups: AppHost.shared.backups, copies: DiskFolder(AppFolders.caches.appendingPathComponent("etaHEN").path))

    /// The state of the editor. The page takes it over at once, so the number fields never lag behind the keyboard.
    private(set) var state = EtaHenState()

    /// The group with a wrong value. The page scrolls to it.
    var wrongGroup: String?

    override var page: AnyView { AnyView(EtaHenPage(tool: self)) }

    override func onShown() {
        launch { [self] in
            // The copy of the last visit shows the settings while the console is off.
            if !state.isLoaded && !isBusy {
                let editor = editor, host = console.host
                await inBackground { editor.loadCopy(host) }
                state = editor.state.value
            }
            await backups.refresh()
        }
    }

    func edit(_ change: (EtaHenEditor) -> Void) {
        change(editor)
        state = editor.state.value
    }

    /// A setting with its newest value.
    func itemOf(_ option: EtaHenOption) -> EtaHenItem { state.items.first { $0.option.key == option.key } ?? .of(option, nil) }

    /// - Parameter isPulled: The user has pulled the page down.
    func read(isPulled: Bool = false) async {
        guard isFree(), let address = addressOf(console, isHidden: state.isLoaded)?.ftp else { return }
        if let question = editor.loadQuestion(), await !AppHost.shared.dialogs.confirm(t("Load the settings again"), question, t("Load")) { return }
        let editor = editor
        await read(t("Load the etaHEN settings"), isPulled: isPulled) { try editor.load(address, $0) }
        state = editor.state.value
    }

    func save() {
        launch { [self] in
            guard let address = addressOf(console, isHidden: true)?.ftp else { return }
            let changed = state.items.filter(\.isChanged)
            if let wrong = changed.first(where: { $0.problem != nil }) {
                // The field itself says what is wrong, it only has to be on the screen.
                wrongGroup = wrong.option.group
                return
            }
            let names = Texts.sentence(Texts.firstOf(changed.map(\.option.label), most: 8))
            let question = t(changed.count, "This changes {0} setting on the PS5 at {1}:", "This changes {0} settings on the PS5 at {1}:", changed.count, address.host)
            if await !AppHost.shared.dialogs.confirm(t("Save to console"), question + "\n\n" + names, t("Save")) { return }
            let editor = editor
            await perform(t("Save the etaHEN settings"), kind: .console) { operation in
                let (message, backup) = try editor.save(address, operation)
                return ToolResult(message, files: [backup?.folder].compactMap { $0 })
            }
            state = editor.state.value
            await backups.refresh()
        }
    }

    func restore() {
        launch { [self] in
            guard let address = addressOf(console, isHidden: true)?.ftp, let backup = await backups.choose() else { return }
            let question = Texts.sentences(editor.restoreQuestion(backup, address.host), editor.loadQuestion())
            if await !AppHost.shared.dialogs.confirm(t("Restore the settings"), question, t("Restore")) { return }
            let editor = editor
            await perform(t("Restore the etaHEN settings"), kind: .console) { ToolResult(try editor.restore(backup, address, $0)) }
            state = editor.state.value
            await backups.refresh()
        }
    }
}

private struct EtaHenPage: View {
    let tool: EtaHenTool

    var body: some View {
        PageFrame(tool.info.name) {
            EtaHenContent(tool: tool).safeAreaInset(edge: .bottom, spacing: 0) {
                ChangesBar(tool.state.changeText, isShown: tool.state.changes > 0) {
                    IconAction(.undo2, t("Undo all"), enabled: !tool.isBusy) { tool.edit { $0.undoAll() } }
                    PrimaryButton(t("Save to console"), icon: .save, enabled: !tool.isBusy) { tool.save() }.keyboardShortcut("s")
                }
            }
        }
    }
}

/// The groups of the settings, in as many columns as fit.
private struct EtaHenContent: View {
    /// The unfolded iPhone Duo has room for two of them.
    private static let columnWidth: CGFloat = 300

    let tool: EtaHenTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        let state = tool.state
        let columns = state.isLoaded ? max(1, Int((width - 2 * Metrics.edge + Metrics.gap) / (Self.columnWidth + Metrics.gap))) : 1
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.gap) {
                    // These parts stay narrow enough to read.
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        Hint(tool.info.summary)
                        if !state.isLoaded { AppCard { ConnectionFields(tool: tool) } }
                        JobPanel(tool: tool).id(PanelPlace.id)
                    }
                    .frame(maxWidth: Metrics.column - 2 * Metrics.edge, alignment: .leading)
                    CardColumns(columns: columns) {
                        if state.isLoaded {
                            ExpandCard(ConsoleInfo.of(.ps5).name, summary: state.source) { ConnectionFields(tool: tool) }
                            ForEach(state.groups, id: \.group) { group in GroupCard(tool: tool, name: group.group, items: group.items).id(group.group) }
                        }
                        ConsoleBackupCard(backups: tool.backups, enabled: !tool.isBusy) { tool.restore() }
                    }
                }
                .listMargins(isWide: state.isLoaded)
            }
            .scrollDismissesKeyboard(.interactively)
            .pullToRefresh(state.isLoaded) { await tool.read(isPulled: true) }
            .movesToPanel(of: tool, reader)
            .onChange(of: tool.wrongGroup) {
                guard let group = tool.wrongGroup else { return }
                withAnimation(.snappy) { reader.scrollTo(group, anchor: .top) }
                tool.wrongGroup = nil
            }
        }
    }
}

private struct ConnectionFields: View {
    let tool: EtaHenTool

    var body: some View {
        ConsoleField(state: tool.console, enabled: !tool.isBusy)
        Hint(t("Start the FTP server of etaHEN (port 1337), or send the ftpsrv payload (port 2121)."))
        if tool.state.isLoaded {
            SecondaryButton(t("Load the settings again"), icon: .refreshCw, enabled: !tool.isBusy) { tool.launch { await tool.read() } }
        } else {
            PrimaryButton(t("Load from console"), icon: .download, enabled: !tool.isBusy, isWide: true) { tool.launch { await tool.read() } }
        }
    }
}

private struct GroupCard: View {
    let tool: EtaHenTool
    let name: String
    let items: [EtaHenItem]

    var body: some View {
        AppCard(insets: EdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0), spacing: 0) {
            Heading(name).padding(EdgeInsets(top: 2, leading: 16, bottom: 6, trailing: 16))
            ForEach(items, id: \.option.key) { item in
                SettingRow(tool: tool, item: item)
                    .padding(.horizontal, 16)
                    .padding(.vertical, item.option.kind == .switch ? 2 : 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Changed settings have another background over the whole width of the card.
                    .background(item.isChanged ? palette.accentSoft : .clear)
            }
        }
    }
}

private struct SettingRow: View {
    let tool: EtaHenTool
    let item: EtaHenItem

    var body: some View {
        let option = item.option
        switch option.kind {
        case .switch:
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.label).font(.body).foregroundStyle(tool.isBusy ? palette.fgDisabled : palette.fg).fixedSize(horizontal: false, vertical: true)
                    if !option.help.isEmpty { Hint(option.help) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
                undo
                Toggle(option.label, isOn: Binding { tool.itemOf(option).isOn } set: { isOn in tool.edit { $0.setSwitch(option, isOn) } })
                    .labelsHidden()
                    .tint(palette.accent)
                    .disabled(tool.isBusy)
                    .accessibilityHint(option.help)
            }
            .frame(minHeight: 50)
        case .number:
            TextInput(
                option.label, text: Binding { tool.itemOf(option).text } set: { text in tool.edit { $0.setNumber(option, text) } }, help: option.help, error: item.problem,
                enabled: !tool.isBusy, keyboard: .numberPad
            ) { undo }
        case .choice:
            HStack(alignment: .bottom, spacing: 4) {
                let choices = item.choices
                ChoiceInput(
                    option.label, selected: Binding { tool.itemOf(option).index } set: { index in tool.edit { $0.choose(option, index) } }, choices: Array(choices.indices),
                    help: option.help, enabled: !tool.isBusy
                ) { choices[$0] }
                undo
            }
        }
    }

    @ViewBuilder
    private var undo: some View {
        if item.isChanged { IconAction(.undo2, t("Undo this change"), enabled: !tool.isBusy, tint: palette.accentText) { tool.edit { $0.undo(item.option) } } }
    }
}
