import SwiftUI

/// Extracts packages for the PS Vita, also those with PSP and PS1 games. The user enters the zRIF license key, and it stays on the device.
@MainActor @Observable
final class VitaPackageTool: PackageTool {
    /// Has the folders of a memory card of the console.
    nonisolated static let folder = "PS Vita"

    let source = PackageState()
    private(set) var card: PackageCard?
    private(set) var content: VitaContent?
    var license = ""

    override var page: AnyView { AnyView(VitaPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        launch { [self] in
            guard isFree(), try await source.choose(files.onlyFiles), let chosen = source.value else { return }
            card = nil
            content = nil
            license = ""
            guard let shown = await load(t("Reading {0}", chosen.file.name), work: { _ in try Self.read(chosen) }) else {
                source.error = takeError()
                return
            }
            content = shown.0
            card = shown.1
        }
    }

    private nonisolated static func read(_ chosen: ChosenPackage) throws -> (VitaContent, PackageCard) {
        try use(VitaPackageExtractor.open(chosen.file)) { package in
            let card = try cardOf(chosen)
            let problem = package.isComplete ? nil : t("The package is incomplete: {0} of {1}.", ByteSize.format(package.size), ByteSize.format(package.expectedSize))
            let icon = try card.head.icon ?? use(NpPackage.open(chosen.file)) { try $0.readFile("sce_sys/icon0.png") }
            let tags = [package.content.label] + card.head.tags.dropFirst(3)
            return (package.content, PackageCard(head: GameHead(title: package.title.nilIfEmpty ?? card.head.title, ids: package.contentId, tags: tags, icon: icon), warning: problem))
        }
    }

    func start() {
        launch { [self] in
            guard let chosen = source.require() else { return }
            let output = AppHost.shared.output, key = license
            guard let name = await folderFor(Self.folder, { try Self.findTaken(chosen, output, $0) }) else { return }
            await perform(t("Extracting the package")) { operation in
                let target = try output.open().folder(name)
                try use(VitaPackageExtractor.open(chosen.file)) { _ = try $0.extract(target, key, operation) }
                return ToolResult(t("The package was extracted into {0}.", target.name), files: [target])
            }
        }
    }

    /// The folder has other games, too. Only old files of this one are in the way.
    private nonisolated static func findTaken(_ chosen: ChosenPackage, _ output: OutputFolder, _ operation: Operation) throws -> Taken? {
        guard let output = output.find(), let target = try output.find(folder) as? StorageFolder else { return nil }
        let found = try use(VitaPackageExtractor.open(chosen.file)) { package in try package.existing(target).map { ($0, try package.isLocked(target)) } }
        guard let (old, isLocked) = found else { return nil }
        if !isLocked, let old = old as? StorageFolder, try !isFilled(old, operation) { return nil }
        let question = old is StorageFolder ? t("{0} already contains files. Files with the same name are replaced.", old.location) : t("{0} is already in {1}.", old.name, folder)
        return Taken(title: t("Replace files"), question: question, isLocked: isLocked, free: try output.uniqueName(folder, isFolder: true))
    }
}

private struct VitaPage: View {
    @Bindable var tool: VitaPackageTool

    var body: some View {
        ToolPage(tool) {
            AppCard { PackageField(tool.source, t("PS Vita package"), enabled: !tool.isBusy, help: "") { tool.open($0) } }
            if let card = tool.card {
                GameCard(card.head)
                if let warning = card.warning { WarningNotice(warning) }
            }
            if let content = tool.content { license(content) }
            AppCard {
                OutputRow(enabled: !tool.isBusy)
                Hint(t("Copy the content of the folder {0} to ux0: of the console, for example with VitaShell. Then choose \"Refresh livearea\" there.", VitaPackageTool.folder))
                PrimaryButton(t("Extract"), icon: .packageOpen, enabled: !tool.isBusy, isWide: true) { tool.start() }
            }
        }
    }

    /// In sight for games that need it, else only for those who look for it.
    @ViewBuilder
    private func license(_ content: VitaContent) -> some View {
        let help = t("A Vita game needs its zRIF key to be usable. PSP, PS1 and theme packages need none. PS Multi Tools does not look up keys.")
        if content.needsLicense {
            CardSection(t("License"), help: help) { key }
        } else if content.usesLicense {
            ExpandCard(t("License"), summary: t("zRIF key (optional)")) {
                Hint(help)
                key
            }
        }
    }

    private var key: some View {
        TextInput(t("zRIF key (optional)"), text: $tool.license, placeholder: t("Paste the zRIF key of the game"), enabled: !tool.isBusy, isCode: true, lines: 3) {
            PasteAction($tool.license, enabled: !tool.isBusy)
        }
    }
}
