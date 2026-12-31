import SafariServices
import SwiftUI

/// Shares folders of this device with a PS3. The server runs as a job until the user stops it.
@MainActor @Observable
final class NetServerTool: Tool {
    /// What webMAN MOD on the PS3 knows about this server.
    enum Setup: Equatable {
        /// The PS3 does not answer, or its address is missing.
        case unknown

        case missing

        /// The name of the server on the PS3, for example "net0".
        case entered(String)
    }

    /// A subfolder of the chosen folder that webMAN MOD looks for.
    struct Found: Identifiable {
        let name: String
        /// Number of its entries.
        let count: Int

        var id: String { name }
    }

    /// A folder on one of the lists.
    struct Listed: Identifiable {
        let list: String
        let address: String
        /// The place for the user.
        let place: String
        /// Why it cannot be opened, or nil.
        let problem: String?

        var id: String { list + address }
    }

    private static let folderKey = "ps3.netsrv.folder"
    private static let portKey = "ps3.netsrv.port"
    private static let onlyKey = "ps3.netsrv.only"
    private static let changesKey = "ps3.netsrv.changes"
    private static let listsKey = "ps3.netsrv.lists"

    /// The speed is the average of so many seconds.
    private static let speedTime = 4

    private(set) var folder = FolderState(folderKey)
    let console = ConsoleState(.ps3)
    private(set) var port: Int? = AppHost.shared.settings.value(portKey).flatMap { $0.toInt() } ?? NetIsoClient.defaultPort
    private(set) var isOnlyForPs3 = AppHost.shared.settings.value(onlyKey) == "true"
    private(set) var allowsChanges = AppHost.shared.settings.value(changesKey) == "true"
    private(set) var lists = NetServerLists.parse(AppHost.shared.settings.value(listsKey))

    /// The folders on the lists, nil until they were read.
    private(set) var listed: [Listed]?

    /// The known subfolders in the chosen folder, nil until they were read.
    private(set) var found: [Found]?

    /// What is wrong with folders of the lists that the running server leaves out.
    private(set) var missing: [String] = []

    /// True from the start until the server has ended.
    private(set) var isStarted = false

    /// The running server.
    private(set) var server: NetServer?

    /// Addresses of this device for the PS3, nil until they are known.
    private(set) var addresses: [String]?
    private(set) var clients: [String] = []
    private(set) var bytesSent = 0

    /// Bytes per second.
    private(set) var speed = 0
    private(set) var setup = Setup.unknown

    /// Answer to the scan for games, nil before the first one.
    private(set) var scan: String?
    private(set) var isScanning = false

    @ObservationIgnored private var isOnScreen = false
    @ObservationIgnored private var setupCheck: Task<Void, Never>?

    override var page: AnyView { AnyView(NetServerPage(tool: self)) }

    override func onShown() {
        isOnScreen = true
        if let server {
            checkSetup(server)
        } else {
            findFolder()
            folder.onLate = { [weak self] in self?.look() }
            look()
            readLists()
        }
    }

    override func onHidden() {
        isOnScreen = false
        setupCheck?.cancel()
    }

    // MARK: Folders

    /// Opens the folder of the last time again when it was not there before. Its USB drive can be connected now.
    private func findFolder() {
        if (folder.folder != nil && folder.error == nil) || AppHost.shared.settings.value(Self.folderKey) == nil { return }
        folder = FolderState(Self.folderKey)
        if folder.folder == nil { folder.error = Self.notAvailable() }
    }

    private nonisolated static func notAvailable() -> String { t("The folder is not available. Connect its drive or choose it again.") }

    /// Reads which subfolders the chosen folder has.
    func look() {
        found = nil
        let folder = folder
        guard let chosen = folder.folder else { return }
        Task {
            let names = await inBackground { Result { try Self.contentsOf(chosen) } }
            if folder.folder !== chosen { return }
            switch names {
            case let .success(names): found = names
            case let .failure(error): folder.error = describe(error)
            }
        }
    }

    private nonisolated static func contentsOf(_ folder: StorageFolder) throws -> [Found] {
        try requireFolder(folder)
        var inside: [String: StorageFolder] = [:]
        for case let entry as StorageFolder in try folder.list() { inside[entry.name.uppercased()] = entry }
        return try NetServerFolders.contents.compactMap { content in
            try inside[content.name].map { Found(name: content.name, count: try $0.list().filter { !$0.name.hasPrefix(".") }.count) }
        }
    }

    /// A folder that is gone, for example with its USB drive, looks like an empty one.
    private nonisolated static func requireFolder(_ folder: StorageFolder) throws {
        if let folder = folder as? DiskFolder, !FileManager.default.fileExists(atPath: folder.path) { throw UserException(notAvailable()) }
    }

