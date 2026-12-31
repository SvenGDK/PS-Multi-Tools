import SwiftUI

/// Writes the owner data into TAR archives that the updater of the PS3 expects.
@MainActor @Observable
final class FixTarTool: Tool {
    let archives = FilesState()
    var keepsCopies = true

    override var page: AnyView { AnyView(FixTarPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        if !isFree() { return }
        clearResult()
        archives.set(files.onlyFiles)
    }

    func fix() {
        guard isFree(), let files = archives.require() else { return }
        let withCopies = keepsCopies, output = AppHost.shared.output
        launch {
            await self.perform(t("Fixing {0}", Texts.firstOf(files.map(\.name), most: 2))) { ToolResult(try TarFixer.fix(files, withCopies ? output.open() : nil, $0)) }
        }
    }
}

private struct FixTarPage: View {
    @Bindable var tool: FixTarTool

    var body: some View {
        ToolPage(tool) {
            AppCard { FilesInput(t("TAR archives"), tool.archives, help: t("The archives themselves are changed. The files inside stay the same."), enabled: !tool.isBusy) }
            AppCard {
                SwitchRow(t("Keep a copy with the extension .bak"), isOn: $tool.keepsCopies, enabled: !tool.isBusy)
                // iOS gives the app no access to the folder of a chosen file, so the copies go into the folder for results.
                if tool.keepsCopies { OutputRow(enabled: !tool.isBusy) }
            }
            PrimaryButton(t("Fix headers"), icon: .wrench, enabled: !tool.isBusy, isWide: true) { tool.fix() }
        }
    }
}
