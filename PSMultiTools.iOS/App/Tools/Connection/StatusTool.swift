import SwiftUI

/// Reads data of a PS5 and its disc, and runs small actions: kstuff, firmware spoofer, error history, pages of websrv.
@MainActor @Observable
final class StatusTool: Tool {
    /// A card with a button.
    enum Part: Hashable { case console, disc, action(QuickAction) }

    private static let sender = "payload.sender"
    /// Start of the address of a project. The app sends its newest version.
    private static let project = "github.com/"

    let address = ConsoleState(.ps5, port: .payload)
    private(set) var console: [DetailRow] = []
    private(set) var disc: [DetailRow] = []
    @ObservationIgnored private let files = KeptFiles("actions")
    /// Name of the file or address of the project that each payload comes from. The user decides before the first use.
    private(set) var sources: [BundledPayload: String] = [:]
    /// The card that has started the last job. Its progress and result stand directly below it.
    private(set) var owner = Part.console
    @ObservationIgnored let place = PagePlace<Part>()

    override init(_ info: ToolInfo) {
        super.init(info)
        launch { [self] in for payload in QuickAction.allCases.compactMap(\.payload) { _ = await own(payload) } }
    }

    override var page: AnyView { AnyView(StatusPage(tool: self)) }

    // MARK: Data of the console and its disc

    func readConsole() {
        guard let host = start(.console)?.host else { return }
        launch { [self] in
            console = await read(t("Connecting to the PS5"), console) { try StatusReader.readConsole(host, $0) }
            offerPayloads()
        }
    }

    func readDisc() {
        guard let ftp = start(.disc)?.ftp else { return }
        launch { [self] in disc = await read(t("Reading the disc"), disc) { try StatusReader.readDisc(ftp, $0) } }
    }

    /// Another address belongs to another console.
    func forgetData() {
        console = []
        disc = []
    }

    /// Reads new values. When that fails, the old ones are out of date, for example because the disc is gone.
    private func read(_ title: String, _ old: [DetailRow], _ work: @escaping (Operation) throws -> [DetailRow]) async -> [DetailRow] {
        let before = job
        let rows = await loadQuietly(title, .console, work)
        return rows ?? (job !== before && job?.state == .cancelled ? old : [])
    }

    /// After "Cancel" there is nothing to tell, because the job has only read something.
    private func loadQuietly<T>(_ title: String, _ kind: JobKind, _ work: @escaping (Operation) throws -> T) async -> T? {
        let before = job
        let value = await load(title, kind: kind, work: work)
        if job !== before && job?.state == .cancelled {
            log.clear()
            result = nil
        }
        return value
    }

    /// The address for a new job, nil when it is missing or a job is running.
    private func start(_ part: Part) -> ConsoleAddress? {
        if isBusy { return nil }
        owner = part
        result = nil
        Keyboard.close()
        return address.require()
    }

    /// The errors of shsrv and websrv ask for their payload.
    private func offerPayloads() {
        guard let failure = result, failure.state == .bad, job?.state == .failed, failure.message == job?.result?.message else { return }
        result = failure.withAction(ResultAction(label: t("Payload sender"), icon: .send) { AppHost.shared.openTool(Self.sender) })
    }

    // MARK: Quick actions

    func run(_ action: QuickAction) {
        guard let target = start(.action(action)) else { return }
        launch { [self] in
            if let payload = action.payload {
                let own = await own(payload)
                if own == nil && sources[payload] == nil { return await choose(action, payload, payload.missingTitle, sendsNext: true) }
                await send(action, payload, own)
            } else if let page = action.page {
                if await !NetworkPermission.isAllowed() { return showError(LocalNetworkException()) }
                let address = await loadQuietly(t("Connecting"), .short) { _ in try WebSrv.pageAddress(target.host, page) }
                if let address { FileActions.browse(address) } else { offerPayloads() }
            } else {
                await clearErrors(target)
            }
        }
    }