    func createStructure() {
        guard isFree(), let chosen = folder.folder else { return }
        launch {
            let title = t("Creating {0}", Texts.firstOf(NetServerFolders.contents.map(\.name)))
            guard let created = await self.load(title, work: { _ in try NetServerFolders.createStructure(chosen) }) else { return }
            AppHost.shared.toast(NetServerFolders.structureText(created))
            self.look()
        }
    }

    func changePort(_ value: Int?) {
        port = value
        result = nil
        AppHost.shared.settings.setValue(Self.portKey, value.map(String.init))
    }

    func restrict(_ value: Bool) {
        isOnlyForPs3 = value
        AppHost.shared.settings.setValue(Self.onlyKey, String(value))
    }

    func allowChanges(_ value: Bool) {
        allowsChanges = value
        AppHost.shared.settings.setValue(Self.changesKey, String(value))
    }

    // MARK: Folder lists

    private func readLists() {
        let current = lists
        Task {
            let entries = await inBackground { NetServerFolders.contents.flatMap { content in current.of(content.name).map { Self.read(content.name, $0) } } }
            if lists == current { listed = entries }
        }
    }

    private nonisolated static func read(_ list: String, _ address: String) -> Listed {
        let saved = SavedFolder(address)
        do {
            return Listed(list: list, address: address, place: try saved.open().location, problem: nil)
        } catch {
            return Listed(list: list, address: address, place: saved.place, problem: describe(error))
        }
    }

    private func change(_ value: NetServerLists) {
        lists = value
        AppHost.shared.settings.setValue(Self.listsKey, value.isEmpty ? nil : value.toJson())
        readLists()
    }

    func addToList() {
        launch {
            let contents = NetServerFolders.contents.map { DialogChoice(value: $0.name, title: $0.name, text: $0.description) }
            guard let list = await AppHost.shared.dialogs.choose(t("What is in the folder?"), contents) else { return }
            if let chosen = await AppHost.shared.pickers.folder() as? DiskFolder { await self.add(chosen, to: list) }
        }
    }

    func add(_ chosen: DiskFolder, to list: String) async {
        let known = lists.of(list)
        do {
            let address = try await inBackgroundThrowing { try SavedFolder.addressOf(chosen, known) }
            change(try lists.plus(list, address, shown: chosen.location))
        } catch {
            // The place for errors of the server can be far above the lists.
            AppHost.shared.toast(describe(error))
        }
    }

    func removeFromList(_ entry: Listed) { change(lists.minus(entry.list, entry.address)) }

    // MARK: The server

    func start() {
        if isStarted || !isFree() { return }
        findFolder()
        let chosen = folder.folder, lists = lists
        if chosen == nil && lists.isEmpty {
            if folder.error == nil { _ = folder.require() }
            return
        }
        let ps3 = isOnlyForPs3 ? console.require() : nil
        if isOnlyForPs3 && ps3 == nil {
            // The field with the address stands in a card that can be closed.
            result = ToolResult(console.hostError ?? "", state: .bad)
            return
        }
        let port = port ?? 0, writes = allowsChanges, allowed = ps3?.host, last = job
        scan = nil
        isStarted = true
        launch {
            await self.perform(t("Sharing backups with the PS3"), kind: .console) { operation in
                if let chosen { try Self.requireFolder(chosen) }
                var left: [String] = []
                let share = NetServerShare(folder: chosen, lists: lists.isEmpty ? [:] : try Self.open(lists, hasFolder: chosen != nil) { left.append($0) })
                left.forEach(operation.log)
                if port == 0 { throw UserException(t("Enter a port from 1024 to 65535.")) }
                let options = NetServerOptions(share: share, port: port, allowedHost: allowed, allowsWriting: writes), problems = left
                try NetServer.run(options, operation) { started in
                    // iOS can take the socket away while the user looks at another app.
                    NetServices.set("netserver") { started.restartIfNeeded() }
                    Task { @MainActor in self.show(started, problems) }
                }
                return nil
            }
            NetServices.set("netserver", nil)
            self.isStarted = false
            self.server = nil
            self.setupCheck?.cancel()
            // The user has stopped it. There is nothing to report.
            if self.job !== last && self.job?.state == .cancelled { self.result = nil }
            self.look()
            self.readLists()
        }
    }

    /// Opens the folders of the lists. Folders on a drive that is not connected are left out.
    private nonisolated static func open(_ lists: NetServerLists, hasFolder: Bool, onMissing: (String) -> Void) throws -> [String: [StorageFolder]] {
        do {
            return try lists.open({ try SavedFolder($0).open() }, missing: { onMissing(Texts.titled(SavedFolder($0).place, describe($1))) }).lists
        } catch let error as UserException {
            if !hasFolder { throw error }
            return [:]
        }
    }

    private func show(_ started: NetServer, _ left: [String]) {
        if !isBusy { return }
        server = started
        missing = left
        addresses = nil
        setup = .unknown
        clients = []
        bytesSent = 0
        speed = 0
        follow(started)
    }

