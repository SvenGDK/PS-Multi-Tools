import SwiftUI

/// The page of the payload sender: the console, the list and one button.
struct PayloadPage: View {
    let tool: PayloadTool

    var body: some View {
        ToolPage(tool, hasPanel: false) {
            AppCard { ConsoleField(state: tool.console, enabled: !tool.isBusy) }
            OnPage(isWide: false) { Payloads(tool: tool) }
            ExpandCard(t("Options"), summary: tool.isListening ? t("Send and show output") : "") {
                SwitchRow(
                    t("Send and show output"), isOn: Binding { tool.isListening } set: { tool.setListening($0) },
                    help: Texts.sentences(
                        t("Start a payload loader on the console first. The page listens until the payload ends. \"Cancel\" closes the connection."),
                        t("This option applies to payloads that you send individually.")
                    ),
                    enabled: !tool.isBusy
                )
            }
            ListCard { CardRow(t("PS2 game for mast1c0re"), "", .disc3) { tool.openGamePage() } }
        } side: {
            OnPage(isWide: true) { Payloads(tool: tool) }
        }
        .task(id: tool.console.console) { await tool.check() }
        .onChange(of: tool.job?.id) { tool.showPanel() }
        .onChange(of: tool.result?.id) { tool.showPanel() }
    }
}

private struct Payloads: View {
    let tool: PayloadTool

    var body: some View {
        let items = tool.items.value
        // A small phone has no room for a picture in the empty list: the button is what counts.
        CardSection(t("Payloads"), help: items.isEmpty ? t("ELF, BIN, JAR, JS or LUA. The app keeps the list for the next time.") : "") {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { RowDivider() }
                PayloadRow(tool: tool, item: item, index: index, count: items.count)
            }
            if tool.isAdding { JobBar(fraction: nil) }
            FlowRow {
                if items.isEmpty {
                    PrimaryButton(t("Add files"), icon: .filePlus) { tool.chooseFiles() }
                } else {
                    SecondaryButton(t("Add files"), icon: .filePlus) { tool.chooseFiles() }
                }
                SecondaryButton(t("From downloads"), icon: .download, enabled: !tool.isBusy) { tool.search() }
            }
        }
        if items.count == 1 { PrimaryButton(t("Send {0}", items[0].name), icon: .send, enabled: !tool.isBusy, isWide: true) { tool.send(items[0]) } }
        if items.count > 1 { PrimaryButton(t("Send payloads"), icon: .send, enabled: !tool.isBusy, isWide: true) { tool.sendAll() } }
        Panel(tool: tool)
    }
}

/// Progress, result and log. The rows show what happens to single payloads of a longer list, so the page only moves here when there is more to see.
private struct Panel: View {
    let tool: PayloadTool

    var body: some View {
        if tool.hasPanel {
            Group {
                if tool.hasOutput {
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        if tool.isBusy, let job = tool.job { ProgressCard(job: job) { tool.cancel() } }
                        if let result = tool.result, !result.isEmpty { ResultCard(result: result) { tool.result = nil } }
                        Output(log: tool.log)
                    }
                } else {
                    JobPanel(tool: tool)
                }
            }
            .part(.panel, of: tool.place)
            .onChange(of: tool.hasOutput) { tool.showPanel() }
        }
    }
}

/// What the payload prints. The height is fixed, so the page does not move with every line.
private struct Output: View {
    let log: JobLog

    var body: some View {
        AppCard(spacing: 8) {
            HStack(spacing: 4) {
                Heading(t(mark("the messages of a tool", "Log"))).frame(maxWidth: .infinity, alignment: .leading)
                CopyAction { log.text }
            }
            LogLines(log: log).frame(height: 260)
        }
    }
}

/// A payload with its state. A tap shows its settings.
private struct PayloadRow: View {
    let tool: PayloadTool
    let item: PayloadItem
    let index: Int
    let count: Int

    var body: some View {
        let isOpen = tool.opened == item.id
        let state = tool.stateOf(item)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { withAnimation(.snappy) { tool.opened = isOpen ? nil : item.id } } label: {
                    HStack(spacing: 12) {
                        StateIcon(state: state)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Texts.inOrder(item.name)).font(.subheadline.weight(.semibold)).foregroundStyle(palette.fg).lineLimit(2)
                            Hint(details)
                            if let problem = tool.problems[item.id] {
                                ErrorText(problem)
                            } else if let hint {
                                Text(Texts.inOrder(hint)).font(.footnote).foregroundStyle(palette.warn).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        IconView(.chevronDown, size: 18).foregroundStyle(palette.fgMuted).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? t("Close") : t("Options"))
                if count > 1 && state == .sending && tool.isBusy {
                    IconAction(.x, t("Cancel"), enabled: tool.job?.isStopping != true) { tool.cancel() }
                } else if count > 1 {
                    IconAction(.send, t("Send {0}", item.name), enabled: !tool.isBusy, tint: palette.accentText) { tool.send(item) }
                        .background(tool.isBusy ? palette.bgControl : palette.accentSoft, in: .circle)
                }
            }
            if isOpen { PayloadSettings(tool: tool, item: item, index: index, count: count) }
        }
    }

    private var details: String {
        let port = Texts.titled(t("Port"), String(item.port ?? tool.console.portNumber))
        return Texts.listOf([port, count > 1 && item.delay > 0 ? Texts.titled(t("Wait (s)"), String(item.delay)) : nil])
    }

    /// What looks wrong with the file. The advice to use the port of mast1c0re is done with this port.
    private var hint: String? {
        let isDone = item.port == PayloadFiles.mast1corePort && item.hint == t("This is a program for the PS2. Send it to the mast1c0re loader on port 9045.")
        return isDone ? nil : item.hint
    }
}