    private func clearErrors(_ target: ConsoleAddress) async {
        guard let count = await loadQuietly(t("Reading the file list"), .console, { try ErrorHistory.count(target.ftp, $0) }) else { return }
        guard let question = ErrorHistory.question(count, target.host) else {
            result = ToolResult(ErrorHistory.emptyText)
            return
        }
        if await AppHost.shared.dialogs.confirm(t("Clear the error history"), question, t("Clear"), isDangerous: true) {
            await perform(t("Deleting"), kind: .console) { ToolResult(try ErrorHistory.clear(target.ftp, $0)) }
        }
    }

    /// - Parameter own: The file that the user has chosen, nil for the newest version of the project.
    private func send(_ action: QuickAction, _ payload: BundledPayload, _ own: StorageFile?) async {
        guard let target = address.require() else { return }
        let store = AppHost.shared.payloads, before = job
        let sent = await perform(t("Sending {0}", payload.fileName), kind: .console) { ToolResult(try action.send(own, target.host, target.payloadPort, store, $0)) }
        // An own file helps when the download has failed. This error names the project, a console that does not answer has another one.
        guard sent == nil, own == nil, let failure = result, job !== before, job?.state == .failed, let repo = payload.repo, failure.message.contains(repo) else { return }
        result = failure.withAction(ResultAction(label: t("Choose file"), icon: .folderOpen) { [self] in launch { [self] in await chooseFile(action, payload, sendsNext: true) } })
    }

    // MARK: The files of the payloads

    /// The file that the user has chosen for a payload. Nil when there is none or when it is gone.
    private func own(_ payload: BundledPayload) async -> StorageFile? {
        guard let saved = AppHost.shared.settings.value(payload.settingsKey) else {
            sources[payload] = nil
            return nil
        }
        if saved.hasPrefix(Self.project) {
            sources[payload] = saved
            return nil
        }
        let files = files
        let file: StorageFile? = await inBackground {
            files.renew(saved)
            return files.find(saved)
        }
        sources[payload] = file?.name
        return file
    }

    func change(_ action: QuickAction, _ payload: BundledPayload) { launch { [self] in await choose(action, payload, t("Choose {0}", payload.fileName), sendsNext: false) } }

    /// Asks where to get a payload.
    private func choose(_ action: QuickAction, _ payload: BundledPayload, _ title: String, sendsNext: Bool) async {
        let dialogs = AppHost.shared.dialogs
        guard let repo = payload.repo else {
            if !sendsNext { return await chooseFile(action, payload, sendsNext: false) }
            if await dialogs.confirm(title, payload.missingText, t("Choose file")) { await chooseFile(action, payload, sendsNext: true) }
            return
        }
        let choices = [DialogChoice(value: true, title: t("Download from GitHub"), icon: .cloudDownload), DialogChoice(value: false, title: t("Choose file"), icon: .folderOpen)]
        guard let isDownload = await dialogs.choose(title, choices, text: payload.missingText) else { return }
        if !isDownload { return await chooseFile(action, payload, sendsNext: sendsNext) }
        await remember(payload, Self.project + repo, Self.project + repo)
        if sendsNext { await send(action, payload, nil) }
    }

    private func remember(_ payload: BundledPayload, _ address: String, _ name: String) async {
        let settings = AppHost.shared.settings, files = files
        let earlier = settings.value(payload.settingsKey)
        settings.setValue(payload.settingsKey, address)
        sources[payload] = name
        if let earlier, earlier != address, !earlier.hasPrefix(Self.project) { await inBackground { files.forget(earlier) } }
    }

    /// Lets the user choose the file for a payload and remembers it.
    private func chooseFile(_ action: QuickAction, _ payload: BundledPayload, sendsNext: Bool) async {
        guard let chosen = await AppHost.shared.pickers.file(), !isBusy else { return }
        owner = .action(action)
        log.clear()
        let files = files
        do {
            let (key, file) = try await inBackgroundThrowing {
                // The loader does not report a wrong file, so it would look like a success.
                let other = FileInspector.identify(chosen) == .elf ? nil : t("{0} is not an ELF program.", chosen.name)
                if let problem = try PayloadFiles.warning(chosen, .ps5) ?? other { throw UserException(problem) }
                return try files.keep(chosen)
            }
            result = nil
            await remember(payload, key, file.name)
            if sendsNext { await send(action, payload, file) }
        } catch {
            showError(error)
        }
    }
}

