import SwiftUI

private let lapsePortKey = "ps5.youtube.lapse"

/// Everything around the YouTube app with Y2JB: its data file, the update for USB, installing the app again and sending payloads.
@MainActor @Observable
final class YouTubeTool: Ps5FilesTool {
    @ObservationIgnored private lazy var toolbox = YouTubeToolbox(store: AppHost.shared.payloads, releases: GitHubReleases(resolver: AppHost.shared.resolver))
    let ftp = ConsoleState(.ps5, port: .ftp)
    let loader = ConsoleState(.ps5, port: .payload)
    let host = ConsoleState(.ps5)

    /// The open card.
    var task: YouTubeTask?
    /// The task of the last job. Its progress and result stand below its card.
    private(set) var started = YouTubeTask.replaceData
    var source = YouTubeData.autoloader
    let dataFile = FileState()
    var titleId = UpdateBlocker.youtubeId { didSet { titleError = nil } }
    private(set) var titleError: String?
    let drive = FolderState("ps5.usb")
    var packageAddress = "" { didSet { packageError = nil } }
    private(set) var packageError: String?
    let payload = FileState()
    let lapse = FileState()
    var lapsePort: Int? {
        didSet {
            portError = nil
            AppHost.shared.settings.setValue(lapsePortKey, lapsePort.map(String.init))
        }
    }
    private(set) var portError: String?

    override init(_ info: ToolInfo) {
        lapsePort = AppHost.shared.settings.value(lapsePortKey).flatMap { Int($0) } ?? PayloadFiles.y2jbPort
        super.init(info)
    }

    override var page: AnyView { AnyView(YouTubePage(tool: self)) }

    override func onShown() {
        guard lapse.file == nil, let saved = AppHost.shared.settings.value(BundledPayload.lapse.settingsKey) else { return }
        launch { [self] in
            // The file can be gone. Then the user chooses it again.
            if let file = await inBackground({ FileBookmarks.file(saved) }), lapse.file == nil { lapse.set(file) }
        }
    }

    func rememberLapse(_ file: StorageFile?) { AppHost.shared.settings.setValue(BundledPayload.lapse.settingsKey, file.flatMap(FileBookmarks.save)) }

    func start(_ chosen: YouTubeTask) {
        launch { [self] in
            if !isFree() { return }
            // The result of the job before it would stand below the wrong card.
            forgetResult()
            started = chosen
            switch chosen {
            case .replaceData: await replaceData()
            case .saveUpdate: await saveUpdate()
            case .reinstall: await reinstall()
            case .sendLapse: await sendLapse()
            case .sendEtaHen:
                guard let address = loader.require() else { return }
                let toolbox = toolbox
                await perform(chosen.jobName, kind: .console) { ToolResult(try toolbox.sendEtaHen(address.host, address.payloadPort, $0)) }
            case .sendOwn:
                let file = payload.require()
                guard let address = loader.require(), let file else { return }
                let toolbox = toolbox
                await perform(chosen.jobName, kind: .console) { ToolResult(try toolbox.send(file, address.host, address.payloadPort, $0)) }
            }
        }
    }

    private func replaceData() async {
        let address = ftp.require()?.ftp
        titleError = UpdateBlocker.checkTitleId(titleId)
        let from = source
        let own = from == .ownFile ? dataFile.require() : nil
        guard let address, titleError == nil, from != .ownFile || own != nil else { return }
        let id = titleId.trim().uppercased(), toolbox = toolbox
        if await !AppHost.shared.dialogs.confirm(YouTubeTask.replaceData.label, toolbox.replaceQuestion(id, address.host), t("Replace")) { return }
        await perform(YouTubeTask.replaceData.jobName, kind: .console) { ToolResult(try toolbox.replaceData(from, own, id, address, $0)) }
    }

    private func saveUpdate() async {
        guard let folder = drive.require() else { return }
        let toolbox = toolbox
        do {
            let question = try await inBackgroundThrowing { try toolbox.saveQuestion(folder) }
            if let question, await !AppHost.shared.dialogs.confirm(t("Replace the update"), question, t("Replace")) { return }
        } catch {
            refuse(describe(error))
            return
        }
        await perform(YouTubeTask.saveUpdate.jobName) {
            let (message, file) = try toolbox.saveUpdate(folder, $0)
            return ToolResult(message, files: [file])
        }
    }

    private func reinstall() async {
        let address = host.require()
        let link: String
        do {
            link = try YouTubeToolbox.packageAddress(packageAddress, AppHost.shared.downloadServer)
        } catch {
            packageError = describe(error)
            return
        }
        guard let console = address?.host else { return }
        let toolbox = toolbox
        if await !AppHost.shared.dialogs.confirm(YouTubeTask.reinstall.label, toolbox.reinstallQuestion(console), t("Install")) { return }
        await perform(YouTubeTask.reinstall.jobName, kind: .console) { ToolResult(try toolbox.reinstall(link, console, $0)) }
    }

    private func sendLapse() async {
        let address = host.require(), file = lapse.require(), port = lapsePort ?? 0
        portError = HostNames.isValidPort(port) ? nil : t("Enter a port from 1 to 65535.")
        guard let address, let file, portError == nil else { return }
        let toolbox = toolbox
        await perform(YouTubeTask.sendLapse.jobName, kind: .console) { ToolResult(try toolbox.send(file, address.host, port, $0)) }
    }

    /// Opens the page that blocks updates, with the title ID of this one.
    func openBlocker() {
        let id = titleId.trim().uppercased(), tools = AppHost.shared.tools
        AppHost.shared.openTool(UpdateBlocker.toolId)
        (tools.find(UpdateBlocker.toolId).map(tools.page) as? AppDatabaseTool)?.use(UpdateBlocker.isTitleId(id) ? id : UpdateBlocker.youtubeId)
    }
}

