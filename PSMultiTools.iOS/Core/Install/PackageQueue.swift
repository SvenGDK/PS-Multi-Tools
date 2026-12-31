import Foundation

/// A package that can be sent.
struct SendPackage {
    /// Name for the lists, also the one of the console.
    let title: String
    let fileName: String
    /// Tells files with the same name apart, for example the path.
    let key: String
    let size: Int
    let contentId: String
    let contentType: String
    let digest: String
    let icon: [UInt8]?
    /// Place within one game: the game itself is 0, its update 1, everything else comes later.
    let order: Int
    /// What the package is, for example "Update 1.05".
    let kindText: String
    /// A PS4 cannot install such a package.
    let isForPs5: Bool
    /// Set when the console loads the package from the internet by itself.
    let address: String?
    /// Opens the file. Nil for packages that the console loads by itself.
    let open: (() throws -> RandomSource)?

    /// A package has either an address or a file.
    init(title: String, fileName: String, key: String, size: Int, contentId: String = "", contentType: String = "GD", digest: String = "", icon: [UInt8]? = nil,
         order: Int = 0, kindText: String = "", isForPs5: Bool = false, address: String? = nil, open: (() throws -> RandomSource)? = nil) {
        precondition((address == nil) != (open == nil), "A package has either an address or a file.")
        self.title = title
        self.fileName = fileName
        self.key = key
        self.size = size
        self.contentId = contentId
        self.contentType = contentType
        self.digest = digest
        self.icon = icon
        self.order = order
        self.kindText = kindText
        self.isForPs5 = isForPs5
        self.address = address
        self.open = open
    }

    /// ID of the game that the package belongs to, such as CUSA00001.
    fileprivate var group: String { contentId.count == 36 ? String(contentId.dropFirst(7).prefix(9)) : key }
}

enum SendState {
    case waiting, asking, loading, paused, done, failed, cancelled

    var isActive: Bool { self == .asking || self == .loading || self == .paused }
}

struct SendProgress: Equatable {
    /// A download that stands still has no useful speed.
    fileprivate static let slowest = 10_000.0

    var state = SendState.waiting
    var loaded = 0
    var total = 0
    var speed = 0.0
    var secondsLeft: Int?
    /// Reason of a failure or a hint for the user.
    var message = ""

    var fraction: Double? { total <= 0 ? nil : min(max(Double(loaded) / Double(total), 0), 1) }

    /// Amount, speed and time for the user.
    func describe() -> String {
        Texts.listOf([
            total > 0 ? t("{0} of {1}", ByteSize.format(loaded), ByteSize.format(total)) : ByteSize.format(loaded),
            speed > Self.slowest ? ByteSize.formatSpeed(speed) : nil,
            secondsLeft.map { t("{0} left", ByteSize.formatTime($0)) },
        ])
    }
}

/// A package in the queue.
final class SendItem: Hashable, Identifiable, @unchecked Sendable {
    let content: SendPackage
    let progress: StateValue<SendProgress>
    private let lock = Lock()
    private var currentTask: InstallTask?
    private var currentTransfer: Operation?
    private var wasCancelled = false

    fileprivate init(_ content: SendPackage) {
        self.content = content
        progress = StateValue(SendProgress(total: content.size))
    }

    fileprivate var task: InstallTask? {
        get { lock.run { currentTask } }
        set { lock.run { currentTask = newValue } }
    }

    fileprivate var isCancelled: Bool {
        get { lock.run { wasCancelled } }
        set { lock.run { wasCancelled = newValue } }
    }

    /// Ends the transfer of this package only.
    fileprivate var transfer: Operation? {
        get { lock.run { currentTransfer } }
        set { lock.run { currentTransfer = newValue } }
    }

    /// True when the installer on the console can pause the download.
    var canPause: Bool { task != nil }

    fileprivate func change(_ block: (inout SendProgress) -> Void) {
        progress.update {
            var value = $0
            block(&value)
            return value
        }
    }

    static func == (a: SendItem, b: SendItem) -> Bool { a === b }

    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// Sends packages to a console, one after the other. The console loads them from the web server of this class.
final class PackageQueue: @unchecked Sendable {
    private static let lingerTime = 15_000
    private static let lingerMost = 120_000

    let items = StateValue<[SendItem]>([])
    private let log: (String) -> Void
    private let server = Atomic<PkgServer?>(nil)

    init(log: @escaping (String) -> Void = { _ in }) { self.log = log }

    /// Adds packages at the end. The packages of one game stay together, the game comes before its update and its add-ons.
    @discardableResult
    func add(_ packages: [SendPackage]) -> [SendItem] {
        var added: [SendItem] = []
        items.update { all in
            var known = Set(all.filter { $0.progress.value.state == .waiting || $0.progress.value.state.isActive }.map(\.content.key))
            added = packages.filter { known.insert($0.key).inserted }.groupedBy(\.group).flatMap { $0.values.sortedBy(\.order) }.map { SendItem($0) }
            return all + added
        }
        return added
    }

