import SwiftUI

/// Adds the ESR patch to PS2 DVD images and removes it.
@MainActor @Observable
final class EsrTool: DiscTool {
    struct Known {
        let state: EsrState
        /// False when the app may only read the file.
        let canEdit: Bool
    }

    let image = FileState()
    let name = NameState()
    private(set) var known: Known?
    /// Writes a changed copy. Otherwise the job changes the chosen file itself.
    var keepsOriginal = true
    private(set) var calls = 0

    override var page: AnyView { AnyView(EsrPage(tool: self)) }

    var isAdding: Bool { known?.state.isPatched != true }

    var actionText: String { isAdding ? t("Add patch") : t("Remove patch") }

    override func open(_ files: [StorageEntry]) {
        guard isFree(), let file = files.onlyFiles.first else { return }
        image.set(file)
        choose()
    }

    func choose() {
        clearJob()
        known = nil
        guard let file = image.file else { return stopReading() }
        name.set(EsrJobs.copyName(file.name, true))
        readState(file)
    }

    private func readState(_ file: StorageFile) {
        read({ _ in Known(state: try EsrPatch.check(file), canEdit: (try? file.edit().close()) != nil) }) { [self] result in
            switch result {
            case let .success(found):
                known = found
                name.set(EsrJobs.copyName(file.name, isAdding))
                if !found.canEdit { keepsOriginal = true }
            case let .failure(error):
                image.error = describe(error)
            }
        }
    }

    func change() {
        start { [self] in
            guard let file = image.require() else {
                calls += 1
                return
            }
            let isAdding = isAdding
            var wanted: String?
            if keepsOriginal {
                wanted = name.require(".iso")
                if wanted == nil { return }
            }
            let warning = try await inBackgroundThrowing { try EsrJobs.warning(file, isAdding) }
            if let warning, await !AppHost.shared.dialogs.confirm(t("The image has data where the patch goes"), warning, t("Add patch"), isDangerous: true) { return }
            if let wanted {
                guard let target = try await chooseName(wanted) else { return }
                await write(t("Creating {0}", target)) { operation, folder in try EsrJobs.copy(file, isAdding, folder, target, operation) }
            } else if await run(t("Changing {0}", file.name), kind: .short, work: { try EsrJobs.change(file, isAdding, $0) }) != nil {
                readState(file)
            }
        }
    }
}

private struct EsrPage: View {
    @Bindable var tool: EsrTool

    var body: some View {
        let enabled = !tool.isLocked
        ToolPage(tool) {
            AppCard {
                FileInput(
                    t("PS2 disc image"), tool.image, help: t("Only DVD games. ESR cannot start CD games from a burned disc."), enabled: enabled, canClear: true
                ) { _ in tool.choose() }
                    .comesIntoView(on: tool.calls)
                if let known = tool.known { fact(known.state) }
                if tool.isReading { ReadingRow(t("Reading the disc")) }
            }
            SaveCard(tool.actionText, tool.isAdding ? .circleCheck : .undo2, enabled: enabled && !tool.isReading, hasOutput: tool.keepsOriginal) {
                tool.change()
            } content: {
                // A file that the app may only read stays as it is in any case.
                if tool.known?.canEdit != false {
                    SwitchRow(
                        t("Keep the original and change a copy"), isOn: $tool.keepsOriginal,
                        help: t("Off: the file itself is changed. 14 sectors at its start are different then. The patch can be removed again at any time."), enabled: enabled
                    )
                }
                if tool.keepsOriginal { NameInput(tool.name, enabled: enabled) }
            }
        }
    }

    private func fact(_ state: EsrState) -> some View {
        let explanation = tool.isAdding ? t("A burned disc of the image looks like a video DVD, so ESR can start it.") : t("Brings back the original image.")
        let icon: AppIcon = state.isPatched ? .circleCheck : state.isAreaFree ? .info : .triangleExclamationPoint
        let color = state.isPatched ? palette.ok : state.isAreaFree ? palette.accentText : palette.warn
        return FactRow(icon, EsrJobs.label(state), detail: Texts.titled(tool.actionText, explanation), color: color)
    }
}
