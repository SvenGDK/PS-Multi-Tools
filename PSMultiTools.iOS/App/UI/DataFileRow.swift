import SwiftUI

/// A list of titles that the user can add to the app or remove again. One of the release can only be replaced by a newer one.
struct DataFileRow: View {
    let kind: DataFile

    var body: some View {
        let lists = AppHost.shared.dataFiles
        let count = lists.countOf(kind)
        CardRow(
            kind.fileName,
            Texts.listOf([kind.description, count.map { t($0, "{0} game", "{0} games", $0) }]),
            count == nil ? .filePlus : .fileText,
            trailing: lists.isOwn(kind) ? .trash : count == nil ? .plus : .folderOpen,
            inset: 0
        ) { Task { if lists.isOwn(kind) { await remove() } else { await add() } } }
    }

    private func add() async {
        guard let file = await AppHost.shared.pickers.file() else { return }
        do { try await AppHost.shared.dataFiles.add(kind, file) } catch { await AppHost.shared.dialogs.message(kind.fileName, describe(error)) }
    }

    private func remove() async {
        if await AppHost.shared.dialogs.confirm(t("Remove {0}?", kind.fileName), t("The app deletes its copy. Your own file stays."), t("Remove"), isDangerous: true) { await AppHost.shared.dataFiles.remove(kind) }
    }
}

/// All lists, for the settings.
struct DataFilesCard: View {
    var body: some View {
        CardSection(t("Lists of titles"), help: t("Some tools show more when they have these files. They belong to other developers.")) { VStack(spacing: 0) { ForEach(DataFile.allCases) { DataFileRow(kind: $0) } } }
    }
}
