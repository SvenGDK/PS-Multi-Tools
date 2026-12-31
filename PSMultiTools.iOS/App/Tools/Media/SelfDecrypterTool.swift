import SwiftUI

/// Sends a decrypter or dumper payload to the PS5 and shows what it prints.
@Observable
final class SelfDecrypterTool: Tool {
    private static let setting = "ps5.self.payload"
    /// Stands for a file of the user.
    private static let ownFile = "file"
    private nonisolated static let finished = "Dump Complete!"
    /// Projects whose payloads tell what they do. The first one is the usual choice.
    private static let projects = ["idlesauce/PS5-SELF-Decrypter", "EchoStretch/ps5-app-dumper"]

    @ObservationIgnored let console = ConsoleState(.ps5, port: .payload)
    @ObservationIgnored let file = FileState()
    /// Title of a payload in the download list, or ``ownFile``.
    private var choice = AppHost.shared.settings.value(SelfDecrypterTool.setting) ?? ""
    /// Why the file of the user may not work, nil when nothing is wrong.
    private(set) var warning: String?

    override var page: AnyView { AnyView(SelfDecrypterPage(tool: self)) }

    /// The decrypters and dumpers of the download list.
    var known: [DownloadEntry] { AppHost.shared.catalog.of(.ps5).filter { Self.projects.contains($0.repo ?? "") && $0.asset != nil } }

    /// Nil for a file of the user.
    var chosen: DownloadEntry? {
        if choice == Self.ownFile { return nil }
        let known = known
        return known.first { $0.title == choice } ?? known.first { $0.repo == Self.projects[0] }
    }

    override func open(_ files: [StorageEntry]) {
        guard let payload = files.onlyFiles.first, isFree() else { return }
        choice = Self.ownFile
        file.set(payload)
        inspect(payload)
    }

    func choose(_ entry: DownloadEntry?) {
        choice = entry?.title ?? Self.ownFile
        AppHost.shared.settings.setValue(Self.setting, choice)
    }

    func inspect(_ payload: StorageFile?) {
        warning = nil
        guard let payload else { return }
        launch { [self] in
            let found: String? = await inBackground { do { return try PayloadFiles.warning(payload, .ps5) } catch { return describe(error) } }
            if file.file === payload { warning = found }
        }
    }

    func start() {
        if !isFree() { return }
        let address = console.require(), entry = chosen
        let own = entry == nil ? file.require() : nil
        guard let address, entry != nil || own != nil else { return }
        let payloads = AppHost.shared.payloads
        launch { [self] in
            await perform(t("Running the payload"), kind: .console) { operation in
                let payload = try own ?? payloads.get(entry?.repo ?? "", entry?.asset ?? "", operation)
                let isSent = Atomic(false)
                let output: String
                do {
                    output = try use(payload.open()) { source in
                        try PayloadSession.run(address.host, address.payloadPort, payload.name, SentSource(source) { isSent.value = true }, operation) { operation.log($0) }
                    }
                } catch {
                    // The payload does not notice when the user has stopped to listen.
                    if error is CancellationException && isSent.value { return ToolResult(Texts.sentences(t("Canceled."), t("The payload may still run on the console.")), state: .warning) }
                    throw error
                }
                if output.containsIgnoreCase(Self.finished) { return ToolResult(t("The dump is complete. The files are on the console or on its USB drive.")) }
                return ToolResult(output.isBlank ? t("The payload was sent and ended without output.") : t("The payload ended without reporting a complete dump. See the log."), state: .warning)
            }
        }
    }
}

private struct SelfDecrypterPage: View {
    let tool: SelfDecrypterTool

    var body: some View {
        let isEnabled = !tool.isBusy
        let chosen = tool.chosen
        FormPage(tool) {
            AppCard {
                ConsoleField(state: tool.console, enabled: isEnabled)
                Hint(t("Start a payload loader on the console first. The page listens until the payload ends. \"Cancel\" closes the connection."))
            }
        } second: {
            AppCard {
                ChoiceInput(t("Payload"), selected: Binding { tool.chosen } set: { tool.choose($0) }, choices: tool.known + [nil], enabled: isEnabled) { $0.map { t($0.title) } ?? t("Your own file") }
                if chosen == nil {
                    FileInput(t("File"), tool.file, help: t("For example ps5-self-decrypter.elf. It saves its files on the console or on a USB drive."), enabled: isEnabled) { tool.inspect($0) }
                    if let warning = tool.warning { WarningNotice(warning) }
                } else {
                    Hint(t("Downloads the newest version from GitHub and sends it to the ELF loader. It is kept for the next time."))
                }
                PrimaryButton(t("Send and show output"), icon: .send, enabled: isEnabled, isWide: true) { tool.start() }
            }
        } panel: {
            PayloadOutput(tool: tool)
        }
    }
}

/// Like the usual panel of a tool, but the log is always open and in sight, because the output is what the user waits for.
private struct PayloadOutput: View {
    private static let highest: CGFloat = 480
    private static let line: CGFloat = 17
    let tool: SelfDecrypterTool

    var body: some View {
        if tool.hasPanel {
            VStack(alignment: .leading, spacing: Metrics.gap) {
                if tool.isBusy, let job = tool.job { ProgressCard(job: job) { tool.cancel() } }
                if let result = tool.result, !result.isEmpty { ResultCard(result: result) { tool.result = nil } }
                if tool.hasLog {
                    AppCard(spacing: 8) {
                        HStack {
                            Heading(t(mark("the messages of a tool", "Log"))).frame(maxWidth: .infinity, alignment: .leading)
                            CopyAction { tool.log.text }
                        }
                        LogLines(log: tool.log).frame(height: min(Self.highest, max(120, CGFloat(tool.log.lines.count) * Self.line + 24)))
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("job-panel")
        }
    }
}

/// A payload that tells when its last byte is on the way.
private final class SentSource: RandomSource {
    private let source: RandomSource
    private let onEnd: () -> Void

    init(_ source: RandomSource, onEnd: @escaping () -> Void) {
        self.source = source
        self.onEnd = onEnd
    }

    var size: Int { source.size }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        let read = try source.read(position, buffer, count)
        if position + read >= size { onEnd() }
        return read
    }
}
