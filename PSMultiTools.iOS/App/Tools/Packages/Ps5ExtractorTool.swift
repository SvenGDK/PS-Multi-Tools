import SwiftUI

/// Extracts PS5 packages: everything from fake-signed ones and packages for debug mode, the metadata from packages of the store.
@MainActor @Observable
final class Ps5ExtractorTool: ExtractorTool {
    var withInstallationData = false

    override var label: String { t("PS5 package") }

    override var extraction: PackageExtraction {
        Ps5Extraction(isLocked: card?.isLocked == true, passcode: passcode.text.nilIfEmpty ?? usualPasscode, withInstallationData: withInstallationData)
    }

    override var options: AnyView? { AnyView(Ps5Options(tool: self)) }
}

private struct Ps5Extraction: PackageExtraction {
    let isLocked: Bool
    let passcode: String
    let withInstallationData: Bool

    func read(_ chosen: ChosenPackage) throws -> PackageCard {
        let isLocked = try chosen.read { file, neighbours in try use(Ps5Package.open(file, folder: neighbours)) { $0.type != .debug } }
        return try cardOf(chosen, isLocked: isLocked)
    }

    private func open(_ chosen: ChosenPackage, _ operation: Operation) throws -> Ps5PackageExtractor {
        // A locked package only gives its metadata, without any options. It is there even when parts are missing.
        if isLocked { return try chosen.read { file, neighbours in try Ps5PackageExtractor.open(file, Ps5ExtractOptions(), operation, neighbours: neighbours) } }
        return try Ps5PackageExtractor.open(chosen.whole(), Ps5ExtractOptions(passcode: passcode, withInstallationData: withInstallationData), operation)
    }

    func list(_ chosen: ChosenPackage, _ operation: Operation) throws -> [ListedFile] { try use(open(chosen, operation)) { $0.files.map { ListedFile(path: $0.path, size: $0.size) } } }

    func extract(_ chosen: ChosenPackage, _ paths: Set<String>?, _ operation: Operation, _ target: () throws -> StorageFolder) throws -> ToolResult {
        try use(open(chosen, operation)) { package in
            let folder = try target()
            let result = try package.extract(folder, operation, selection: paths)
            let left = result.encrypted.count
            let message = Texts.sentences(
                t(result.files, "{0} file was extracted.", "{0} files were extracted.", result.files),
                package.hasGameFiles ? nil : t("The game files are encrypted and were left out."),
                left == 0 ? nil : t(left, "{0} encrypted file was left out.", "{0} encrypted files were left out.", left)
            )
            let check = package.hasGameFiles && paths == nil ? nextStep("ps5.app-check", t("Check PS5 app"), [folder]) : nil
            return ToolResult(message, files: [folder], actions: [check].compactMap { $0 })
        }
    }
}

private struct Ps5Options: View {
    @Bindable var tool: Ps5ExtractorTool

    var body: some View {
        if tool.card?.isLocked == true {
            InfoNotice(t("The game files of store packages are encrypted with a key that only a console has. Only param.json, pictures, trophies and tables can be extracted from this package."))
        } else {
            VStack(alignment: .leading, spacing: Metrics.gap) {
                if tool.passcode.isNeeded { AppCard { passcode } }
                let content = tool.withInstallationData ? t("With the installation data (sce_suppl)") : t("Without the installation data (sce_suppl)")
                ExpandCard(t("Options"), summary: tool.passcode.hiddenError ?? content) {
                    if !tool.passcode.isNeeded { passcode }
                    SwitchRow(
                        t("Also extract the installation data (sce_suppl)"), isOn: Binding { tool.withInstallationData } set: { tool.withInstallationData = $0; tool.update() },
                        help: t("Tables for the installer. They are not needed to run or repack the app."), enabled: !tool.isWorking
                    )
                }
            }
        }
    }

    private var passcode: some View {
        PasscodeInput(
            tool.passcode, help: t("Fake-signed packages only need it for their network files and licenses. If you enter nothing, the app uses 32 zeros, like most packages."),
            enabled: !tool.isWorking
        )
    }
}
