import SwiftUI

/// STAR packages of the PSX package manager.
@MainActor @Observable
final class StarTool: ArchiveTool {
    let source = FolderState()

    init(_ info: ToolInfo) {
        super.init(info, ArchiveKind(
            read: { try StarJobs.read($0) }, folderName: { StarJobs.folderName($0) }, existing: { try StarJobs.existing($0, $1, $2, $3) },
            extract: { file, folder, selection, operation in
                do {
                    return try StarJobs.extract(file, folder, selection, operation)
                } catch let error as UserException {
                    // A package with a damaged file stops there. The files before it are complete, so they stay.
                    if folder.fileCount == 0 { throw error }
                    return JobOutcome(message: error.message, files: [folder], isError: true)
                }
            }
        ))
    }

    override func create() {
        start { [self] in
            guard let folder = source.require() else { return callFields() }
            guard let wanted = name.require(".star"), let target = try await chooseName(wanted) else { return }
            await write(t("Creating {0}", target)) { operation, output in try StarJobs.create(folder, output, target, operation) }
        }
    }

    override var createFields: AnyView { AnyView(StarFields(tool: self)) }
}

private struct StarFields: View {
    let tool: StarTool

    var body: some View {
        let help = t("metadata.xml and install.txt of a package belong directly in this folder.")
        FolderInput(t("Folder with the files"), tool.source, help: help, enabled: !tool.isLocked, canClear: true) {
            if let folder = $0 { tool.name.set(StarJobs.archiveName(folder.name)) }
        }
    }
}
