import SwiftUI

/// Sends payloads to a PS4 or PS5, one of them with a tap or the whole list in a row, and PS2 games to the mast1c0re loader.
@MainActor @Observable
final class PayloadTool: Tool {
    /// The part of the page that the tool leads to.
    enum Part { case panel }

    private static let listKey = "payload.list"
    private static let outputKey = "payload.output"
    private static let mostFound = 200
    /// Folder of the downloads below the output folder.
    private static let downloads = "Downloads"

    let console = ConsoleState(.ps5, .ps4, port: .payload)
    @ObservationIgnored let place = PagePlace<Part>()
    @ObservationIgnored let queue: PayloadQueue
    let items: LiveValue<[PayloadItem]>
    @ObservationIgnored private let files: KeptFiles
    /// Ends when the list of the last visit is there. Files that arrive earlier wait for it.
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// What has become of the payloads that the user has sent alone.
    private var states: [Int: PayloadState] = [:]
    /// Why they failed. In a long list the message stands next to the button.
    private(set) var problems: [Int: String] = [:]
    /// The page moves to the progress and the result, because they say more than the row of the payload.
    private var showsPanel = false
    /// The payload whose settings are visible.
    var opened: Int?
    private(set) var isAdding = false
    private(set) var isListening = AppHost.shared.settings.value(PayloadTool.outputKey) == "true"

    private(set) var isGamePage = false
    let gameConsole = ConsoleState(.ps5, .ps4)
    let game = FileState()
    let config = FileState()

    override init(_ info: ToolInfo) {
        let files = KeptFiles("payloads")
        self.files = files
        queue = PayloadQueue(find: files.find) { list in DispatchQueue.main.async { MainActor.assumeIsolated { AppHost.shared.settings.setValue(Self.listKey, list) } } }
        items = LiveValue(queue.items)
        super.init(info)
        let queue = queue, saved = AppHost.shared.settings.value(Self.listKey), target = console.console
        loading = Task { await inBackground { queue.load(saved, target) } }
    }

    override var page: AnyView { AnyView(PayloadPage(tool: self)) }
    override var detail: AnyView { AnyView(GamePage(tool: self)) }
    override var hasDetail: Bool { isGamePage }

    override func open(_ files: [StorageEntry]) {
        let files = files.onlyFiles
        launch { [self] in
            let isGame = await inBackground { files.map { FileNames.ending($0.name) == ".iso" || FileInspector.identify($0) == .ps2Iso } }
            var payloads: [StorageFile] = []
            for (file, isGame) in zip(files, isGame) {
                if isGame { game.set(file) } else if FileNames.ending(file.name) == ".conf" { config.set(file) } else { payloads.append(file) }
            }
            if payloads.isEmpty {
                openGamePage()
            } else {
                closeGamePage()
                await add(payloads)
            }
        }
    }

    func setListening(_ isOn: Bool) {
        isListening = isOn
        AppHost.shared.settings.setValue(Self.outputKey, String(isOn))
    }

    // MARK: The list

    func stateOf(_ item: PayloadItem) -> PayloadState { states[item.id] ?? item.state }

    func chooseFiles() {
        launch { [self] in
            let files = await AppHost.shared.pickers.files()
            if !files.isEmpty { open(files) }
        }
    }

    private func add(_ files: [StorageFile]) async {
        await loading?.value
        isAdding = true
        defer { isAdding = false }
        let queue = queue, kept = self.files, target = console.console
        var problems: [String] = []
        for file in files {
            do {
                if !PayloadFiles.isPayload(file.name) { throw UserException(t("{0} is not a payload. ELF, BIN, JAR, JS and LUA files can be sent.", file.name)) }
                let (key, copy) = try await inBackgroundThrowing { try kept.keep(file) }
                if let known = queue.items.value.first(where: { $0.key == key }) {
                    forget(known)
                    AppHost.shared.toast(t("{0} is already in the list.", file.name))
                    await inBackground { queue.check(target) }
                } else if let problem = await inBackground({ queue.add(key, copy, target) }) {
                    problems.append(problem)
                }
            } catch {
                problems.append(describe(error))
            }
        }
        if !problems.isEmpty {
            showsPanel = true
            result = ToolResult(problems.joined(separator: "\n"), state: .bad)
        }
    }

    func remove(_ item: PayloadItem) {
        let files = files
        queue.remove(item.id)
        forget(item)
        launch { await inBackground { files.forget(item.key) } }
    }