    /// Takes a package out of the list. One that is being sent is cancelled first and stays in the list. This closes connections, so it belongs on a worker thread.
    func remove(_ item: SendItem) {
        item.isCancelled = true
        item.transfer?.cancel()
        if !item.progress.value.state.isActive { items.update { $0.filter { $0 !== item } } }
    }

    /// Removes everything that is finished, failed or cancelled.
    func clearFinished() { items.update { $0.filter { $0.progress.value.state.isActive || $0.progress.value.state == .waiting } } }

    /// Moves a waiting package one place up or down.
    func move(_ item: SendItem, _ down: Bool) {
        items.update { all in
            guard let from = all.firstIndex(of: item), let other = all.at(down ? from + 1 : from - 1), other.progress.value.state == .waiting else { return all }
            var all = all
            all.swapAt(from, down ? from + 1 : from - 1)
            return all
        }
    }

    /// Lets a failed or cancelled package wait again. It keeps its place, because an update needs its game first.
    func retry(_ item: SendItem) {
        item.isCancelled = false
        item.change { $0 = SendProgress(total: item.content.size) }
    }

    func pause(_ item: SendItem, _ operation: Operation) throws {
        guard let task = item.task else { return }
        try task.pause(operation)
        item.change {
            if $0.state != .loading { return }
            $0.state = .paused
            $0.speed = 0
            $0.secondsLeft = nil
        }
    }

    func resume(_ item: SendItem, _ operation: Operation) throws {
        guard let task = item.task else { return }
        try task.resume(operation)
        item.change { if $0.state == .paused { $0.state = .loading } }
    }

    /// The app calls this when it is visible again, see ``PkgServer/restartIfNeeded()``. Without a running transfer nothing happens.
    func restartIfNeeded() { server.value?.restartIfNeeded() }

    /// Sends all waiting packages, also the ones that are added or tried again in the meantime, and returns when the console has loaded everything.
    /// A package that fails does not stop the others, except when the installer cannot be reached at all. Cancelling the operation while the console loads a
    /// package fails with a ``CancellationException``. Afterwards it only stops the web server.
    /// - Parameter ownAddress: Address of this device in the network of the console.
    /// - Returns: The packages whose turn came.
    @discardableResult
    func run(_ host: String, _ installer: FoundInstaller, _ ownAddress: String, _ port: Int, _ operation: Operation) throws -> Set<SendItem> {
        var handled = Set<SendItem>()
        let server = try startServer(port)
        self.server.value = server
        defer {
            self.server.value = nil
            server.close()
        }
        log(t("The web server is running on port {0}.", server.port))
        try use(PackageInstallers.create(host, installer, ownAddress)) { service in
            repeat {
                while let item = firstWaiting {
                    handled.insert(item)
                    defer {
                        item.task = nil
                        item.transfer = nil
                    }
                    do {
                        try operation.branch { transfer in
                            item.transfer = transfer
                            if item.isCancelled { transfer.cancel() }
                            try send(item, server, service, installer, ownAddress, transfer)
                        }
                    } catch let error as CancellationException {
                        cancel(item)
                        if operation.isCancelled { throw error }
                    } catch {
                        log("\(item.content.title): \(describe(error))")
                        item.change {
                            $0.state = .failed
                            $0.message = describe(error)
                            $0.speed = 0
                            $0.secondsLeft = nil
                        }
                        if (error as? UserException)?.cause is IOException { throw error }
                    }
                }
            } while linger(server, operation)
        }
        return handled
    }

    private var firstWaiting: SendItem? { items.value.first { $0.progress.value.state == .waiting } }

    /// The console can read parts of the last package again, so the server stays a moment. The connection to the installer stays open, too.
    /// - Returns: True as soon as the user has added another package or tries one again.
    private func linger(_ server: PkgServer, _ operation: Operation) -> Bool {
        func quietTime() -> Int { currentTime - (server.packages.map(\.lastRequest).max() ?? 0) }
        if server.packages.contains(where: { $0.lastRequest > 0 }) {
            // The console has everything, so cancelling only ends the wait. The transfer itself is complete.
            quietly {
                try operation.begin(t("The console has loaded everything. The web server stops in a moment."))
                let end = currentTime + Self.lingerMost
                while firstWaiting == nil && currentTime < end && quietTime() < Self.lingerTime { try operation.sleep(200) }
            }
        }
        return !operation.isCancelled && firstWaiting != nil
    }

