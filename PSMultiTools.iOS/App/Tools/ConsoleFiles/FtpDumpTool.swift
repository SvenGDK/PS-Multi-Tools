import SwiftUI

/// Copies games, discs, folders, decrypted programs and system libraries from a PS5 to this device.
@MainActor @Observable
final class FtpDumpTool: Tool {
    private nonisolated static let portKey = "ps5.dump.port"
    private nonisolated static let targetKey = "ps5.dumps"
    /// Joins the parts of a package.
    private nonisolated static let discTool = "ps5.disc"
    /// The core creates new folders below this one.
    fileprivate nonisolated static let dumps = "Dumps"

    let console = ConsoleState(.ps5, port: .ftp)
    /// The payload with the decrypted programs sends them itself, so this copy needs no FTP port.
    let sender = ConsoleState(.ps5)
    let target = FolderState(targetKey)
    private(set) var source = DumpSource.gameAndMetadata
    private(set) var folder = "/data"
    private(set) var folderError: String?
    private(set) var port = AppHost.shared.settings.value(portKey)?.toInt() ?? GameDumper.programPort
    private(set) var portError: String?
    var skipsComplete = false
    /// The app looks into the target folder and asks before it replaces something.
    private(set) var isAsking = false

    override var page: AnyView { AnyView(FtpDumpPage(tool: self)) }

    func choose(_ value: DumpSource) {
        if value == source { return }
        source = value
        result = nil
        log.clear()
    }

    func setFolder(_ value: String) {
        folder = value
        folderError = nil
    }

    func setPort(_ value: Int) {
        port = value
        portError = nil
        AppHost.shared.settings.setValue(Self.portKey, value > 0 ? String(value) : nil)
    }

    /// Asks before it replaces files, then copies.
    /// - Parameter present: The folder of an earlier copy that has stopped. Its complete files stay.
    func copy(into present: StorageFolder? = nil) {
        if isBusy || isAsking { return }
        let source = source, path = folder.trim(), port = port
        let address = (source == .programs ? sender : console).require()
        folderError = source == .folder && !path.hasPrefix("/") ? t("Enter a folder such as {0}.", "/data") : nil
        portError = source == .programs && !HostNames.isValidPort(port) ? t("Enter a port from 1 to 65535.") : nil
        guard let address, folderError == nil, portError == nil else { return }
        let target = present ?? target.folder, skipsComplete = skipsComplete || present != nil, output = AppHost.shared.output
        let hasDiscTool = AppHost.shared.tools.find(Self.discTool) != nil
        isAsking = true
        launch { [self] in
            defer { isAsking = false }
            let (job, question) = try await inBackgroundThrowing {
                let job = DumpJob(source: source, address: address.ftp, folder: path, target: target, output: try output.open(), skipsComplete: skipsComplete, programPort: port)
                return (job, try job.question())
            }
            if let question, await !AppHost.shared.dialogs.confirm(t("Folder is not empty"), question, t("Replace files"), isDangerous: true) { return }
            let known = await inBackground { Self.folders(job.output).map(\.name) }
            let before = self.job
            await perform(Texts.titled(info.name, source.label), kind: .console) { try Self.resultOf(job, job.run($0), $0, hasDiscTool) }
            // "Continue" would leave out the files that the user wants to replace.
            guard question == nil, let ended = self.job else { return }
            // Without the permission for the local network, no copy starts. One that was meant to go on can still do that later.
            if ended !== before || present != nil { await offerToContinue(job, ended, known) }
        }
    }

    private nonisolated static func resultOf(_ job: DumpJob, _ outcome: Outcome, _ operation: Operation, _ hasDiscTool: Bool) throws -> ToolResult {
        // The game on a disc is a package in several parts.
        guard job.source == .disc, hasDiscTool, let folder = outcome.files.first as? StorageFolder, try !Ps5DiscBackup.find(folder, operation: operation).isEmpty else { return ToolResult(outcome) }
        return ToolResult(outcome, actions: [ResultAction(label: t("Join the parts"), icon: .merge) { AppHost.shared.openTool(discTool, [folder]) }])
    }

