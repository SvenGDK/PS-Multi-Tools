import SwiftUI

/// The packages of one update: its parts in their order and the merged file.
final class UpdateSet: Identifiable {
    private static let versionInName = Pattern("-A([0-9]{2})([0-9]{2})-V[0-9]{4}$", ignoreCase: true)

    /// Common part of the file names.
    let name: String
    let items: [UpdateItem]
    let titleId: String
    /// The packages that have to be merged. The first piece of a small update has no number in its name, so the last part tells what it is.
    let parts: [UpdateItem]
    let isMerged: Bool

    private init(_ name: String, _ items: [UpdateItem]) {
        self.name = name
        self.items = items
        titleId = items[0].titleId
        isMerged = items.contains(where: \.isMerged)
        let numbered = items.filter { $0.update?.part.isEmpty == false }
        let isSmall = !numbered.isEmpty && numbered.allSatisfy { $0.update?.isSource == true }
        parts = items.filter { item in item.isPiece || (isSmall && item.fileName.equalsIgnoreCase(name + ".pkg")) }
    }

    var id: String { name.lowercased() }

    /// True when all listed parts are on this device.
    var isComplete: Bool { !parts.isEmpty && parts.allSatisfy { $0.state == .loaded } }

    /// Packages that a console can install as they are.
    var whole: [UpdateItem] { items.filter { item in item.state == .loaded && !parts.contains { $0 === item } } }

    /// For example "01.10" in "UP9000-PPSA01325_00-ASTROBOT00000000-A0110-V0100".
    var version: String? { Self.versionInName.find(name).map { "\($0[1]).\($0[2])" } }

    /// The name of the update stands above all files, so only their ends are different.
    func shortNameOf(_ item: UpdateItem) -> String { isShort(item) ? "\u{2026}" + item.fileName.dropFirst(name.count) : item.fileName }

    func isShort(_ item: UpdateItem) -> Bool { item.fileName.count > name.count + 4 && item.fileName.hasPrefixIgnoreCase(name) }

    static func nameOf(_ item: UpdateItem) -> String { item.update?.set ?? item.fileName }

    /// The updates in the order of their names.
    static func of(_ items: [UpdateItem]) -> [UpdateSet] {
        items.groupedBy { nameOf($0).lowercased() }.sortedBy(\.key).map { UpdateSet(nameOf($0.values[0]), $0.values.sortedBy(placeOf)) }
    }

    private static func placeOf(_ item: UpdateItem) -> Int {
        let part = item.update?.part ?? ""
        return part.isEmpty ? -1 : Int(part) ?? .max
    }
}

/// Loads the packages that the user has chosen, at most three at once.
@MainActor @Observable
final class UpdateDownloads {
    private static let mostAtOnce = 3

    @ObservationIgnored private let toolId: String
    @ObservationIgnored private let updates: GameUpdates
    /// Runs after every download.
    @ObservationIgnored var onChange: () -> Void = {}

    private var waiting: [Int] = []
    private var running: [Int: Job] = [:]
    /// Packages that wait for the check of their server.
    private var checked: [Int] = []
    /// Why the last download of a package has failed.
    private var problems: [Int: String] = [:]
    /// Servers with an unknown certificate that the user has accepted, by the host in the address of the package.
    @ObservationIgnored private var accepted: [String: UntrustedHost] = [:]

    init(_ toolId: String, _ updates: GameUpdates) {
        self.toolId = toolId
        self.updates = updates
    }

    var isRunning: Bool { !running.isEmpty }

    var isBusy: Bool { isRunning || !waiting.isEmpty || !checked.isEmpty }

    func jobOf(_ item: UpdateItem) -> Job? { running[item.id] }

    func problemOf(_ item: UpdateItem) -> String? { problems[item.id] }

    func isActive(_ item: UpdateItem) -> Bool { running[item.id] != nil || waiting.contains(item.id) || checked.contains(item.id) }

    /// Starts downloads. The question about a certificate comes now and not when the package has its turn, because the user may be away then.
    func add(_ items: [UpdateItem]) async {
        let new = items.filter { $0.canLoad && !isActive($0) }
        let unsure = new.filter { $0.mayHaveCertificateProblem && accepted[Self.hostOf($0)] == nil }
        checked += unsure.map(\.id)
        waiting += new.filter { item in !unsure.contains { $0 === item } }.map(\.id)
        if isBusy { Notifications.ask() }
        startNext()
        for item in unsure where checked.contains(item.id) {
            let isAllowed = await isAllowed(item)
            // The user can cancel while the app asks the server.
            if let index = checked.firstIndex(of: item.id) {
                checked.remove(at: index)
                if isAllowed { waiting.append(item.id) }
            }
            startNext()
        }
    }

    func cancel(_ item: UpdateItem) {
        waiting.removeAll { $0 == item.id }
        checked.removeAll { $0 == item.id }
        if let job = running[item.id] { AppHost.shared.jobs.cancel(job) }
    }

    func cancelAll() {
        waiting = []
        checked = []
        running.values.forEach(AppHost.shared.jobs.cancel)
    }

    private func isAllowed(_ item: UpdateItem) async -> Bool {
        let name = Self.hostOf(item), toolId = toolId
        if accepted[name] != nil { return true }
        let host: UntrustedHost? = await inBackground {
            do {
                return try item.address.flatMap { try UntrustedHost.find($0) }
            } catch {
                // The download itself tells the user about other problems.
                AppLog.info(toolId, "The certificate of \(item.fileName) is unknown", error)
                return nil
            }
        }
        guard let host else { return true }
        let question = updates.certificateQuestion(item, host.host)
        if await !AppHost.shared.dialogs.confirm(t("The certificate is not trusted"), question, t("Download from {0}", host.host), isDangerous: true) { return false }
        accepted[name] = host
        return true
    }

    private func startNext() {
        while running.count < Self.mostAtOnce && !waiting.isEmpty {
            let id = waiting.removeFirst()
            guard let item = updates.state.value.items.first(where: { $0.id == id && $0.canLoad }) else { continue }
            problems[id] = nil
            let host = accepted[Self.hostOf(item)], output = AppHost.shared.output, updates = updates
            running[id] = AppHost.shared.jobs.start(toolId, item.fileName, .cloudDownload, .work, JobLog(), onEnd: { [weak self] in self?.end(id, $0) }) { operation in
                let folder = try output.open()
                let file = try updates.load(id, folder) { address, name in try FileDownload(accepted: host).download(address, folder, name, operation) }
                return ToolResult(Texts.titled(item.fileName, t("Downloaded")), files: [file])
            }
        }
    }

    private func end(_ id: Int, _ job: Job) {
        running[id] = nil
        if job.state == .failed { problems[id] = job.result?.message ?? "" }
        startNext()
        onChange()
        // One message at the end is enough when all went well.
        if job.state == .failed || !isBusy { AppHost.shared.onJobEnd(job) }
    }

    private static func hostOf(_ item: UpdateItem) -> String { item.address.flatMap(WebAddress.hostOf) ?? "" }
}
