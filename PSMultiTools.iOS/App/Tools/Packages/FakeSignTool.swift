import SwiftUI

/// Fake signs all decrypted programs in the folder of an app and can bring the originals back.
@MainActor @Observable
final class FakeSignTool: PackageTool {
    let source = FolderState()
    private(set) var head: GameHead?
    private(set) var content: SignedPrograms.Content?
    var keepsOriginals = true

    override var page: AnyView { AnyView(FakeSignPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard let folder = files.first as? StorageFolder, isFree() else { return }
        source.set(folder)
        show(folder)
    }

    func show(_ folder: StorageFolder?) {
        head = nil
        content = nil
        guard let folder else { return }
        launch { [self] in
            guard let read = await load(t("Reading {0}", folder.name), work: { operation in (try Self.headOf(folder), try SignedPrograms.read(folder, operation)) }) else {
                source.error = takeError()
                return
            }
            head = read.0
            content = read.1
        }
    }

    /// Folders without param.json have no picture and no title. Their programs can be signed all the same.
    private nonisolated static func headOf(_ folder: StorageFolder) throws -> GameHead {
        do {
            if FileInspector.identify(folder) == .ps5Folder { return try cardOf(folder).head }
        } catch is UserException {}
        return GameHead(title: folder.name, ids: "", tags: [], icon: nil)
    }

    func sign() {
        launch { [self] in
            guard let folder = source.require(), let found = content else { return }
            var replacesBackups = false
            let dialogs = AppHost.shared.dialogs
            if !keepsOriginals {
                let text = t(
                    found.decrypted,
                    "{0} decrypted program will be replaced. Without a backup it cannot be changed again.",
                    "{0} decrypted programs will be replaced. Without a backup they cannot be changed again.",
                    found.decrypted
                )
                if await !dialogs.confirm(t("Sign without backups?"), text, t("Sign"), isDangerous: true) { return }
            } else if found.older > 0 {
                let choices = [DialogChoice(value: false, title: t("Keep the older ones")), DialogChoice(value: true, title: t("Replace them"))]
                let text = t(found.older, "{0} decrypted program has a backup from an earlier run (.esbak).", "{0} decrypted programs have a backup from an earlier run (.esbak).", found.older)
                guard let choice = await dialogs.choose(t("There are older backups"), choices, text: text) else { return }
                replacesBackups = choice
            }
            let keeps = keepsOriginals, replaces = replacesBackups
            await run(folder, t("Signing programs")) { try SignedPrograms.sign(folder, keeps, replaces, $0) }
        }
    }

    func restore() {
        launch { [self] in
            guard let folder = source.require() else { return }
            await run(folder, t("Restoring programs")) { try SignedPrograms.restore(folder, $0) }
        }
    }

    private func run(_ folder: StorageFolder, _ title: String, _ work: @escaping (Operation) throws -> Outcome) async {
        await perform(title) { operation in
            let outcome = try work(operation)
            let check = outcome.state == .good ? nextStep("ps5.app-check", t("Check PS5 app"), [folder]) : nil
            return ToolResult(outcome, actions: [check].compactMap { $0 })
        }
        // A cancelled job has changed a part of the programs, too.
        if let now = await inBackground({ try? SignedPrograms.read(folder, Operation()) }) { content = now }
    }
}

private struct FakeSignPage: View {
    @Bindable var tool: FakeSignTool

    var body: some View {
        ToolPage(tool) {
            AppCard { FolderInput(t("Folder of the app or game"), tool.source, enabled: !tool.isBusy) { tool.show($0) } }
            if let found = tool.content, let head = tool.head {
                GameCard(head, fallback: .folder) {
                    Text(Texts.inOrder(countsOf(found))).font(.body).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                    if found.decrypted > 0 {
                        SwitchRow(
                            t("Keep the originals as .esbak"), isOn: $tool.keepsOriginals,
                            help: t("They are needed to change the programs again. Packages made with PS Multi Tools leave them out."), enabled: !tool.isBusy
                        )
                        PrimaryButton(t("Fake sign"), icon: .signature, enabled: !tool.isBusy, isWide: true) { tool.sign() }
                    } else {
                        Hint(t("There are no decrypted programs in this folder. Signed ones do not have to be signed again."))
                    }
                    if found.backups > 0 { SecondaryButton(t("Restore the originals"), icon: .rotateCcw, enabled: !tool.isBusy, isWide: true) { tool.restore() } }
                }
            }
        }
    }

    private func countsOf(_ found: SignedPrograms.Content) -> String {
        Texts.titled(t("Programs and libraries"), Texts.listOf([
            t(found.decrypted, "{0} decrypted", "{0} decrypted", found.decrypted),
            t(found.signed, "{0} signed", "{0} signed", found.signed),
            found.backups > 0 ? t(found.backups, "{0} backup", "{0} backups", found.backups) : nil,
        ]))
    }
}
