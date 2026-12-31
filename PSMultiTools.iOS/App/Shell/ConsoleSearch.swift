import SwiftUI

/// Searches the home network for consoles and keeps what it has found.
@MainActor @Observable
final class FinderState {
    @ObservationIgnored private var operation: Operation?
    private(set) var found: [FoundConsole] = []
    private(set) var isRunning = false
    private(set) var hasRun = false
    private(set) var error: String?

    /// Starts a search. It takes a few seconds and shows consoles as soon as they answer.
    func start() {
        if isRunning { return }
        isRunning = true
        error = nil
        Task {
            do { try await search() } catch is CancellationException {} catch { self.error = describe(error) }
            operation = nil
            isRunning = false
            hasRun = true
        }
    }

    func stop() {
        guard let operation else { return }
        DispatchQueue.global().async { operation.cancel() }
    }

    private func search() async throws {
        if await !NetworkPermission.isAllowed() { throw LocalNetworkException() }
        let current = Operation()
        operation = current
        found = []
        let result: [FoundConsole]? = try await inBackgroundThrowing { () -> [FoundConsole]? in
            let networks = Connections.localNetworks()
            if networks.isEmpty { return nil }
            let finder = ConsoleFinder(networks: networks) { host, port, operation in try InstallerFinder.webService(host, port, operation).map { ($0.kind.console, $0.kind.label) } }
            return try finder.find(current, onChange: { list in
                DispatchQueue.main.async { MainActor.assumeIsolated { if self.operation === current { self.found = list } } }
            })
        }
        if current.isCancelled { return }
        if let result { found = result } else { error = t("This device has no network connection. Connect it to the Wi-Fi network that the console uses.") }
    }
}

/// The search as a window over a page.
@MainActor
enum ConsoleSearch {
    /// Lets the user choose one of the consoles in the network. Nil when they cancel.
    /// - Parameter consoles: The ones that the page works with. Others are listed, too, but the user cannot choose them.
    static func choose(_ consoles: [ConsoleId]) async -> FoundConsole? {
        guard let top = await Screens.settledTop() else { return nil }
        let finder = FinderState()
        finder.start()
        defer { finder.stop() }
        return await withCheckedContinuation { next in
            var isDone = false
            let close = { (choice: FoundConsole?) in
                if isDone { return }
                isDone = true
                next.resume(returning: choice)
            }
            top.present(SheetController(rootView: ConsoleSearchSheet(finder: finder, consoles: consoles, onChoose: close).themed) { close(nil) }, animated: true)
        }
    }
}

extension FoundConsole {
    /// Name for the list: the one that the user gave the console, or its type.
    @MainActor
    var title: String { name.isEmpty ? console.map { ConsoleInfo.of($0).name } ?? t("Unknown device") : name }

    /// Address, type, version and what answers on the console.
    @MainActor
    var details: String {
        let type = console.map { ConsoleInfo.of($0).name }
        return Texts.listOf([address, type == title ? nil : type, version.isEmpty ? nil : t("System software {0}", version), isStandby ? t("Rest mode") : nil] + services)
    }
}

private struct ConsoleSearchSheet: View {
    let finder: FinderState
    let consoles: [ConsoleId]
    let onChoose: (FoundConsole?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let found = finder.found.sortedBy { fits($0) ? 0 : 1 }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FinderStatus(finder: finder)
                    if !found.isEmpty {
                        ListCard {
                            ForEach(Array(found.enumerated()), id: \.element.address) { i, item in
                                if i > 0 { RowDivider() }
                                ListRow(
                                    item.title, text: item.details, maxTextLines: 3, enabled: fits(item),
                                    leading: { ConsolePicture(console: item.console) }, action: { choose(item) }
                                )
                            }
                        }
                    }
                    if !finder.isRunning { LinkButton(t("Search again"), icon: .refreshCw) { finder.start() } }
                }
                .padding(16)
            }
            .background(palette.solid)
            .navigationTitle(t("Find consoles"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("Cancel")) { choose(nil) } } }
        }
    }

    /// Not every console says what it is, so the user can also choose an unknown device.
    private func fits(_ item: FoundConsole) -> Bool { item.console.map(consoles.contains) ?? true }

    private func choose(_ item: FoundConsole?) {
        dismiss()
        onChoose(item)
    }
}

/// Says what the search is doing, and what to check when it finds nothing.
struct FinderStatus: View {
    let finder: FinderState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if finder.isRunning {
                Hint(t("Searching your network. This takes a few seconds."))
                JobBar(fraction: nil)
            } else if let error = finder.error {
                Notice(error, .triangleExclamationPoint, palette.warn, palette.warnSoft)
            } else if finder.hasRun && finder.found.isEmpty {
                Notice(t("No console was found. Turn the console on and connect it to the same network as this device."), .circleQuestionMark, palette.warn, palette.warnSoft)
            }
        }
    }
}

/// The picture of a console, or a question mark for an unknown device.
struct ConsolePicture: View {
    let console: ConsoleId?
    var size: CGFloat = 44

    var body: some View {
        if let console { ConsolePlate(console: ConsoleInfo.of(console), size: size) } else { IconPlate(.circleQuestionMark, palette.fgDim, palette.bgControl, size: size) }
    }
}
