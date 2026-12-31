import SwiftUI

/// Sets a lower SDK version in decrypted programs. For 6.xx and 7.xx it also patches system libraries into "fakelib".
@Observable
final class BackportTool: Tool {
    @ObservationIgnored let folder = FolderState()
    /// The game in the chosen folder.
    private(set) var game: GameHead?
    var sdk = Ps5Sdk.default
    var keepsOriginals = true
    var patchesLibraries = false

    override var page: AnyView { AnyView(BackportPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard let chosen = files.compactMap({ $0 as? StorageFolder }).first, isFree() else { return }
        folder.set(chosen)
        read(chosen)
    }

    /// Folders without a game are fine, too. Then there is only no card.
    func read(_ chosen: StorageFolder?) {
        game = nil
        // The last result says nothing about this folder.
        result = nil
        log.clear()
        guard let chosen else { return }
        launch { [self] in
            let found: GameHead? = await inBackground {
                do {
                    return try cardOf(chosen).head
                } catch {
                    AppLog.info("Backport", "No game in \(chosen.name)", error)
                    return nil
                }
            }
            if folder.folder === chosen { game = found }
        }
    }

    func start() {
        guard isFree(), let chosen = folder.require() else { return }
        let target = sdk, keeps = keepsOriginals, withPatches = patchesLibraries && Backport.hasPatches(sdk)
        launch { [self] in
            if !keeps {
                let isSure = await AppHost.shared.dialogs.confirm(t("Change SDK version"), t("{0} will be changed without a backup.", chosen.name), t("Change SDK version"), isDangerous: true)
                if !isSure { return }
            }
            await perform(t("Changing the SDK version")) { operation in
                let outcome = try Backport.run(chosen, target, keeps, withPatches ? Backport.patches(target) : [:], operation)
                let next = outcome.state == .good ? nextStep("ps5.fself", t("Fake sign programs"), [chosen]) : nil
                return ToolResult(outcome, actions: [next].compactMap { $0 })
            }
        }
    }
}

private struct BackportPage: View {
    @Bindable var tool: BackportTool

    var body: some View {
        let isEnabled = !tool.isBusy
        let hasPatches = Backport.hasPatches(tool.sdk)
        FormPage(tool) {
            AppCard {
                FolderInput(t("Folder with decrypted programs"), tool.folder, help: t("The folder of a game or any folder with decrypted ELF, PRX and SPRX files."), enabled: isEnabled) { tool.read($0) }
            }
            if let game = tool.game { GameCard(game) }
        } second: {
            CardSection(t("Options")) {
                // The marks keep "7.xx" together in Arabic and Persian. Otherwise the number comes last.
                ChoiceInput(t("Firmware of the console"), selected: $tool.sdk, choices: Ps5Sdk.all, help: t("Afterwards the programs start on this version and on newer ones."), enabled: isEnabled, detail: \.detail) { "\u{2066}\($0.label)\u{2069}" }
                SwitchRow(t("Create backups (.bak)"), isOn: $tool.keepsOriginals, enabled: isEnabled)
                SwitchRow(
                    t("Patch system libraries and save them fake-signed in fakelib"), isOn: Binding { tool.patchesLibraries && hasPatches } set: { tool.patchesLibraries = $0 },
                    help: hasPatches ? t("The console loads these libraries instead of its own.") : t("There are patches for 6.xx and 7.xx only."), enabled: isEnabled && hasPatches
                )
            }
            AppCard {
                if tool.keepsOriginals {
                    InfoNotice(t("The app changes the decrypted programs in this folder. The originals stay next to them with the extension .bak."))
                } else {
                    WarningNotice(t("The app changes the decrypted programs in this folder. Without backups you cannot undo this."))
                }
                PrimaryButton(t("Change SDK version"), icon: .clockFading, enabled: isEnabled, isWide: true) { tool.start() }
            }
        }
    }
}