    /// Keeps the page and the status of the job up to date as long as the server runs.
    private func follow(_ started: NetServer) {
        Task {
            var history: [Int] = []
            var second = 0
            while server === started {
                if second % 5 == 0 { await findAddresses(started) }
                second += 1
                let connected = started.clients.value, sent = started.bytesSent
                history.append(sent)
                if history.count > Self.speedTime + 1 { history.removeFirst() }
                let average = history.count > 1 ? (sent - history[0]) / (history.count - 1) : 0
                if clients != connected { clients = connected }
                if bytesSent != sent { bytesSent = sent }
                if speed != average { speed = average }
                tell()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func findAddresses(_ started: NetServer) async {
        let host = console.host
        let now = await inBackground { NetServer.addressesFor(host) }
        if server !== started || now == addresses { return }
        addresses = now
        checkSetup(started)
    }

    /// Shows the state as the status of the job. The page Activity has it, and iOS shows it while the user looks at another app.
    private func tell() {
        let connected = Texts.listOf([t("Connected: {0}", Texts.listOf(clients)), t("Sent: {0}", ByteSize.format(bytesSent))])
        let text = clients.isEmpty ? t("No console is connected at the moment.") : connected
        guard let job, job.isActive, !job.isStopping, job.progress.status != text else { return }
        // This fails when the user stops the server at the same moment.
        try? job.operation.begin(text)
    }

    /// Looks from time to time whether the PS3 has this server in its setup, as long as the page is visible.
    /// A new call ends the old one, so a change of the address is looked at soon.
    private func checkSetup(_ started: NetServer, after wait: Duration = .zero) {
        setupCheck?.cancel()
        if !isOnScreen { return }
        setupCheck = Task {
            try? await Task.sleep(for: wait)
            while server === started && !Task.isCancelled {
                let host = console.host, own = addresses ?? []
                if !own.isEmpty, !isEntered, HostNames.isValid(host) {
                    let next = await Self.setupOf(host, own, started.port)
                    if Task.isCancelled { return }
                    if setup != next { setup = next }
                }
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    private var isEntered: Bool { if case .entered = setup { true } else { false } }

    private nonisolated static func setupOf(_ host: String, _ own: [String], _ port: Int) async -> Setup {
        guard await NetworkPermission.isAllowed() else { return .unknown }
        let found = try? await askQuietly { operation -> Setup in
            let client = Ps3Web.client(host)
            let servers = try client.listServers(operation)
            if let match = servers.first(where: { $0.port == port && own.contains($0.host) }) { return .entered(match.name) }
            return try !servers.isEmpty || client.isReachable(operation) ? .missing : .unknown
        }
        return found ?? .unknown
    }

    /// The address of the PS3 has changed.
    func forgetSetup() {
        setup = .unknown
        scan = nil
        if let server { checkSetup(server, after: .milliseconds(1500)) }
    }

    /// Copies the address for the PS3 and opens the setup of webMAN MOD. The page opens inside of the app, because iOS can stop the server while the user looks at
    /// another one.
    func openSetup() {
        guard let own = addresses?.first, let host = console.require()?.host else { return }
        guard let url = URL(string: Ps3Web.client(host).addressOf(WebManPage.setup.path)) else { return }
        FileActions.copy(own)
        Screens.top?.present(SFSafariViewController(url: url), animated: true)
    }

    /// Lets webMAN MOD look for the games of this device. The job of this tool is the server, so the scan runs next to it.
    func scanGames() {
        guard !isScanning, let address = console.require() else { return }
        let command = WebManCommands.find("refresh"), host = address.host
        scan = nil
        isScanning = true
        Task {
            do { scan = try await askQuietly { command.resultOf(try Ps3Web.client(host).send(command, [], $0)) } } catch { scan = describe(error) }
            isScanning = false
        }
    }
}

/// A folder of the lists in the form in which the app saves it: the bookmark of iOS, a blank and the place for the user. The bookmark alone tells nothing while its
/// drive is not connected.
private struct SavedFolder {
    private let bookmark: String
    let place: String

    init(_ address: String) {
        bookmark = address.substringBefore(" ")
        place = address.substringAfter(" ", "")
    }

    func open() throws -> DiskFolder { try Bookmarks.folder(bookmark) }

    /// - Parameter known: The folders that are on the list already. iOS can give the same folder another bookmark each time, so only the places can be compared.
    static func addressOf(_ folder: DiskFolder, _ known: [String]) throws -> String {
        let places = known.compactMap { (try? SavedFolder($0).open()).map { AppFolders.clean($0.path) } }
        if places.contains(AppFolders.clean(folder.path)) { throw UserException(t("{0} is already on the list.", folder.location)) }
        return try Bookmarks.save(URL(fileURLWithPath: folder.path, isDirectory: true)) + " " + folder.location
    }
}
