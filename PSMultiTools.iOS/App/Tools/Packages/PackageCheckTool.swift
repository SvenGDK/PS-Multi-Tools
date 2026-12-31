import SwiftUI

/// Checks a PS5 package before it goes to a console.
@MainActor @Observable
final class PackageCheckTool: PackageTool {
    private static let contentIdForm = Pattern("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}-[A-Z0-9]{16}")

    let source = PackageState()
    private(set) var card: PackageCard?
    var withContent = true
    private(set) var contentId = ""
    private(set) var contentIdError: String?

    override var page: AnyView { AnyView(PackageCheckPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        launch { [self] in
            guard isFree(), try await source.choose(files.onlyFiles), let chosen = source.value else { return }
            card = nil
            card = await load(t("Reading {0}", chosen.file.name)) { _ in
                // Other packages fail here with a clear message.
                try chosen.read { file, neighbours in try Ps5Package.open(file, folder: neighbours).close() }
                return try cardOf(chosen)
            }
            if card == nil { source.error = takeError() }
        }
    }

    func setContentId(_ value: String) {
        contentId = value
        contentIdError = nil
    }

    func start() {
        launch { [self] in
            guard let chosen = source.require() else { return }
            // The field gets its text back in capital letters here. Changes while someone types can swallow letters.
            let id = contentId.trim().uppercased()
            contentId = id
            contentIdError = id.isEmpty || Self.contentIdForm.matches(id) ? nil : t("Enter a content ID such as IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX.")
            if contentIdError != nil { return }
            let withContent = withContent
            await perform(t("Checking the package")) { operation in
                // All parts together are what a console gets, so nobody has to merge them for the check.
                let report = try chosen.read { file, neighbours in
                    try use(Ps5Package.open(file, folder: neighbours)) { package in
                        try Ps5PackageCheck.run(package, id, withContent, operation) { try Ps5ProgramReader.open(file, operation, neighbours: neighbours) }
                    }
                }
                let actions = [
                    report.state == .wrong || chosen.problem != nil ? nil : nextStep(sender, t("Send to console"), chosen.entries),
                    chosen.parts.count > 1 && chosen.problem == nil ? nextStep("pkg.merger", t("Merge parts"), chosen.entries) : nil,
                    nextStep("ps5.pkg.viewer", t("Show package"), chosen.entries),
                ]
                return resultOf(report, actions.compactMap { $0 })
            }
        }
    }
}

private struct PackageCheckPage: View {
    @Bindable var tool: PackageCheckTool

    var body: some View {
        ToolPage(tool) {
            AppCard { PackageField(tool.source, t("PS5 package"), enabled: !tool.isBusy) { tool.open($0) } }
            if let card = tool.card {
                GameCard(card.head)
                if let warning = card.warning { WarningNotice(warning) }
            }
            ExpandCard(t("Options"), summary: tool.contentIdError ?? tool.contentId.nilIfBlank ?? t("Expected content ID"), isOpenAtFirst: tool.contentIdError != nil) {
                TextInput(
                    t("Expected content ID"), text: Binding { tool.contentId } set: { tool.setContentId($0) }, placeholder: "UP0000-PPSA00000_00-0000000000000000",
                    help: t("Can be empty. An update needs the content ID of the installed game."), error: tool.contentIdError, enabled: !tool.isBusy, isCode: true
                )
            }
            AppCard {
                SwitchRow(
                    t("Look for damage"), isOn: $tool.withContent,
                    help: t("Reads the complete file and compares it with its checksums. Large packages take a few minutes."), enabled: !tool.isBusy
                )
                PrimaryButton(t("Check"), icon: .packageCheck, enabled: !tool.isBusy && (tool.source.value == nil || tool.card != nil), isWide: true) { tool.start() }
            }
        }
    }
}
