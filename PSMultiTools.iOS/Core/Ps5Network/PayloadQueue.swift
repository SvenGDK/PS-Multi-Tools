import Foundation

/// What happened with a line of the payload list.
enum PayloadState {
    case waiting, sending, sent, failed
}

/// One line of the list: a file, the wait before it and its port.
struct PayloadItem: Identifiable {
    /// Stays the same while the line changes.
    let id: Int
    /// What the app needs to find the file again after a restart.
    let key: String
    let name: String
    fileprivate let file: StorageFile?
    /// Seconds to wait before the file is sent, counted from the end of the previous one.
    fileprivate(set) var delay = 0
    /// Nil: the payload port of the console.
    fileprivate(set) var port: Int?
    /// Sends the size in front of the file, as the mast1c0re loader expects it.
    fileprivate(set) var usesHeader = false
    /// What looks wrong with the file, nil when nothing does.
    fileprivate(set) var hint: String?
    fileprivate(set) var state = PayloadState.waiting

    /// The place of the file in words, "" when it does not exist any more.
    var location: String { file?.location ?? "" }
}

/// Payloads that are sent one after the other to a PS4 or PS5.
final class PayloadQueue: @unchecked Sendable {
    /// An hour is more than any payload needs.
    static let maxDelay = 3600

    let items = StateValue<[PayloadItem]>([])
    private let find: (String) throws -> StorageFile?
    private let onChange: (String) -> Void
    private let lastId = Atomic(0)

    /// - Parameters:
    ///   - find: Finds a file of the saved list again, nil when it is gone.
    ///   - onChange: Called with the list as text after every change, so the app can save it.
    init(find: @escaping (String) throws -> StorageFile?, onChange: @escaping (String) -> Void = { _ in }) {
        self.find = find
        self.onChange = onChange
    }

    /// Title of the question that ``run(_:_:_:_:onRefused:)`` asks.
    static var refusedTitle: String { t("The payload receiver is off") }

    /// Adds a file at the end. Returns an error text when it is no payload, otherwise nil.
    func add(_ key: String, _ file: StorageFile, _ console: ConsoleId) -> String? {
        if !PayloadFiles.isPayload(file.name) { return t("{0} is not a payload. ELF, BIN, JAR, JS and LUA files can be sent.", file.name) }
        let port = PayloadFiles.defaultPort(file.name, 0)
        let item = PayloadItem(id: lastId.add(1), key: key, name: file.name, file: file, port: port == 0 ? nil : port, hint: hintFor(file, console))
        change { $0.append(item) }
        return nil
    }

    func remove(_ id: Int) { change { $0.removeAll { $0.id == id } } }

    /// Moves a line one place up or down.
    func move(_ id: Int, _ down: Bool) {
        change { all in
            guard let from = all.firstIndex(where: { $0.id == id }) else { return }
            let to = down ? from + 1 : from - 1
            if all.indices.contains(to) { all.swapAt(from, to) }
        }
    }

    func setDelay(_ id: Int, _ seconds: Int) { change(id) { $0.delay = min(max(seconds, 0), Self.maxDelay) } }

    /// - Parameter port: Nil for the payload port of the console.
    func setPort(_ id: Int, _ port: Int?) {
        change(id) {
            $0.port = port
            if port == PayloadFiles.mast1corePort { $0.usesHeader = true }
        }
    }

    func setHeader(_ id: Int, _ isOn: Bool) { change(id) { $0.usesHeader = isOn } }

    /// Looks at the files again, because another console was chosen or a file can be gone.
    func check(_ console: ConsoleId) {
        for item in items.value {
            let hint = hintFor(item.file, console)
            update(item.id) { $0.hint = hint }
        }
    }

