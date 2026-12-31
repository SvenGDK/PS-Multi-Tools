import SwiftUI

/// PAK archives of PS2 utility discs and PSX update discs.
@MainActor @Observable
final class PakTool: ArchiveTool {
    private static let manifests = [".txt", ".lst", ".csv"]

    let manifest = FileState()
    let source = FolderState()

    init(_ info: ToolInfo) {
        super.init(info, ArchiveKind(
            read: { try PakJobs.read($0) }, folderName: { PakJobs.folderName($0) }, existing: { try PakJobs.existing($0, $1, $2, $3) },
            extract: { try PakJobs.extract($0, $1, $2, $3) }
        ))
    }

    override func open(_ files: [StorageEntry]) {
        guard let list = files.onlyFiles.first(where: { Self.manifests.contains(FileNames.ending($0.name)) }) else { return super.open(files) }
        if !isFree() { return }
        show(isCreating: true)
        manifest.set(list)
        name.set(PakJobs.archiveName(list.name))
    }

    func saveManifest() {
        start { [self] in
            guard let file = archive.file, let target = try await chooseName(PakJobs.manifestName(file.name)) else { return }
            await write(t("Saving {0}", target), kind: .short) { _, folder in try PakJobs.saveManifest(file, folder, target) }
        }
    }

    override func create() {
        start { [self] in
            // Both fields show what is missing.
            let list = manifest.require(), folder = source.require()
            guard let list, let folder else { return callFields() }
            guard let wanted = name.require(".pak"), let target = try await chooseName(wanted) else { return }
            await write(t("Creating {0}", target)) { operation, output in try PakJobs.create(list, folder, output, target, operation) }
        }
    }

    override var archiveActions: AnyView? {
        AnyView(VStack(alignment: .leading, spacing: 6) {
            SecondaryButton(t("Save manifest"), icon: .scrollText, enabled: !isLocked) { self.saveManifest() }
            Hint(t("Saves the list of files that is needed to create the archive again"))
        })
    }

    override var createFields: AnyView { AnyView(PakFields(tool: self)) }
}

private struct PakFields: View {
    let tool: PakTool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FileInput(
                t("Manifest"), tool.manifest,
                help: t("Text file with one line per file: path, semicolon and four letters, for example \"IMG/LOGO.GF;DATA\". \"Save manifest\" writes such a file for an existing archive."),
                enabled: !tool.isLocked, canClear: true
            ) { if let file = $0 { tool.name.set(PakJobs.archiveName(file.name)) } }
            FolderInput(t("Folder with the files"), tool.source, help: t("The paths in the manifest start here."), enabled: !tool.isLocked, canClear: true)
        }
    }
}
