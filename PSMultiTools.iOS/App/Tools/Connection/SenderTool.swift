import SwiftUI

/// A package of the list with its state.
@MainActor @Observable
final class SenderRow: Identifiable {
    let id: ObjectIdentifier
    let item: SendItem
    private(set) var progress: SendProgress
    /// Changes less often than the progress. The list only depends on this one, so it is not drawn again with every step.
    private(set) var state: SendState
    @ObservationIgnored private var watcher: Closeable?

    init(_ item: SendItem) {
        id = ObjectIdentifier(item)
        self.item = item
        progress = item.progress.value
        state = item.progress.value.state
        watcher = item.progress.observe { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } } }
    }

    deinit { watcher?.close() }

    private func refresh() {
        progress = item.progress.value
        if state != progress.state { state = progress.state }
    }

    /// Sent, failed or canceled.
    var isFinished: Bool { !state.isActive && state != .waiting }
}

/// Sends packages to a PS4 or PS5. The console loads them from this device while the user does something else.
@MainActor @Observable
final class SenderTool: Tool {
    /// The parts of the page that the tool leads to.
    enum Part: Hashable { case console, packages, row(ObjectIdentifier), result }

    /// What the user has to do next. The page gives this button the color of the app.
    enum Step { case console, packages, send }

    /// What the last test has found.
    struct Status {
        let isReady: Bool
        let text: String
        fileprivate let host: String
        fileprivate let console: ConsoleId
    }

    private static let portKey = "sender.port"
    private static let relayKey = "sender.relay"
    /// The system keeps the ports below for itself.
    private static let ports = 1024...65535

    let console = ConsoleState(.ps5, .ps4)
    @ObservationIgnored let place = PagePlace<Part>()
    @ObservationIgnored private lazy var queue = PackageQueue(log: log.add)
    @ObservationIgnored private var watcher: Closeable?
    private(set) var rows: [SenderRow] = []

    private var chosenInstaller: InstallerKind?
    private(set) var port: Int?
    private(set) var isRelaying = false

    /// Number of selections whose packages are being read.
    private var reading = 0
    private(set) var packagesError: String?
    private var lastStatus: Status?

    /// True from the tap on the button until the end of the transfer.
    private var isStarted = false
    /// True while the console loads packages from this device.
    private(set) var isSending = false
    /// Packages that were finished before the transfer began. They do not count for its progress.
    private var earlier: Set<ObjectIdentifier> = []