    private func forget(_ item: PayloadItem) {
        states[item.id] = nil
        problems[item.id] = nil
    }

    /// Files can be gone since the last visit, and a PS4 runs other files than a PS5.
    func check() async {
        await loading?.value
        let queue = queue, target = console.console
        await inBackground { queue.check(target) }
    }

    /// Offers the payloads that the app has downloaded. Folders with games are full of BIN files that are no payloads, so only the folder of the downloads counts.
    func search() {
        let output = AppHost.shared.output
        launch { [self] in
            let choices = await load(t("Reading the folder")) { operation -> [DialogChoice<StorageFile>] in
                guard let folder = try output.find()?.find(Self.downloads) as? StorageFolder else { return [] }
                return try PayloadFiles.find(folder, operation).prefix(Self.mostFound).map { file in
                    let inside = file.location.removePrefix(folder.location).trimStart("/").substringBeforeLast("/", "")
                    let date = file.modified > 0 ? Dates.dateTime(file.modified) : ""
                    return DialogChoice(value: file, title: file.name, text: [inside, date].filter { !$0.isEmpty }.joined(separator: "  "), icon: .fileCode)
                }
            }
            guard let choices else { return }
            let host = AppHost.shared
            if !choices.isEmpty {
                if let file = await host.dialogs.choose(t("From downloads"), choices) { await add([file]) }
                return
            }
            let text = t("The folder {0} has no payloads. The download list for the {1} offers some.", "\(output.label)/\(Self.downloads)", console.console.label)
            if await host.dialogs.confirm(t("From downloads"), text, t("Downloads")) {
                DownloadsState.shared.show(console.console)
                host.navigator.open(.downloads)
            }
        }
    }

    // MARK: Sending

    /// Sends one payload at once. Its wait only matters in the list.
    func send(_ item: PayloadItem) {
        guard !isBusy, let address = console.require() else { return }
        let target = console.console, before = job, listens = isListening, isAlone = items.value.count == 1
        let files = files, dialogs = AppHost.shared.dialogs, actions = actionsAfter([item], target, address.host)
        showsPanel = listens || isAlone
        forget(item)
        states[item.id] = .sending
        launch { [self] in
            let sent = await perform(t("Sending {0}", item.name), kind: .console) { operation in
                files.renew(item.key)
                guard let file = files.find(item.key) else { throw UserException(t("{0} does not exist anymore. Remove the line or choose the file again.", item.name)) }
                let message = try listens ? Self.listen(item, file, address, operation) : Self.sendAlone(item, file, address, target, dialogs, operation)
                return ToolResult(message, actions: actions)
            }
            // Without a new job, iOS does not allow the connection.
            if job === before { showsPanel = true }
            states[item.id] = sent != nil ? .sent : job === before || job?.state == .cancelled ? .waiting : .failed
            if states[item.id] != .failed || isAlone { return }
            // The message stands in the row now.
            problems[item.id] = result?.message ?? ""
            result = nil
            if log.lines.count == 1 { log.clear() }
        }
    }

    /// The core sends whole lists, so the payload gets a list of its own.
    private nonisolated static func sendAlone(
        _ item: PayloadItem, _ file: StorageFile, _ address: ConsoleAddress, _ target: ConsoleId, _ dialogs: Dialogs, _ operation: Operation
    ) throws -> String {
        let single = PayloadQueue(find: { _ in nil })
        if let problem = single.add(item.key, file, target) { throw UserException(problem) }
        let id = single.items.value[0].id
        single.setPort(id, item.port)
        single.setHeader(id, item.usesHeader)
        return try single.run(address.host, address.payloadPort, target, operation) { try askAgain($0, dialogs, operation) }
    }

    /// Sends a payload and writes what it prints into the log until it ends.
    private nonisolated static func listen(_ item: PayloadItem, _ file: StorageFile, _ address: ConsoleAddress, _ operation: Operation) throws -> String {
        try use(file.open()) { data in
            let source = NotedSource(item.usesHeader ? JoinedSource([MemorySource(PayloadFiles.mast1coreHeader(data.size)), data]) : data)
            do {
                let output = try PayloadSession.run(address.host, item.port ?? address.payloadPort, item.name, source, operation, operation.log)
                return output.isBlank ? t("The payload was sent and ended without output.") : t("{0} was sent.", item.name)
            } catch let error as CancellationException {
                // The user has only stopped to listen when the progress of the transfer is over.
                if source.isRead && operation.progress.value.fraction == nil { return t("{0} was sent.", item.name) }
                throw error
            }
        }
    }

