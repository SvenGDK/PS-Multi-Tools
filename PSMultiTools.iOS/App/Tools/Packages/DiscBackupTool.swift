import SwiftUI

/// Joins and checks the parts of a PS5 disc.
@MainActor @Observable
final class DiscBackupTool: PackageTool {
    private static let ending = ".pkg"

    /// A backup whose parts are complete.
    struct Opened {
        let list: Ps5DiscList
        let card: PackageCard
        let count: Int
        let size: Int
        let hasChecksums: Bool
        let contentId: String
    }

    /// The folder with the backup, nil when the user has chosen the files themselves.
    private(set) var folder: StorageFolder?
    private(set) var chosen: [StorageFile] = []
    var error: String?

    /// A disc can have more than one app.
    private(set) var lists: [Ps5DiscList] = []
    private(set) var opened: Opened?

    var isJoining = true
    /// Name of the new package.
    private(set) var name = ""

    override var page: AnyView { AnyView(DiscBackupPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard let first = files.first, isFree() else { return }
        folder = first as? StorageFolder
        chosen = folder != nil ? [] : complete(files.onlyFiles, chosen)
        launch { [self] in await search() }
    }

    /// Files that come later complete the ones that are there. A second list belongs to another backup.
    private func complete(_ added: [StorageFile], _ before: [StorageFile]) -> [StorageFile] {
        if added.contains(where: hasListName) && before.contains(where: hasListName) { return added }
        return (added + before.filter { old in !added.contains { $0.name.equalsIgnoreCase(old.name) } }).sortedBy { $0.name.lowercased() }
    }

    private func hasListName(_ file: StorageFile) -> Bool { file.name.equalsIgnoreCase("app.json") }

    private func search() async {
        let place = folder ?? ChosenFiles(chosen)
        error = nil
        opened = nil
        lists = []
        guard let found = await load(t("Reading the folder"), work: { try Ps5DiscBackup.find(place, operation: $0) }) else {
            error = takeError()
            return
        }
        guard let first = found.first else {
            error = folder != nil ? t("There is no app.json with the parts of a package in this folder.") : t("There is no app.json with the parts of a package among these files.")
            return
        }
        lists = found
        await show(first)
    }

    /// The return key ends the input instead of adding a line.
    func setName(_ value: String) {
        if value.contains("\n") {
            Keyboard.close()
            name = ""
        }
        name = value.replacingOccurrences(of: "\n", with: "")
    }

    func choose(_ path: String) { if let list = lists.first(where: { $0.path == path }) { launch { [self] in await show(list) } } }

    /// Opens one of the backups and suggests a name for its package.
    private func show(_ list: Ps5DiscList) async {
        error = nil
        opened = nil
        guard let read = await load(t("Reading {0}", list.path), work: { _ in try Self.read(list) }) else {
            error = takeError()
            return
        }
        opened = read
        name = (read.contentId.nilIfEmpty ?? "disc") + Self.ending
    }

    private nonisolated static func read(_ list: Ps5DiscList) throws -> Opened {
        let backup = try Ps5DiscBackup.open(list)
        var card: PackageCard
        do {
            let file = JoinedFile(name: "app.pkg", size: backup.size, first: backup.parts[0]) { try backup.openPackage() }
            card = try cardOf(file, nil, describeParts(backup.parts.count, backup.size))
        } catch is UserException {
            // A damaged part can hide the details. The check tells more about it.
            card = PackageCard(head: GameHead(title: list.path, ids: "", tags: [], icon: nil))
        }
        return Opened(list: list, card: card, count: backup.parts.count, size: backup.size, hasChecksums: backup.hasChecksums, contentId: try backup.readContentId())
    }

    func start() {
        launch { [self] in
            if folder == nil && chosen.isEmpty {
                error = t("Choose a folder.")
                return
            }
            // The user can have copied parts since the choice of the folder.
            if opened == nil { await search() }
            guard let list = opened?.list else { return }
            if isJoining {
                await join(list)
            } else {
                await perform(t("Checking the parts")) { operation in resultOf(try Ps5DiscBackup.open(list).check(operation), []) }
            }
        }
    }

    private func join(_ list: Ps5DiscList) async {
        let wanted = FileNames.clean(name.trim().nilIfEmpty ?? "disc")
        guard let free = await packageName(wanted.hasSuffixIgnoreCase(Self.ending) ? wanted : wanted + Self.ending) else { return }
        let output = AppHost.shared.output
        await perform(t("Joining the parts")) { operation in
            let backup = try Ps5DiscBackup.open(list)
            let file = try backup.join(packagesFolder(output), free, operation)
            let count = backup.parts.count
            let message = Texts.sentences(
                t(count, "{0} part was joined ({1}).", "{0} parts were joined ({1}).", count, ByteSize.format(backup.size)),
                backup.hasChecksums ? t("All of them are undamaged.") : t("They were not checked, because app.crc is missing.")
            )
            let actions = [nextStep("ps5.pkg.viewer", t("Show package"), [file]), nextStep(sender, t("Send to console"), [file])]
            return ToolResult(message, state: backup.hasChecksums ? .good : .warning, files: [file], actions: actions.compactMap { $0 })
        }
    }
}

private struct DiscBackupPage: View {
    @Bindable var tool: DiscBackupTool