    override init(_ info: ToolInfo) {
        super.init(info)
        port = AppHost.shared.settings.value(Self.portKey).flatMap { Int($0) } ?? PkgServer.defaultPort
        isRelaying = AppHost.shared.settings.value(Self.relayKey) == "true"
        watcher = queue.items.observe { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } } }
    }

    override var page: AnyView { AnyView(SenderPage(tool: self)) }

    private func refresh() {
        let known = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        rows = queue.items.value.map { known[ObjectIdentifier($0)] ?? SenderRow($0) }
    }

    /// The console and the options cannot change now.
    var isLocked: Bool { isBusy || isStarted }

    // MARK: Packages

    var isReading: Bool { reading > 0 }

    override func open(_ files: [StorageEntry]) {
        launch { [self] in
            let found = try await read {
                let folders = files.compactMap { $0 as? StorageFolder }
                let inside = try folders.flatMap { try $0.walk(Operation()).map(\.entry).onlyFiles.filter { FileNames.ending($0.name) == ".pkg" } }
                let found = try PackageReader.fromFiles(files.onlyFiles + inside, Operation())
                if folders.isEmpty || !inside.isEmpty { return found }
                return PackageReader.Found(packages: found.packages, problems: found.problems + [t("No backups or packages were found in this folder.")])
            }
            add(found.packages, found.problems)
        }
    }

    /// Takes files, folders and links that the user drags onto the list. iOS only hands them over during this call.
    func drop(_ dropped: [NSItemProvider]) -> Bool {
        let links = dropped.filter(\.isLink), files = dropped.filter(\.isFile)
        links.forEach { $0.loadLink { [self] in openAddress($0.absoluteString) } }
        if files.isEmpty { return !links.isEmpty }
        reading += 1
        DroppedFiles.load(files) { [self] entries, error in
            reading -= 1
            if !entries.isEmpty { open(entries) }
            if let error { showError(error) }
        }
        return true
    }

    func chooseFiles() {
        launch { [self] in
            let files = await AppHost.shared.pickers.files()
            if !files.isEmpty { open(files) }
        }
    }

    func askForAddress() {
        launch { [self] in
            let address = await AppHost.shared.dialogs.prompt(
                t("Add a web address"), t("Address of the package"), action: t("Add"), text: t("The console loads the package from this address."), isCode: true
            ) { Web.isAddress($0.trim()) ? nil : t("Enter an address that starts with http:// or https://.") }
            if let address { openAddress(address.trim()) }
        }
    }

    /// Adds a package from the internet.
    func openAddress(_ address: String) {
        let isRelaying = isRelaying
        launch { [self] in
            do {
                if Self.isAtHome(address) { _ = await NetworkPermission.isAllowed() }
                add([try await read { try PackageReader.fromAddress(address, isRelaying, Operation()) }])
            } catch {
                // The console can reach servers in the home network that this device does not see at the moment.
                let isUnreachable = error is IOException || (error as? UserException)?.cause is IOException
                if isRelaying || !isUnreachable {
                    add([], [describe(error)])
                } else if await AppHost.shared.dialogs.confirm(
                    t("The address does not answer"), Texts.sentences(describe(error), t("The console can still try to download the package.")), t("Send anyway")
                ) {
                    add([PackageReader.unknown(address)])
                }
            }
        }
    }

    /// True for a device in the home network. iOS asks the user before the app may connect to it.
    private static func isAtHome(_ address: String) -> Bool {
        guard let host = WebAddress.hostOf(address) else { return false }
        if let number = IPv4(host) { return number.isPrivate || number.isLinkLocal }
        return host.hasSuffix(".local") || !host.contains(".")
    }

    private func read<T>(_ block: @escaping () throws -> T) async throws -> T {
        reading += 1
        defer { reading -= 1 }
        return try await inBackgroundThrowing(block)
    }

    private func add(_ packages: [SendPackage], _ problems: [String] = []) {
        if let first = queue.add(packages).first {
            packagesError = nil
            place.show(.row(ObjectIdentifier(first)))
        } else if let known = packages.first {
            AppHost.shared.toast(t("{0} is already in the list.", known.title))
        }
        // A PS4 cannot install packages of the PS5, but the other way round works.
        if packages.contains(where: \.isForPs5) && console.console == .ps4 && !isBusy { console.choose(.ps5) }
        if !problems.isEmpty { result = ToolResult(problems.joined(separator: "\n"), state: .bad) }
    }

    func moveUp(_ row: SenderRow) { queue.move(row.item, false) }

    func remove(_ row: SenderRow) {
        let queue = queue, item = row.item
        launch { await inBackground { queue.remove(item) } }
    }

    func clearFinished() { queue.clearFinished() }

    // MARK: Installer

    /// The installer that the user has chosen. Nil: the app finds out what the console offers. Another console has other installers.
    var installer: InstallerKind? {
        get { chosenInstaller?.console == console.console ? chosenInstaller : nil }
        set {
            chosenInstaller = newValue
            lastStatus = nil
        }
    }

    /// The result of the last test, as long as it belongs to the console on the page.
    var status: Status? {
        guard let status = lastStatus, status.console == console.console, status.host == console.host else { return nil }
        return status
    }

    /// What the user has to do on the console.
    var preparation: String { (installer ?? (console.console == .ps4 ? .remoteInstaller : .etaHen2)).help }

    private func setStatus(_ isReady: Bool, _ text: String) { lastStatus = Status(isReady: isReady, text: text, host: console.host, console: console.console) }

    private func setReady(_ found: [FoundInstaller]) { setStatus(true, t("Ready: {0}", Texts.listOf(found.map(\.kind.label)))) }

    /// Searches the network for the console, and then for its installer.
    func findConsole() {
        launch { [self] in
            guard let found = await ConsoleSearch.choose(console.choices) else { return }
            console.use(found)
            check()
        }
    }

    /// Asks the console what it offers, without sending anything.
    func check() {
        guard !isLocked, let address = console.require() else { return }
        Keyboard.close()
        lastStatus = nil
        launch { [self] in
            let kind = installer, target = console.console
            guard let all = await load(t("Searching for an installer"), kind: .console, work: { try Self.find(address.host, target, $0) }) else { return moveProblem() }
            var found = all.filter { kind == nil || $0.kind == kind }
            if found.isEmpty, await canStartReceiver(address.host) {
                if let receiver = await startReceiver(address.host) { found = [receiver] }
                if result != nil { return moveProblem() }
            }
            if !found.isEmpty {
                setReady(found)
            } else if target == .ps4 && (kind == nil || kind == .goldHen) {
                let reason = t("A test of GoldHEN is not possible, because it turns its BinLoader off after every connection.")
                setStatus(false, Texts.sentences(kind == nil ? t("The Remote Package Installer does not answer.") : nil, reason, InstallerKind.goldHen.help))
            } else {
                setStatus(false, Self.adviceFor(target, kind))
            }
        }
    }

    /// Shows the reason of a failed test next to the address. After "Stop" there is nothing to tell.
    private func moveProblem() {
        if let result, result.state == .bad { setStatus(false, result.message) }
        result = nil
    }

    private nonisolated static func find(_ host: String, _ console: ConsoleId, _ operation: Operation) throws -> [FoundInstaller] {
        try operation.begin(t("Searching for an installer"))
        return try InstallerFinder.find(host, console, operation)
    }

    private static func adviceFor(_ console: ConsoleId, _ kind: InstallerKind?) -> String {
        if let kind { return Texts.sentences(t("{0} does not answer.", kind.label), kind.help) }
        if console == .ps4 { return Texts.sentences(t("No installer answers on the PS4."), InstallerKind.remoteInstaller.help) }
        return Texts.sentences(t("No installer answers on the PS5."), InstallerKind.etaHen2.help)
    }

    /// The installer for this transfer. Nil when there is none, then the page says what to do.
    private func choose(_ host: String) async -> FoundInstaller? {
        let kind = installer, target = console.console
        if let kind, kind != .remoteInstaller && kind != .receiver { return FoundInstaller(kind: kind) }
        guard let found = await load(t("Searching for an installer"), kind: .console, work: { try Self.find(host, target, $0) }) else {
            moveProblem()
            return nil
        }
        if let match = found.first(where: { kind == nil || $0.kind == kind }) {
            setReady([match])
            return match
        }
        if target == .ps4 && kind == nil { return FoundInstaller(kind: .goldHen) }
        if await canStartReceiver(host) {
            let receiver = await startReceiver(host)
            if let receiver { setReady([receiver]) } else { moveProblem() }
            return receiver
        }
        setStatus(false, Self.adviceFor(target, kind))
        return nil
    }

    /// The PS5 runs an ELF loader and the user has not chosen another installer.
    private func canStartReceiver(_ host: String) async -> Bool {
        guard console.console == .ps5, installer == nil || installer == .receiver else { return false }
        return await inBackground { (try? ReceiverStarter.canStart(host)) ?? false }
    }

    /// The PS5 runs an ELF loader but no installer. The app brings one along.
    private func startReceiver(_ host: String) async -> FoundInstaller? {
        let isAllowed = await AppHost.shared.dialogs.confirm(
            t("Start the receiver?"),
            t("No installer answers on the PS5, but its ELF loader does. PS Multi Tools can start the receiver of the project pkg-sender there. It runs until you restart the PS5."),
            t("Start")
        )
        if !isAllowed { return nil }
        return await load(t("Starting the receiver on the PS5"), kind: .console) { try ReceiverStarter.start(host, $0) }
    }

    /// The page shows the result next to the address.
    func startReceiver() {
        if isLocked { return }
        Keyboard.close()
        guard let address = console.require() else { return place.show(.console) }
        lastStatus = nil
        launch { [self] in
            let receiver = await load(t("Starting the receiver on the PS5"), kind: .console) { try ReceiverStarter.start(address.host, $0) }
            if let receiver { setReady([receiver]) } else { moveProblem() }
            place.show(.console)
        }
    }

    // MARK: Options

    var portError: String? { port.map(Self.ports.contains) == true ? nil : t("Enter a port from 1024 to 65535.") }

    func setPort(_ value: Int?) {
        port = value
        if let value, portError == nil { AppHost.shared.settings.setValue(Self.portKey, String(value)) }
    }

    func setRelaying(_ isOn: Bool) {
        isRelaying = isOn
        AppHost.shared.settings.setValue(Self.relayKey, String(isOn))
    }

    // MARK: Transfer

    var waiting: [SenderRow] { rows.filter { $0.state == .waiting } }

    var nextStep: Step { console.host.isEmpty ? .console : waiting.isEmpty ? .packages : .send }

    func send() {
        if isLocked { return }
        Keyboard.close()
        let address = console.require()
        let waiting = queue.items.value.filter { $0.progress.value.state == .waiting }
        packagesError = waiting.isEmpty ? t("Add at least one file.") : nil
        guard let address else { return place.show(.console) }
        if waiting.isEmpty { return place.show(.packages) }
        guard let port, portError == nil else {
            result = ToolResult(portError ?? "", state: .bad)
            return
        }
        isStarted = true
        lastStatus = nil
        log.clear()
        launch { [self] in
            defer { isStarted = false }
            guard let installer = await choose(address.host) else {
                if status != nil { place.show(.console) }
                return
            }
            await transfer(waiting.count == 1 ? t("Sending {0}", waiting[0].content.title) : t("Sending packages"), address.host, installer, port)
        }
    }

    private func transfer(_ title: String, _ host: String, _ installer: FoundInstaller, _ port: Int) async {
        let queue = queue, before = job
        earlier = Set(queue.items.value.filter { !$0.progress.value.state.isActive && $0.progress.value.state != .waiting }.map { ObjectIdentifier($0) })
        isSending = true
        // iOS can close the web server while the user looks at another app. It opens again as soon as the user is back.
        NetServices.set("sender") { queue.restartIfNeeded() }
        defer {
            isSending = false
            NetServices.set("sender", nil)
        }
        await perform(title, kind: .console, keepLog: true) { operation in
            operation.log(installer.kind.label)
            guard let own = Connections.addressTowards(host) else {
                throw UserException(t("This device has no network connection. Connect it to the Wi-Fi network that the console uses."))
            }
            return Self.summary(try queue.run(host, installer, own, port, operation))
        }
        // The installer may be closed now.
        if job?.state == .failed { lastStatus = nil }
        if job !== before && job?.state == .cancelled {
            // The list shows which packages were canceled.
            result = nil
        } else if let failed = rows.first(where: { !earlier.contains($0.id) && $0.state == .failed && $0.progress.message == result?.message }) {
            // The reason stands next to the package already.
            result = nil
            place.show(.row(failed.id))
        }
    }

    private nonisolated static func summary(_ items: Set<SendItem>) -> ToolResult {
        let done = items.filter { $0.progress.value.state == .done }.count
        let failed = items.filter { $0.progress.value.state == .failed }.count
        let text = t(
            done, "The console has received {0} package. Its notifications show the end of the installation.",
            "The console has received {0} packages. Its notifications show the end of each installation.", done
        )
        if done + failed == 0 { return ToolResult(t("Canceled"), state: .warning) }
        if failed == 0 { return ToolResult(text) }
        let problem = t(failed, "{0} package failed.", "{0} packages failed.", failed)
        return done == 0 ? ToolResult(problem, state: .bad) : ToolResult(Texts.sentences(text, problem), state: .warning)
    }

    func retry(_ row: SenderRow) {
        queue.retry(row.item)
        earlier.remove(row.id)
        if !isBusy { send() }
    }

    func pause(_ row: SenderRow) {
        let queue = queue, item = row.item, isPaused = row.state == .paused
        launch { try await inBackgroundThrowing { if isPaused { try queue.resume(item, Operation()) } else { try queue.pause(item, Operation()) } } }
    }

    /// All packages of the running transfer together.
    struct Total {
        /// Place of the current package, counted from 1.
        let number: Int
        let count: Int
        let fraction: Double
        /// Amount, speed and time. Empty when the size of a package is not known.
        let text: String
    }

    /// Nil when the transfer only has one package, because its own line shows the same.
    var total: Total? {
        let all = rows.filter { !earlier.contains($0.id) }
        guard isSending, all.count > 1, let current = all.first(where: { $0.state.isActive }) else { return nil }
        let progress = current.progress
        let number = all.filter(\.isFinished).count + 1
        // Packages that have failed or were canceled do not load any more.
        let counted = all.filter { $0.state != .failed && $0.state != .cancelled }
        var size = 0, loaded = 0, done = 0, hasSizes = true
        for row in counted {
            let whole = row === current ? progress.total : row.item.content.size
            if whole <= 0 { hasSizes = false }
            size += whole
            if row === current { loaded += progress.loaded }
            if row.state == .done {
                loaded += whole
                done += 1
            }
        }
        if !hasSizes { return Total(number: number, count: all.count, fraction: (Double(done) + (progress.fraction ?? 0)) / Double(counted.count), text: "") }
        let time = progress.secondsLeft == nil ? nil : Int(Double(size - loaded) / progress.speed)
        let whole = SendProgress(state: progress.state, loaded: loaded, total: size, speed: progress.speed, secondsLeft: time)
        return Total(number: number, count: all.count, fraction: whole.fraction ?? 0, text: whole.describe())
    }
}