private struct StateIcon: View {
    let state: PayloadState

    var body: some View {
        Group {
            switch state {
            case .waiting: IconView(.fileCode).foregroundStyle(palette.fgDim)
            case .sending: ProgressView().controlSize(.small).tint(palette.accentText)
            case .sent: IconView(.circleCheck).foregroundStyle(palette.ok).accessibilityHidden(false).accessibilityLabel(t("Sent"))
            case .failed: IconView(.circleExclamationPoint).foregroundStyle(palette.bad).accessibilityHidden(false).accessibilityLabel(t("Failed"))
            }
        }
        .frame(minWidth: 24)
    }
}

/// Port, waiting time, header and place of a payload.
private struct PayloadSettings: View {
    let tool: PayloadTool
    let item: PayloadItem
    let index: Int
    let count: Int
    /// The list answers a moment later, so the fields keep what the user types.
    @State private var port: Int?
    @State private var delay: Int?

    init(tool: PayloadTool, item: PayloadItem, index: Int, count: Int) {
        self.tool = tool
        self.item = item
        self.index = index
        self.count = count
        _port = State(initialValue: item.port ?? tool.console.portNumber)
        _delay = State(initialValue: item.delay > 0 ? item.delay : nil)
    }

    var body: some View {
        let queue = tool.queue, isBusy = tool.isBusy
        let portError = port.map(HostNames.isValidPort) == false ? t("Enter a port from 1 to 65535.") : nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                NumberInput(t("Port"), value: Binding { port } set: { setPort($0) }, error: portError, enabled: !isBusy)
                if count > 1 { NumberInput(t("Wait (s)"), value: Binding { delay } set: { setDelay($0) }, enabled: !isBusy) }
            }
            if count > 1 { Hint(t("Seconds before this file is sent, after the previous one is finished")) }
            SwitchRow(
                "mast1c0re", isOn: Binding { item.usesHeader } set: { queue.setHeader(item.id, $0) },
                help: t("Sends the size before the file, as the network game loader of mast1c0re expects it"), enabled: !isBusy
            )
            FlowRow {
                if count > 1 {
                    SecondaryButton(t("Move up"), icon: .arrowUp, enabled: !isBusy && index > 0) { queue.move(item.id, false) }
                    SecondaryButton(t("Move down"), icon: .arrowDown, enabled: !isBusy && index < count - 1) { queue.move(item.id, true) }
                }
                SecondaryButton(t("Remove"), icon: .trash, enabled: !isBusy, isDangerous: true) { tool.remove(item) }
            }
        }
        .padding(.bottom, 8)
        .onChange(of: tool.console.portNumber) { port = item.port ?? tool.console.portNumber }
    }

    private func setPort(_ value: Int?) {
        // The list turns the header on for the port of mast1c0re. The usual loaders refuse a payload with it.
        if port == PayloadFiles.mast1corePort && value != port { tool.queue.setHeader(item.id, false) }
        port = value
        // A payload without a port of its own follows the port of the console.
        tool.queue.setPort(item.id, value == tool.console.portNumber ? nil : value)
    }

    private func setDelay(_ value: Int?) {
        delay = value.map { min($0, PayloadQueue.maxDelay) }
        tool.queue.setDelay(item.id, delay ?? 0)
    }
}

/// Sends a PS2 game and its config file.
struct GamePage: View {
    let tool: PayloadTool

    var body: some View { PageFrame(t("PS2 game for mast1c0re")) { GameContent(tool: tool) } }
}

private struct GameContent: View {
    let tool: PayloadTool
    @State private var place = PagePlace<PayloadTool.Part>()

    var body: some View {
        ScrollContent {
            AppCard { ConsoleField(state: tool.gameConsole, enabled: !tool.isBusy, help: Ps2GameSender.note) }
            AppCard {
                FileInput(t("PS2 game"), tool.game, enabled: !tool.isBusy) { _ in tool.correct(tool.game, tool.config, ".conf") }
                FileInput(t("Config file"), tool.config, help: t("Optional. It is sent after the game."), enabled: !tool.isBusy, canClear: true) { _ in
                    tool.correct(tool.config, tool.game, ".iso")
                }
            }
            FlowRow {
                PrimaryButton(t("Send game"), icon: .send, enabled: !tool.isBusy) { tool.sendGame() }
                SecondaryButton(t("Send config file"), icon: .fileCog, enabled: !tool.isBusy) { tool.sendConfig() }
            }
            if tool.hasPanel { JobPanel(tool: tool).part(.panel, of: place) }
        }
        .onChange(of: tool.job?.id) { place.show(.panel) }
        .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { place.show(.panel) } }
    }
}