    /// A game has many gigabytes, so a copy that has stopped goes on in the same folder.
    private func offerToContinue(_ job: DumpJob, _ ended: Job, _ known: [String]) async {
        guard let stopped = result, ended.state == .failed || ended.state == .cancelled else { return }
        guard let present = await inBackground({ Self.startedFolder(job, known) }), job.source.canContinue else { return }
        let next = ResultAction(label: t("Continue"), icon: .rotateCw) { [weak self] in
            guard let self, !isBusy else { return }
            source = job.source
            folder = job.folder
            copy(into: present)
        }
        result = ToolResult(stopped.message, state: stopped.state, actions: [next])
    }

    /// The folder with the files of a copy that has stopped, nil when there are none.
    private nonisolated static func startedFolder(_ job: DumpJob, _ known: [String]) -> StorageFolder? {
        guard let folder = job.target ?? folders(job.output).first(where: { !known.contains($0.name) }) else { return nil }
        if (try? folder.list().isEmpty) == false { return folder }
        // The copy had nothing to do, for example because there is no disc in the drive.
        if job.target == nil { quietly { try folder.delete() } }
        return nil
    }

    private nonisolated static func folders(_ output: StorageFolder) -> [StorageFolder] { ((try? (output.find(dumps) as? StorageFolder)?.list()) ?? []).compactMap { $0 as? StorageFolder } }

    /// The folders that the FTP browser offers, so nobody has to type a long path.
    func chooseFolder() {
        launch { [self] in
            let favorites = FtpFavorites(.ps5).paths.map { DialogChoice(value: $0, title: RemotePath.nameOf($0), text: $0, icon: .star) }
            let places = FtpServer.of(.ps5).places.map { DialogChoice(value: $0.path, title: $0.name, text: $0.path, icon: .folder) }
            if let path = await AppHost.shared.dialogs.choose(t("Frequently used folders"), favorites + places) { setFolder(path) }
        }
    }
}

private struct FtpDumpPage: View {
    @Bindable var tool: FtpDumpTool

    var body: some View {
        let isReady = !tool.isBusy
        let usual = AppHost.shared.output.label + "/" + FtpDumpTool.dumps
        ToolPage(tool) {
            AppCard {
                ChoiceInput(t("What to copy"), selected: Binding { tool.source } set: { tool.choose($0) }, choices: DumpSource.allCases, help: tool.source.help, enabled: isReady) { $0.label }
                if tool.source == .programs {
                    ConsoleField(state: tool.sender, enabled: isReady)
                    PortInput(t("Dumper port"), port: Binding { tool.port } set: { tool.setPort($0) }, error: tool.portError, enabled: isReady)
                } else {
                    ConsoleField(state: tool.console, enabled: isReady)
                }
                if tool.source == .folder {
                    TextInput(t("Folder on the PS5"), text: Binding { tool.folder } set: { tool.setFolder($0) }, placeholder: "/data", error: tool.folderError, enabled: isReady, isCode: true, keyboard: .URL) {
                        IconAction(.folderTree, t("Frequently used folders"), enabled: isReady, tint: palette.accentText) { tool.chooseFolder() }
                    }
                }
            }
            ExpandCard(t("Target"), summary: tool.target.folder?.location ?? usual) {
                FolderInput(t("Save to"), tool.target, help: t("Empty: a new folder below {0}.", usual), enabled: isReady, canClear: true)
                if tool.source.canContinue {
                    SwitchRow(
                        t("Leave out files that are already complete"), isOn: $tool.skipsComplete,
                        help: t("Continues a copy that was interrupted. Files with the same size are not copied again."), enabled: isReady
                    )
                }
            }
            PrimaryButton(t("Copy"), icon: .hardDriveDownload, enabled: isReady && !tool.isAsking, isWide: true) { tool.copy() }
        }
    }
}