    func sendAll() {
        guard !isBusy, let address = console.require() else { return }
        let target = console.console, all = items.value
        let queue = queue, files = files, dialogs = AppHost.shared.dialogs, actions = actionsAfter(all, target, address.host)
        states = [:]
        problems = [:]
        showsPanel = true
        launch { [self] in
            await perform(t("Sending {0}", Texts.firstOf(all.map(\.name), most: 2)), kind: .console) { operation in
                all.forEach { files.renew($0.key) }
                let message = try queue.run(address.host, address.payloadPort, target, operation) { try Self.askAgain($0, dialogs, operation) }
                return ToolResult(message, actions: actions)
            }
        }
    }

    /// Asks the user while the job waits.
    private nonisolated static func askAgain(_ question: String, _ dialogs: Dialogs, _ operation: Operation) throws -> Bool {
        try operation.begin(PayloadQueue.refusedTitle)
        return try dialogs.ask(operation) { await $0.confirm(PayloadQueue.refusedTitle, question, t("Continue")) }
    }

    /// Pages that show what the payloads do.
    private func actionsAfter(_ items: [PayloadItem], _ target: ConsoleId, _ host: String) -> [ResultAction] {
        if target != .ps5 { return [] }
        let port = items.contains { $0.name.containsIgnoreCase("klogsrv") } ? KernelLogReader.klogsrvPort : nil
        var actions = [ResultAction(label: t("Kernel log"), icon: .scrollText) { KernelLogTool.show(port) }]
        if items.contains(where: { $0.name.containsIgnoreCase("websrv") }) {
            actions.append(ResultAction(label: t("websrv in the browser"), icon: .externalLink) { [self] in openStartPage(host) })
        }
        return actions
    }

    private func openStartPage(_ host: String) {
        launch { [self] in
            showsPanel = true
            if let page = await load(t("Connecting"), kind: .console, work: { _ in try WebSrv.pageAddress(host, WebSrv.startPage) }) { FileActions.browse(page) }
        }
    }

    /// The lines of a payload that the page shows while it listens. One line at the end is mostly a note about the job.
    var hasOutput: Bool { isListening && (log.lines.count > 1 || (isBusy && !log.isEmpty)) }

    /// Leads to the progress or the result when they say more than the rows.
    func showPanel() {
        if !showsPanel { return }
        place.show(.panel)
        if !isBusy { showsPanel = false }
    }

    // MARK: PS2 games

    func openGamePage() {
        if isGamePage { return }
        gameConsole.choose(console.console)
        isGamePage = true
    }

    func closeGamePage() {
        if !isGamePage { return }
        console.choose(gameConsole.console)
        isGamePage = false
    }

    override func closeDetail() { closeGamePage() }

    /// The two files are easy to mix up in the file page of iOS. A file with the ending of the other field goes there.
    func correct(_ field: FileState, _ other: FileState, _ ending: String) {
        guard let file = field.file, FileNames.ending(file.name) == ending else { return }
        field.set(nil)
        other.set(file)
    }

    func sendGame() {
        let address = gameConsole.require(), file = game.require(), target = gameConsole.console
        guard !isBusy, let address, let file else { return }
        launch { [self] in
            guard await AppHost.shared.dialogs.confirm(t("Send the game"), Ps2GameSender.question(file, target, address.host), t("Send")) else { return }
            let next = config.file == nil ? [] : [ResultAction(label: t("Send config file"), icon: .fileCog) { [self] in sendConfig() }]
            await perform(t("Sending {0}", file.name), kind: .console) { ToolResult(try Ps2GameSender.sendGame(file, address.host, $0), actions: next) }
        }
    }

    func sendConfig() {
        let address = gameConsole.require(), file = config.require()
        guard !isBusy, let address, let file else { return }
        launch { [self] in await perform(t("Sending {0}", file.name), kind: .console) { ToolResult(try Ps2GameSender.sendConfig(file, address.host, $0)) } }
    }
}

/// Knows when the last byte was read.
private final class NotedSource: RandomSource, @unchecked Sendable {
    private let source: RandomSource
    private let isDone = Atomic(false)

    init(_ source: RandomSource) { self.source = source }

    var isRead: Bool { isDone.value }

    var size: Int { source.size }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        let read = try source.read(position, buffer, count)
        if position + read >= size { isDone.value = true }
        return read
    }
}
