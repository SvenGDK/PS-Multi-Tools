import SwiftUI

/// Builds a package from the folder of a PS5 app or game.
@MainActor @Observable
final class BuilderTool: PackageTool {
    /// What the page shows of the folder.
    struct Found {
        let head: GameHead
        /// Names the programs that cannot start.
        let problem: String?
    }

    let source = FolderState()
    private(set) var found: Found?
    @ObservationIgnored let passcode: PasscodeState
    var isPacked = true
    var isAddOn = false
    var addOnKey = ""
    /// Fields show what is wrong after a build that could not start.
    private(set) var isChecked = false
    /// Changes when the card with the options has to open, because something in it is wrong.
    private(set) var openings = 0

    override init(_ info: ToolInfo) {
        var check = {}
        let passcode = PasscodeState { check() }
        check = { [weak passcode] in if let passcode { passcode.problem = Ps5PackageOptions.checkPasscode(passcode.text) } }
        self.passcode = passcode
        super.init(info)
        passcode.enter(Ps5PackageOptions.defaultPasscode)
    }

    override var page: AnyView { AnyView(BuilderPage(tool: self)) }

    private var entitlementKey: String { addOnKey.filter { !$0.isWhitespace } }

    var keyError: String? { isAddOn && !entitlementKey.isEmpty ? Ps5PackageOptions.checkEntitlementKey(entitlementKey) : nil }

    /// What is wrong with the options.
    var optionsError: String? { passcode.error ?? keyError }

    override func open(_ files: [StorageEntry]) {
        guard let folder = files.first as? StorageFolder, isFree() else { return }
        source.set(folder)
        show(folder)
    }

    func show(_ folder: StorageFolder) {
        found = nil
        launch {
            self.found = await self.load(t("Reading {0}", folder.name)) { operation in
                let files = try Ps5AppFiles.of(folder, operation)
                let head = try cardOf(folder).head
                let tags = head.tags + [Counts.files(files.count), ByteSize.format(files.size)]
                return Found(head: GameHead(title: head.title, ids: head.ids, tags: tags, icon: head.icon), problem: try files.findProblem(operation))
            }
            if self.found == nil { self.source.error = self.takeError() }
        }
    }

    func build() {
        let folder = source.require()
        isChecked = optionsError != nil
        if isChecked { openings += 1 }
        guard let folder, !isChecked, isFree() else { return }
        var options = Ps5PackageOptions(isPacked: isPacked, isAddOn: isAddOn)
        if !passcode.text.isEmpty { options.passcode = passcode.text }
        if !entitlementKey.isEmpty { options.entitlementKey = entitlementKey }
        let output = AppHost.shared.output
        launch { [options] in
            if await inBackground({ Self.isInside(folder, output) }) {
                throw UserException(t("Save the package outside of the app folder, otherwise it becomes part of the next package."))
            }
            guard let name = await self.packageName(FileNames.clean(folder.name) + ".pkg") else { return }
            await self.perform(t("Building the package")) { operation in
                // Files can have changed since the choice of the folder.
                let files = try Ps5AppFiles.of(folder, operation)
                for program in files.replacedPrograms { operation.log(t("{0} is encrypted. The package uses its readable copy.", program)) }
                let built = try Ps5PackageBuilder.build(files, packagesFolder(output), name, options, operation)
                let file = [built.file]
                return ToolResult(
                    t("The package was built ({0}).", ByteSize.format(built.file.size)), state: built.notes.isEmpty ? .good : .warning, files: file,
                    lines: built.notes.map { ResultLine(state: .warning, text: $0) },
                    actions: [nextStep(sender, t("Send to console"), file), nextStep("ps5.pkg.viewer", t("Show package"), file)].compactMap { $0 }
                )
            }
        }
    }

    /// True when the package would be saved into the folder that it is made of.
    private nonisolated static func isInside(_ folder: StorageFolder, _ output: OutputFolder) -> Bool {
        guard let folder = folder as? DiskFolder, let target = (try? output.open()) as? DiskFolder else { return false }
        return (AppFolders.clean(target.path) + "/" + packages + "/").hasPrefix(AppFolders.clean(folder.path) + "/")
    }
}

private struct BuilderPage: View {
    let tool: BuilderTool

    var body: some View {
        ToolPage(tool) {
            AppCard {
                FolderInput(
                    t("Folder of the app or game"), tool.source,
                    help: t("Backups (.esbak) and files that belong to an old package are left out. Encrypted programs are replaced by their readable copies from the folder \"decrypted\"."),
                    enabled: !tool.isBusy
                ) { if let folder = $0 { tool.show(folder) } }
            }
            if let found = tool.found {
                GameCard(found.head)
                if let problem = found.problem { WarningNotice(problem) }
            }
            ExpandCard(t("Options"), summary: summary, isOpenAtFirst: tool.isChecked) { BuilderOptions(tool: tool) }.id(tool.openings)
            AppCard {
                OutputRow(enabled: !tool.isBusy)
                VStack(alignment: .leading, spacing: 6) {
                    Hint(t("The files go into the folder {0}.", packages))
                    Hint(t("The package is fake-signed, with all of its programs. A console needs kstuff to install and start it."))
                }
                PrimaryButton(t("Build package"), icon: .packagePlus, enabled: !tool.isBusy, isWide: true) { tool.build() }
            }
        }
    }

    /// What the closed card says about the options.
    private var summary: String {
        tool.optionsError ?? Texts.listOf([
            tool.isAddOn ? t("Add-on without program") : nil, tool.isPacked ? t("Compress files") : nil, tool.passcode.text.contains { $0 != "0" } ? t("Passcode") : nil,
        ])
    }
}

private struct BuilderOptions: View {
    @Bindable var tool: BuilderTool

    var body: some View {
        PasscodeInput(tool.passcode, help: t("Encrypts the network files and licenses in the package. 32 zeros are usual."), enabled: !tool.isBusy)
        SwitchRow(
            t("Compress files"), isOn: $tool.isPacked, help: t("Makes the package smaller, in the same way as the publishing tools. The build takes longer."), enabled: !tool.isBusy
        )
        SwitchRow(t("Add-on without program"), isOn: $tool.isAddOn, enabled: !tool.isBusy)
        if tool.isAddOn {
            EditorInput(
                t("Key of the add-on (only if the game asks for one)"), text: $tool.addOnKey, placeholder: t("32 characters"), error: tool.isChecked ? tool.keyError : nil,
                enabled: !tool.isBusy, keyboard: .asciiCapable
            ) { _ in PasteAction($tool.addOnKey, enabled: !tool.isBusy) }
        }
    }
}
