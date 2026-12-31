import SwiftUI

/// Blocks the updates of an app in the databases of a PS5, on the console or in copies of the files.
@MainActor @Observable
final class AppDatabaseTool: Ps5FilesTool {
    enum Place: CaseIterable { case console, folder }

    let console = ConsoleState(.ps5, port: .ftp)
    let folder = FolderState("ps5.databases")
    let backups = ConsoleBackupList(UpdateBlocker.toolId)
    var place = Place.console
    var titleId = UpdateBlocker.youtubeId { didSet { titleError = nil } }
    private(set) var titleError: String?
    private(set) var chosen = Set(BlockedFile.allCases)

    override var page: AnyView { AnyView(AppDatabasePage(tool: self)) }

    override func onShown() { launch { [self] in await backups.refresh() } }

    /// Prepares the page for one title.
    func use(_ id: String) {
        if !isFree() { return }
        titleId = id
        place = .console
    }

    func choose(_ file: BlockedFile, _ isOn: Bool) { if isOn { chosen.insert(file) } else { chosen.remove(file) } }

    func block() {
        launch { [self] in
            titleError = UpdateBlocker.checkTitleId(titleId)
            let id = titleId.trim().uppercased()
            let address = place == .console ? console.require() : nil
            let target = place == .folder ? folder.require() : nil
            if titleError != nil || (address == nil && target == nil) { return }
            if chosen.isEmpty {
                refuse(t("Choose at least one file to change."))
                return
            }
            let files = chosen, store = AppHost.shared.backups
            let title = t(mark("name of a running job", "Block updates"))
            if let address {
                let question = UpdateBlocker.blockQuestion(id, address.host)
                if await !AppHost.shared.dialogs.confirm(t("Change the files of the console"), question, t("Block updates")) { return }
                await perform(title, kind: .console) { operation in
                    let change = try UpdateBlocker.block(address.ftp, id, files, store, operation)
                    return ToolResult(change.message, files: [change.backup.folder])
                }
                await backups.refresh()
            } else if let target {
                await perform(title) { ToolResult(try UpdateBlocker.blockInFolder(target, id, files, TemporaryFiles.folder, $0), files: [target]) }
            }
        }
    }

    func restore() {
        launch { [self] in
            guard let address = console.require(), let backup = await backups.choose() else { return }
            let question = UpdateBlocker.restoreQuestion(backup, address.host)
            if await !AppHost.shared.dialogs.confirm(t("Restore the backup"), question, t("Restore"), isDangerous: true) { return }
            await perform(t(mark("name of a running job", "Restore a backup")), kind: .console) { ToolResult(try UpdateBlocker.restore(address.ftp, backup, $0)) }
        }
    }
}

private struct AppDatabasePage: View {
    @Bindable var tool: AppDatabaseTool

    var body: some View {
        let isConsole = tool.place == .console
        InlinePanelPage(tool) {
            if isConsole { Notice(UpdateBlocker.warning, .triangleExclamationPoint, palette.warn, palette.warnSoft) }
            AppCard {
                ChipChoice(selected: $tool.place, choices: AppDatabaseTool.Place.allCases, enabled: !tool.isBusy) { $0 == .console ? t("Block on the console") : t("Block in a folder") }
                Hint(
                    isConsole ? t("Changes the files over FTP. The app saves the originals on this device first.")
                        : t("Changes copies of appinfo.db, app.db and param.json on this device. The app skips missing files.")
                )
                if isConsole { ConsoleField(state: tool.console, enabled: !tool.isBusy) } else { FolderInput(t("Folder with the files"), tool.folder, enabled: !tool.isBusy) }
                TitleIdInput(t("Title ID"), text: $tool.titleId, help: t("PPSA01650 is YouTube."), error: tool.titleError, enabled: !tool.isBusy)
                PrimaryButton(t("Block updates"), icon: .shield, enabled: !tool.isBusy, isWide: true) { tool.block() }
            }
            PanelPlace(tool: tool)
            FilesCard(tool: tool)
            if isConsole { ConsoleBackupCard(backups: tool.backups, enabled: !tool.isBusy) { tool.restore() } }
        }
    }
}

private struct FilesCard: View {
    let tool: AppDatabaseTool

    var body: some View {
        let chosen = tool.chosen
        let problem = chosen.isEmpty ? t("Choose at least one file to change.") : nil
        ExpandCard(t("Files to change"), summary: problem ?? Texts.listOf(BlockedFile.allCases.filter(chosen.contains).map(\.fileName))) {
            ForEach(BlockedFile.allCases, id: \.self) { file in
                SwitchRow(file.fileName, isOn: Binding { chosen.contains(file) } set: { tool.choose(file, $0) }, enabled: !tool.isBusy)
            }
            ErrorText(problem)
        }
    }
}
