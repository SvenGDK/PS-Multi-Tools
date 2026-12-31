import SwiftUI

/// Tells whether the app or game in a folder can start.
@MainActor @Observable
final class AppCheckTool: PackageTool {
    let source = FolderState()
    private(set) var head: GameHead?

    override var page: AnyView { AnyView(AppCheckPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard let folder = files.first as? StorageFolder, isFree() else { return }
        source.set(folder)
        show(folder)
    }

    /// Folders without param.json show nothing. The check tells what is wrong with them.
    func show(_ folder: StorageFolder?) {
        head = nil
        guard let folder else { return }
        launch { [self] in
            let read = await load(t("Reading {0}", folder.name)) { _ -> [GameHead] in
                do {
                    return FileInspector.identify(folder) == .ps5Folder ? [try cardOf(folder).head] : []
                } catch is UserException {
                    return []
                }
            }
            if read == nil { source.error = takeError() }
            head = read?.first
        }
    }

    func start() {
        launch { [self] in
            guard let folder = source.require() else { return }
            await perform(t("Checking the app")) { operation in
                let found = try Ps5LaunchCheck.run(folder, operation)
                let actions = [
                    found.canBePacked ? nextStep("ps5.pkg.builder", t("Build package"), [folder]) : nil,
                    found.hasUnsigned ? nextStep("ps5.fself", t("Fake sign programs"), [folder]) : nil,
                ]
                return resultOf(found.report, actions.compactMap { $0 })
            }
        }
    }
}

private struct AppCheckPage: View {
    let tool: AppCheckTool

    var body: some View {
        ToolPage(tool) {
            AppCard {
                FolderInput(t("Folder of the app or game"), tool.source, help: t("The files are only read."), enabled: !tool.isBusy) { tool.show($0) }
                if tool.head == nil { check }
            }
            if let head = tool.head { GameCard(head) { check } }
        }
    }

    private var check: some View { PrimaryButton(t("Check"), icon: .rocket, enabled: !tool.isBusy, isWide: true) { tool.start() } }
}
