import SwiftUI

/// Extracts the files of a PS4 fake package, or of a retail package with its passcode.
@MainActor @Observable
final class Ps4PackageTool: ExtractorTool {
    var layout = Ps4ExtractLayout.application

    override var label: String { t("PS4 package") }

    override var extraction: PackageExtraction { Ps4Extraction(passcode: passcode.text.nilIfEmpty, layout: layout) }

    override var options: AnyView? { AnyView(Ps4Options(tool: self)) }
}

private struct Ps4Extraction: PackageExtraction {
    private static let system = "sce_sys/"
    let passcode: String?
    let layout: Ps4ExtractLayout

    func read(_ chosen: ChosenPackage) throws -> PackageCard {
        // Other packages fail here with a clear message.
        try chosen.read { file, _ in try Ps4Package.open(file).close() }
        return try cardOf(chosen)
    }

    private func open(_ chosen: ChosenPackage, _ operation: Operation) throws -> Ps4PackageExtractor {
        try Ps4PackageExtractor.open(chosen.whole(), passcode: passcode, operation: operation)
    }

    func list(_ chosen: ChosenPackage, _ operation: Operation) throws -> [ListedFile] { try use(open(chosen, operation)) { $0.files.map { ListedFile(path: $0.path, size: $0.size) } } }

    func extract(_ chosen: ChosenPackage, _ paths: Set<String>?, _ operation: Operation, _ target: () throws -> StorageFolder) throws -> ToolResult {
        try use(open(chosen, operation)) { package in
            let folder = try target()
            let count = try package.extract(folder, layout, operation, selection: paths)
            let sfo = try folder.at("sce_sys/param.sfo") ?? folder.at("Sc0/param.sfo")
            let actions = [sfo.flatMap { nextStep(sfoEditor, t("Open PARAM.SFO"), [$0], icon: .table) }].compactMap { $0 }
            return ToolResult(t(count, "{0} file was extracted.", "{0} files were extracted.", count), files: [folder], actions: actions)
        }
    }

    func targetOf(_ path: String) -> String {
        if layout == .application { return path }
        return path.hasPrefix(Self.system) ? "Sc0/" + path.removePrefix(Self.system) : "Image0/" + path
    }
}

private struct Ps4Options: View {
    @Bindable var tool: Ps4PackageTool

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            if tool.passcode.isNeeded { AppCard { passcode } }
            ExpandCard(t("Options"), summary: tool.passcode.hiddenError ?? Texts.titled(t("Folder layout"), Self.nameOf(tool.layout))) {
                ChoiceInput(
                    t("Folder layout"), selected: $tool.layout, choices: [.application, .imageAndSystem], help: Self.detailOf(tool.layout), enabled: !tool.isBusy, detail: Self.detailOf, text: Self.nameOf
                )
                if !tool.passcode.isNeeded { passcode }
            }
        }
    }

    private var passcode: some View {
        PasscodeInput(tool.passcode, help: t("Fake packages need none. A retail package only opens with the passcode it was built with."), enabled: !tool.isWorking)
    }

    private static func nameOf(_ layout: Ps4ExtractLayout) -> String { layout == .application ? t("One app folder (sce_sys inside)") : t("Image0 and Sc0") }

    private static func detailOf(_ layout: Ps4ExtractLayout) -> String {
        layout == .application ? t("The layout a PS4 uses. Emulators and the library read it.") : t("The two folders of the PS4 publishing tools.")
    }
}
