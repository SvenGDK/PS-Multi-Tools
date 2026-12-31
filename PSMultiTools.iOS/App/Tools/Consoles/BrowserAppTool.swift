import SwiftUI

/// Puts the web browser on the home screen of a PS5.
@MainActor @Observable
final class BrowserAppTool: Ps5FilesTool {
    let console = ConsoleState(.ps5, port: .ftp)
    let backups = ConsoleBackupList(BrowserInstaller.toolId)
    /// The folder Tools of version 16 has the files for both methods, so one field is enough.
    let folder = FolderState("ps5.browser")

    /// What the chosen folder has. Nil when nothing of it is of use.
    private(set) var files: [ResultLine]?
    var method = BrowserMethod.automatic { didSet { folder.error = nil } }
    var startPage = "" { didSet { pageError = nil } }
    private(set) var pageError: String?

    override var page: AnyView { AnyView(BrowserAppPage(tool: self)) }

    override func onShown() {
        folder.onLate = { [weak self] in self?.folderChanged() }
        launch { [self] in
            await checkFolder()
            await backups.refresh()
        }
    }

    static var origin: String { t("They are part of PS Multi Tools 16: copy its folder Tools to this device and choose it here.") }

    /// The folder Tools of version 16. The folder of the program around it is fine, too. Runs on a worker thread, because it looks into the folder.
    private nonisolated static func source(_ folder: StorageFolder) throws -> StorageFolder { try folder.find("Tools") as? StorageFolder ?? folder }

    private nonisolated static func installer(_ address: FtpAddress, _ folder: StorageFolder?, _ store: ConsoleBackups) throws -> BrowserInstaller {
        let files = try folder.map(source)
        return BrowserInstaller(address: address, backups: store, systemFiles: files, appFiles: files)
    }

    func folderChanged() { launch { [self] in await checkFolder() } }

    private func checkFolder() async {
        guard let chosen = folder.folder else { return }
        do {
            let lines = try await inBackgroundThrowing {
                let source = try Self.source(chosen)
                return BrowserFiles.allCases.map { kind in
                    let missing = kind.missingIn(kind.locate(source))
                    return ResultLine(state: missing == nil ? .good : .warning, text: kind.label, detail: missing.map { t("Missing: {0}", $0) } ?? "")
                }
            }
            if folder.folder !== chosen { return }
            files = lines.contains { $0.state == .good } ? lines : nil
            if files == nil { folder.error = Texts.sentences(t("The files of the browser are not in this folder."), Self.origin) }
        } catch {
            // The folder can be gone since the last visit.
            files = nil
            folder.error = describe(error)
        }
    }

    func install() {
        launch { [self] in
            let address = console.require()?.ftp
            let chosen = folder.require()
            pageError = startPage.isBlank || Web.isAddress(startPage) ? nil : t("Enter an address that starts with http:// or https://.")
            guard let address, let chosen else { return }
            if let pageError {
                // The field can stand in a closed card.
                refuse(Texts.titled(t("Start page"), pageError))
                return
            }
            let method = method, startPage = startPage, store = AppHost.shared.backups
            let installer: BrowserInstaller
            do {
                let (ready, problem) = try await inBackgroundThrowing {
                    let installer = try Self.installer(address, chosen, store)
                    return (installer, installer.problem(method))
                }
                installer = ready
                folder.error = problem
                if problem != nil { return }
            } catch {
                folder.error = describe(error)
                return
            }
            if await !AppHost.shared.dialogs.confirm(t("Install the web browser"), installer.question, t("Install")) { return }
            await perform(info.name, kind: .console) { operation in
                let (message, backup) = try installer.install(method, startPage, operation)
                return ToolResult(message, files: [backup?.folder].compactMap { $0 })
            }
            await backups.refresh()
        }
    }

    /// Looks what is possible. This changes nothing on the console.
    func check() {
        launch { [self] in
            guard let address = console.require()?.ftp else { return }
            let chosen = folder.folder, store = AppHost.shared.backups
            await perform(t(mark("name of a running job", "Check")), kind: .console) { operation in
                let found = try Self.installer(address, chosen, store).check(operation)
                return ToolResult(found.message, state: found.isReady ? .good : .warning)
            }
        }
    }

    func restore() {
        launch { [self] in
            guard let address = console.require()?.ftp, let backup = await backups.choose() else { return }
            let question = BrowserInstaller.restoreQuestion(backup, address.host)
            if await !AppHost.shared.dialogs.confirm(t("Restore app.db"), question, t("Restore"), isDangerous: true) { return }
            await perform(t(mark("name of a running job", "Restore a backup")), kind: .console) { ToolResult(try BrowserInstaller.restore(address, backup, $0)) }
        }
    }
}

private struct BrowserAppPage: View {
    @Bindable var tool: BrowserAppTool

    var body: some View {
        InlinePanelPage(tool) {
            // Only the entry in app.db needs the care. The system app does not touch a database.
            if tool.method != .system { Notice(BrowserInstaller.warning, .triangleExclamationPoint, palette.warn, palette.warnSoft) }
            AppCard {
                ConsoleField(state: tool.console, enabled: !tool.isBusy)
                FolderInput(t("Files of the browser"), tool.folder, help: BrowserAppTool.origin, enabled: !tool.isBusy) { _ in tool.folderChanged() }
                if let files = tool.files { ReportLines(lines: files) }
                FlowRow {
                    PrimaryButton(t("Install"), icon: .globe, enabled: !tool.isBusy) { tool.install() }
                    SecondaryButton(t("Check the connection and the files"), icon: .listChecks, enabled: !tool.isBusy) { tool.check() }
                }
                Hint(t("The check changes nothing on the console."))
            }
            PanelPlace(tool: tool)
            ExpandCard(t("Options"), summary: Texts.titled(t("Method"), tool.method.label)) {
                ChoiceInput(t("Method"), selected: $tool.method, choices: BrowserMethod.allCases, help: tool.method.help, enabled: !tool.isBusy) { $0.label }
                TextInput(
                    t("Start page"), text: $tool.startPage, placeholder: BrowserInstaller.startPage, help: t("Empty: the usual start page."), error: tool.pageError, enabled: !tool.isBusy,
                    isCode: true, keyboard: .URL
                )
            }
            ConsoleBackupCard(backups: tool.backups, enabled: !tool.isBusy) { tool.restore() }
        }
    }
}