    private func startServer(_ port: Int) throws -> PkgServer {
        do {
            return try PkgServer.start(port: port, log: log)
        } catch is UserException {
            // The console gets the number with the address, so every free port is fine.
            return try PkgServer.start(port: 0, log: log)
        }
    }

    private func send(_ item: SendItem, _ server: PkgServer, _ service: PackageInstaller, _ installer: FoundInstaller, _ ownAddress: String, _ operation: Operation) throws {
        let content = item.content
        item.change {
            $0.state = .asking
            $0.message = ""
        }
        try operation.begin(content.title)
        let shared = try content.open.map { server.share(content.fileName, try $0(), content.key, icon: content.icon) }
        let address = shared.map { server.addressOf($0, ownAddress) } ?? content.address ?? ""
        log(shared == nil ? address : t("{0} is offered at {1}", content.fileName, address))
        let request = InstallRequest(
            url: address, name: content.title, contentId: content.contentId, contentType: content.contentType, size: content.size, digest: content.digest, icon: content.icon,
            iconUrl: shared.flatMap { server.iconOf($0, ownAddress) },
            manifestUrl: installer.kind == .goldHen ? server.manifestOf(content, address, ownAddress) : nil,
            hasStarted: { (shared?.lastRequest ?? 0) > 0 })
        do {
            let task = try service.install(request, operation)
            item.task = task
            log(t("The console has accepted {0}.", content.title))
            if shared == nil && task == nil {
                item.change {
                    $0.state = .done
                    $0.message = t("The console loads the package itself. Its download list shows the progress.")
                }
                return
            }
            item.change { $0.state = .loading }
            try watch(item, shared, task, operation)
            item.change {
                $0.state = .done
                $0.loaded = $0.total
                $0.speed = 0
                $0.secondsLeft = nil
                $0.message = ""
            }
        } catch let error as CancellationException {
            // A cancelled package is not offered any more.
            if let shared { server.remove(shared) }
            throw error
        }
    }

    /// Follows the progress until the console has the whole package.
    private func watch(_ item: SendItem, _ shared: SharedPackage?, _ task: InstallTask?, _ operation: Operation) throws {
        let start = uptime
        var nextCheck = start + 1000
        var state: TaskState?
        var speed = 0.0
        var lastLoaded = 0
        var lastTime = start
        while true {
            try operation.throwIfCancelled()
            if let task, uptime >= nextCheck {
                do {
                    state = try task.read(operation)
                } catch is UserException {
                    // The installer may be closed after the start. The own server still counts what the console has loaded.
                }
                nextCheck = uptime + 2000
            }
            let isPaused = item.progress.value.state == .paused
            if let state, state.error != 0, !isPaused { throw InstallErrors.failure(state.error) }
            let total = item.content.size > 0 ? item.content.size : state?.total ?? 0
            let known = max(shared?.loaded ?? 0, state?.done ?? 0)
            let loaded = total > 0 ? min(known, total) : known
            if state?.isFinished == true || (total > 0 && loaded >= total) { return }
            let time = uptime - lastTime
            if time >= 1000 {
                let current = Double(max(loaded - lastLoaded, 0)) * 1000 / Double(time)
                speed = speed <= 0 ? current : speed * 0.8 + current * 0.2
                lastLoaded = loaded
                lastTime = uptime
            }
            let quiet = min(currentTime - (shared?.lastRequest ?? 0), uptime - start)
            var hint = ""
            if !isPaused && shared != nil {
                if loaded == 0 && quiet > 20_000 {
                    hint = t("The console has not asked for the package yet. Look at its messages and its download list.")
                } else if quiet > 60_000 {
                    hint = t("The console has not loaded anything for {0}. Look at its download list.", ByteSize.formatTime(quiet / 1000))
                }
            }
            item.change {
                let isMoving = $0.state != .paused
                $0.loaded = loaded
                $0.total = total
                $0.speed = isMoving ? speed : 0
                $0.secondsLeft = isMoving && speed > SendProgress.slowest ? Int(Double(total - loaded) / speed) : nil
                $0.message = hint
            }
            try operation.report(loaded, max(1, total), text: textOf(item), amount: "")
            try operation.sleep(400)
        }
    }

    /// The progress for the notification, with the title when there are several packages.
    private func textOf(_ item: SendItem) -> String { Texts.listOf([items.value.count > 1 ? item.content.title : nil, item.progress.value.describe()]) }

    private func cancel(_ item: SendItem) {
        let task = item.task
        if let task { quietly { try task.remove(Operation()) } }
        let message = task == nil && item.progress.value.loaded > 0 ? t("Delete the unfinished download on the console, too.") : ""
        item.change {
            $0.state = .cancelled
            $0.speed = 0
            $0.secondsLeft = nil
            $0.message = message
        }
    }
}