private extension YouTubeTask {
    /// Names the card, so the page can move to it.
    var card: String { "card " + String(describing: self) }

    var icon: AppIcon {
        switch self {
        case .replaceData: .replace
        case .saveUpdate: .usb
        case .reinstall: .packagePlus
        case .sendLapse, .sendEtaHen, .sendOwn: .send
        }
    }

    /// What the user does on the console and on this device, in the right order.
    var steps: [String] {
        switch self {
        case .replaceData: [
            t("Close YouTube on the PS5 and start an FTP server, for example etaHEN or the ftpsrv payload."),
            t("Choose the new data file and replace the old one."),
            t("Start YouTube on the PS5."),
        ]
        case .saveUpdate: [
            t("Connect a USB drive to this device and choose it."),
            t("Save the newest update of the Y2JB autoloader to the drive."),
            t("Put the drive into the PS5 and start YouTube, which installs the update."),
        ]
        case .reinstall: [
            t("Turn on the Direct Package Installer V2 in the toolbox of etaHEN (Services)."),
            t("Install the package. The PS5 downloads it by itself."),
        ]
        case .sendLapse: [
            t("Start YouTube with Y2JB on the PS5."),
            t("Wait until YouTube shows that it is waiting for a payload, and on which port."),
            t("Enter this port and send Lapse."),
        ]
        case .sendEtaHen: [
            t("Start the ELF loader on the PS5."),
            t("Send etaHEN. The newest version comes from GitHub, and the app keeps it for the next time."),
        ]
        case .sendOwn: [
            t("Start the ELF loader on the PS5."),
            t("Choose the payload and send it."),
        ]
        }
    }
}

private struct YouTubePage: View {
    let tool: YouTubeTool

    var body: some View {
        InlinePanelPage(tool) {
            ForEach(YouTubeTask.allCases, id: \.self) { task in
                TaskCard(tool: tool, task: task).id(task.card)
                if task == tool.started { PanelPlace(tool: tool) }
            }
            CardSection(t("Block updates"), help: YouTubeToolbox.updateNote) { SecondaryButton(t("Block YouTube updates"), icon: .shield) { tool.openBlocker() } }
        }
    }
}

/// One of the tasks. A tap on its title opens the steps and the fields, and closes the other card.
private struct TaskCard: View {
    let tool: YouTubeTool
    let task: YouTubeTask
    @Environment(\.moveToPart) private var move

    var body: some View {
        let isOpen = tool.task == task
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { tool.task = isOpen ? nil : task }
                if !isOpen { move(task.card) }
            } label: {
                HStack(spacing: 14) {
                    IconPlate(task.icon, palette.accentText, palette.accentSoft, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Heading(task.label)
                        if !isOpen { Hint(task.help, maxLines: 3) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    IconView(.chevronDown, size: 20).foregroundStyle(palette.fgDim).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 64)
                .contentShape(.rect)
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityHint(isOpen ? t("Close") : t("Open"))
            if isOpen {
                VStack(alignment: .leading, spacing: 14) {
                    NumberedSteps(steps: task.steps)
                    TaskFields(tool: tool, task: task)
                    PrimaryButton(task.button, icon: task == .saveUpdate ? .download : task.icon, enabled: !tool.isBusy, isWide: true) { tool.start(task) }
                }
                .padding(EdgeInsets(top: 2, leading: 16, bottom: 16, trailing: 16))
            }
        }
        .cardFrame()
    }
}

private struct TaskFields: View {
    @Bindable var tool: YouTubeTool
    let task: YouTubeTask

    var body: some View {
        let enabled = !tool.isBusy
        switch task {
        case .replaceData:
            ConsoleField(state: tool.ftp, enabled: enabled)
            ChoiceInput(t("Data file"), selected: $tool.source, choices: YouTubeData.allCases, help: tool.source.help, enabled: enabled, detail: { $0.help }) { $0.label }
            if tool.source == .ownFile { FileInput("download0.dat", tool.dataFile, enabled: enabled) }
            TitleIdInput(
                t("Title ID of YouTube"), text: $tool.titleId, help: t("PPSA01650, PPSA01651 or PPSA01652, depending on the region of the app."), error: tool.titleError, enabled: enabled
            )
        case .saveUpdate: FolderInput(t("USB drive"), tool.drive, help: t("Choose the drive itself, not a folder on it."), enabled: enabled)
        case .reinstall:
            ConsoleField(state: tool.host, enabled: enabled)
            TextInput(
                t("Address of the YouTube package"), text: $tool.packageAddress, placeholder: "https://", help: YouTubeToolbox.packageHelp(AppHost.shared.downloadServer),
                error: tool.packageError, enabled: enabled, isCode: true, keyboard: .URL
            )
        case .sendLapse:
            ConsoleField(state: tool.host, enabled: enabled)
            NumberInput(t("Lapse port"), value: $tool.lapsePort, error: tool.portError, enabled: enabled)
            FileInput(
                BundledPayload.lapse.fileName, tool.lapse, help: t("This file was part of PS Multi Tools 16. Choose your copy once. The app remembers it."), enabled: enabled
            ) { tool.rememberLapse($0) }
        case .sendEtaHen:
            ConsoleField(state: tool.loader, enabled: enabled)
            Hint(YouTubeToolbox.loaderNote)
        case .sendOwn:
            FileInput(t("Payload"), tool.payload, enabled: enabled)
            ConsoleField(state: tool.loader, enabled: enabled)
            Hint(YouTubeToolbox.loaderNote)
        }
    }
}