    var body: some View {
        ToolPage(tool) {
            AppCard {
                SourceField(
                    label: t("Folder or drive"), icon: .disc3, name: tool.folder?.name ?? (tool.chosen.isEmpty ? nil : Counts.files(tool.chosen.count)),
                    detail: tool.folder?.location ?? Texts.listOf(tool.chosen.map(\.name)), error: tool.error, help: help,
                    pickers: SourcePickers { tool.open($0) } onFolder: { tool.open([$0]) }, enabled: !tool.isBusy, needsAll: true, isFolderFirst: true
                )
                if tool.lists.count > 1, let list = tool.opened?.list ?? tool.lists.first {
                    ChoiceInput(t("App on the disc"), selected: Binding { list.path } set: { tool.choose($0) }, choices: tool.lists.map(\.path), enabled: !tool.isBusy) {
                        $0.substringBeforeLast("/")
                    }
                }
            }
            if let opened = tool.opened {
                GameCard(opened.card.head) {
                    if !opened.hasChecksums { Hint(Texts.titled(t("Parts"), t("{0}, {1} in total, without checksums (app.crc)", opened.count, ByteSize.format(opened.size)))) }
                }
            }
            CardSection(t("What to do")) {
                ChipChoice(selected: $tool.isJoining, choices: [true, false], enabled: !tool.isBusy, icon: { $0 ? .merge : .shieldCheck }) {
                    $0 ? t("Join into one package") : t("Only check")
                }
                if tool.isJoining {
                    // The names have a content ID with 36 letters, so narrow screens need two lines.
                    if tool.opened != nil { TextInput(t("Save the package as"), text: Binding { tool.name } set: { tool.setName($0) }, enabled: !tool.isBusy, lines: 2) }
                    OutputRow(enabled: !tool.isBusy)
                    Hint(t("The files go into the folder {0}.", packages))
                } else {
                    Hint(t("Reads all parts and compares them with the checksums of the disc. This writes no files."))
                }
                PrimaryButton(tool.isJoining ? t("Join") : t("Check"), icon: tool.isJoining ? .merge : .shieldCheck, enabled: !tool.isBusy, isWide: true) { tool.start() }
            }
        }
    }

    private var help: String {
        if tool.opened != nil { return "" }
        if !tool.chosen.isEmpty { return missingHelp() }
        return t("The drive with the disc, the copy of a complete disc, or the folder with app.json, app_0.pkg and app_sc.pkg. You can also choose all of these files together.")
    }
}