    /// Sends all payloads in their order and returns a message for the user.
    /// - Parameters:
    ///   - payloadPort: Port for the lines without an own one.
    ///   - onRefused: GoldHEN ends its BinLoader after every payload. The app shows this question and returns true when the user has turned it on again.
    func run(_ host: String, _ payloadPort: Int, _ console: ConsoleId, _ operation: Operation, onRefused: (String) throws -> Bool = { _ in false }) throws -> String {
        let jobs = items.value
        if jobs.isEmpty { throw UserException(t("Add a payload first.")) }
        jobs.forEach { setState($0, .waiting) }
        // All lines are checked first, so the list does not stop half way because of a typing error.
        for job in jobs {
            if !exists(job.file) { throw UserException(t("{0} does not exist anymore. Remove the line or choose the file again.", job.location.nilIfEmpty ?? job.name)) }
            if !HostNames.isValidPort(job.port ?? payloadPort) { throw UserException(t("{0}: enter a port from 1 to 65535.", job.name)) }
        }
        let address = host.trim()
        for (i, job) in jobs.enumerated() {
            for left in stride(from: job.delay, to: 0, by: -1) {
                try operation.begin(t("{0} will be sent in {1} s", job.name, left))
                try operation.sleep(1000)
            }
            setState(job, .sending)
            let port = job.port ?? payloadPort
            do {
                try send(job, address, port, console, operation, onRefused)
                setState(job, .sent)
                operation.log(t("{0} was sent to {1}:{2}.", job.name, address, port))
            } catch let error as CancellationException {
                setState(job, .waiting)
                throw error
            } catch {
                setState(job, .failed)
                if jobs.count == 1 { throw error }
                let rest = i + 1 < jobs.count ? t("The payloads after it were not sent.") : nil
                throw UserException(Texts.sentences(Texts.titled(job.name, describe(error)), rest), cause: error)
            }
        }
        return jobs.count == 1 ? t("{0} was sent.", jobs[0].name) : t(jobs.count, "{0} payload was sent.", "{0} payloads were sent.", jobs.count)
    }

    /// The list for the settings.
    func toJson() -> String {
        Json.list(items.value.map {
            .object(["Path": .text($0.key), "Name": .text($0.name), "Delay": .number($0.delay), "Port": .number($0.port ?? 0), "Header": .bool($0.usesHeader)])
        }).written
    }

    /// Reads the list of the last visit. Damaged text gives an empty list.
    func load(_ json: String?, _ console: ConsoleId) {
        let saved = json.flatMap { try? JsonText.parse($0) }?.list ?? []
        items.value = saved.compactMap(\.object).filter { !$0.text("Path").isEmpty }.map { entry in
            let key = entry.text("Path")
            let file = try? find(key)
            let port = entry.int("Port").flatMap { HostNames.isValidPort($0) ? $0 : nil }
            return PayloadItem(
                id: lastId.add(1), key: key, name: file?.name ?? entry.text("Name").nilIfEmpty ?? key.substringAfterLast("/"), file: file,
                delay: min(max(entry.int("Delay") ?? 0, 0), Self.maxDelay), port: port, usesHeader: entry.text("Header") == "true", hint: hintFor(file, console))
        }
    }

    /// Sends one payload. The user gets the time to turn the BinLoader of GoldHEN on again.
    private func send(_ job: PayloadItem, _ host: String, _ port: Int, _ console: ConsoleId, _ operation: Operation, _ onRefused: (String) throws -> Bool) throws {
        guard let file = job.file else { throw FileNotFoundException(job.name) }
        while true {
            do {
                return try PayloadFiles.send(file, host, port, operation, withHeader: job.usesHeader)
            } catch let error as UserException {
                // Other reasons, such as a console that is off, are no reason to ask.
                guard console == .ps4, let reason = error.cause as? ConnectException, reason.message.containsIgnoreCase("refused") else { throw error }
                let question = t("The PS4 refuses the connection for {0}. GoldHEN turns its BinLoader off after every payload. Turn on \"BinLoader Server\" in the GoldHEN settings, then continue.", job.name)
                if try !onRefused(question) { throw error }
                try operation.throwIfCancelled()
            }
        }
    }

    private func hintFor(_ file: StorageFile?, _ console: ConsoleId) -> String? {
        guard let file, exists(file) else { return t("This file does not exist anymore.") }
        do {
            return try PayloadFiles.warning(file, console)
        } catch {
            return describe(error)
        }
    }

    private func exists(_ file: StorageFile?) -> Bool {
        guard let source = try? file?.open() else { return false }
        source.close()
        return true
    }

    private func setState(_ item: PayloadItem, _ state: PayloadState) { update(item.id) { $0.state = state } }

    private func update(_ id: Int, _ block: (inout PayloadItem) -> Void) {
        items.update { all in
            guard let index = all.firstIndex(where: { $0.id == id }) else { return all }
            var all = all
            block(&all[index])
            return all
        }
    }

    private func change(_ id: Int, _ block: (inout PayloadItem) -> Void) {
        update(id, block)
        onChange(toJson())
    }

    private func change(_ block: (inout [PayloadItem]) -> Void) {
        items.update {
            var all = $0
            block(&all)
            return all
        }
        onChange(toJson())
    }
}