private struct StatusPage: View {
    let tool: StatusTool

    var body: some View {
        let hasConsole = !tool.console.isEmpty, hasDisc = !tool.disc.isEmpty
        ToolPage(tool, hasPanel: false) {
            AppCard { ConsoleField(state: tool.address, enabled: !tool.isBusy) { tool.forgetData() } }
            let consoleHelp = t("Model, serial number, system software, temperatures and AuthID. Needs the shsrv payload.")
            DataCard(tool: tool, part: .console, title: t("Console"), help: consoleHelp, rows: tool.console) {
                if hasConsole {
                    SecondaryButton(t("Read again"), icon: .refreshCw, enabled: !tool.isBusy) { tool.readConsole() }
                } else {
                    PrimaryButton(t("Read"), icon: .gauge, enabled: !tool.isBusy, isWide: true) { tool.readConsole() }
                }
            }
            let discHelp = t("Version and required system software of the inserted PS5 disc. Needs an FTP server on the console.")
            DataCard(tool: tool, part: .disc, title: t("Disc in the drive"), help: discHelp, rows: tool.disc) {
                SecondaryButton(hasDisc ? t("Read again") : t("Read"), icon: hasDisc ? .refreshCw : .disc3, enabled: !tool.isBusy) { tool.readDisc() }
            }
            OnPage(isWide: false) { Actions(tool: tool) }
        } side: {
            OnPage(isWide: true) { Actions(tool: tool) }
        }
        .onChange(of: tool.job?.id) { if tool.job?.kind != .short { tool.place.show(tool.owner) } }
        .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { tool.place.show(tool.owner) } }
    }
}

/// Progress and result of a job below the card that has started it.
private struct Panel: View {
    let tool: StatusTool
    let part: StatusTool.Part

    var body: some View { if tool.owner == part && tool.hasPanel { JobPanel(tool: tool).part(part, of: tool.place) } }
}

/// Values that the console has told, with a button to read them.
private struct DataCard<Buttons: View>: View {
    let tool: StatusTool
    let part: StatusTool.Part
    let title: String
    let help: String
    let rows: [DetailRow]
    @ViewBuilder let button: Buttons

    var body: some View {
        CardSection(title, help: rows.isEmpty ? help : "") {
            if !rows.isEmpty { DetailList(rows: rows) }
            button
        } actions: {
            if !rows.isEmpty { CopyAction { rows.map { "\($0.label): \($0.value)" }.joined(separator: "\n") } }
        }
        Panel(tool: tool, part: part)
    }
}

private struct Actions: View {
    let tool: StatusTool

    var body: some View {
        GroupTitle(t("Quick actions"))
        ForEach(QuickAction.allCases, id: \.self) { action in
            ActionCard(tool: tool, action: action)
            Panel(tool: tool, part: .action(action))
        }
    }
}

private struct ActionCard: View {
    let tool: StatusTool
    let action: QuickAction

    var body: some View {
        AppCard {
            HStack(alignment: .top, spacing: 14) {
                IconPlate(icon, palette.accentText, palette.accentSoft)
                VStack(alignment: .leading, spacing: 2) {
                    Heading(action.title)
                    Hint(action.help)
                }
            }
            FlowRow(spacing: 12) {
                SecondaryButton(action.button, enabled: !tool.isBusy, isDangerous: action == .clearErrors) { tool.run(action) }
                if let payload = action.payload, let source = tool.sources[payload] {
                    Hint(source)
                    LinkButton(t("Change"), enabled: !tool.isBusy) { tool.change(action, payload) }
                }
            }
        }
    }

    private var icon: AppIcon {
        switch action {
        case .toggleKstuff: .zap
        case .spoofFirmware: .circleArrowUp
        case .clearErrors: .trash
        case .openStartPage: .externalLink
        case .openFileBrowser: .folderTree
        }
    }
}
