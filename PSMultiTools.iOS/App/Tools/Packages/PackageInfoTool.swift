import SwiftUI

/// Shows everything that the app can read from a package, a game folder, a PBP file or a PARAM.SFO, and what other tools can do with it.
@MainActor @Observable
final class PackageInfoTool: PackageTool {
    private static let merger = "pkg.merger"

    private(set) var shown: OpenedPackage?
    @ObservationIgnored private(set) lazy var music = Player(hasWave: false) { [weak self] in self?.showMusicError() }
    @ObservationIgnored private let covers = CoverCache(folder: DiskFolder(AppFolders.caches.appendingPathComponent("Covers").path))

    /// Number of the picture on the whole screen.
    var picture: Int?
    /// What the last action in the viewer has done.
    var pictureMessage = ""

    override var page: AnyView { AnyView(PackageInfoPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        launch { [self] in if let folder = files.first as? StorageFolder { try await openFolder(folder) } else { try await choose(files.onlyFiles) } }
    }

    override func onHidden() { music.close() }

    /// A folder with a game, or one with packages.
    private func openFolder(_ folder: StorageFolder) async throws {
        let packages: [StorageFile] = try await inBackgroundThrowing {
            FileInspector.identify(folder) != .otherFolder ? [] : try folder.list().compactMap { $0 as? StorageFile }.filter { [".pkg", ".pbp"].contains(FileNames.ending($0.name)) }
        }
        if packages.isEmpty { await read(folder, nil) } else { try await choose(packages) }
    }

    private func choose(_ files: [StorageFile]) async throws { if let chosen = try await choosePackage(files, shown?.chosen) { await read(chosen.file, chosen) } }

    /// Reads a package. The one before stays visible until then.
    /// - Parameter chosen: Nil for a folder.
    private func read(_ entry: StorageEntry, _ chosen: ChosenPackage?) async {
        guard isFree() else { return }
        let read = await load(t("Reading {0}", entry.name)) { _ in
            let kind = FileInspector.identify(entry)
            let info = try chosen?.read { file, neighbours in try PackageInfo.open(file, FileInspector.identify(file), folder: neighbours) } ?? PackageInfo.open(entry, kind)
            return try info.closeOnError { try PackageContent($0, kind, entry, chosen) }
        }
        guard let read else { return }
        music.close()
        picture = nil
        let old = shown, opened = OpenedPackage(read)
        if let old, opened.sections.contains(old.section) { opened.section = old.section }
        shown = opened
        if let old { closeLater(old) }
        await loadPictures(opened)
    }

    /// Rows that are still visible for a moment may read from the old package.
    private func closeLater(_ old: OpenedPackage) {
        let info = old.info
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { info.close() }
    }

    /// Pictures are an extra. The page works without them.
    private func loadPictures(_ opened: OpenedPackage) async {
        let info = opened.info
        opened.icon = await inBackground { try? info.readIcon() }
        opened.background = await inBackground { try? info.readBackground() }
        if opened.icon == nil, AppHost.shared.settings.current.loadsCovers, let url = info.coverUrl {
            let covers = covers
            opened.icon = await inBackground { try? covers.find([url]) }
        }
    }

    /// Reads the trophies when the user opens them for the first time.
    func loadTrophies(_ opened: OpenedPackage) async {
        if opened.section != .trophies || opened.trophies != nil { return }
        let info = opened.info
        opened.trophies = await inBackground { (try? info.readTrophies()) ?? [] }
    }

    func toggleMusic(_ opened: OpenedPackage) {
        guard let sound = opened.content.music else { return }
        if music.isPlaying { return music.close() }
        let info = opened.info
        music.repeat(true)
        music.open(Playable(key: sound.name, name: sound.name, isVideo: false, samples: { try PcmReader.open(info.openFile(sound), sound.name) }, address: { nil }), plays: true)
        showMusicError()
    }

    private func showMusicError() { if let error = music.error { showError(UserException(error)) } }

    func save(_ opened: OpenedPackage, _ chosen: [PackageFile]) {
        launch { [self] in
            let readable = chosen.filter { !$0.isEncrypted }
            let files = readable.filter { !$0.isFolder }
            if files.isEmpty {
                await AppHost.shared.dialogs.message(t("Files are encrypted"), t("The selected files are encrypted and cannot be saved in a readable form."))
                return
            }
            guard let folder = await folderFor(opened.folderName, files.map(\.name), isAll: false) else { return }
            let left = chosen.count - readable.count, info = opened.info, output = AppHost.shared.output
            let done = await perform(t("Save files")) { operation in
                let target = try packagesFolder(output).folder(folder)
                try info.saveFiles(readable, target, operation)
                let message = files.count == 1 ? t("{0} was saved.", files[0].name.substringAfterLast("/")) : t(files.count, "{0} file was saved.", "{0} files were saved.", files.count)
                let result = files.count == 1 ? try target.at(placeOf(files[0].name)) ?? target : target
                return ToolResult(Texts.sentences(message, left > 0 ? t(left, "{0} encrypted file was left out.", "{0} encrypted files were left out.", left) : nil), files: [result])
            }
            if done != nil { opened.files?.clear() }
        }
    }

    func saveAllPictures(_ opened: OpenedPackage) {
        let pictures = opened.content.pictures, name = opened.folderName, output = AppHost.shared.output
        launch { [self] in
            await perform(t(mark("name of a running job", "Save pictures"))) { operation in
                let target = try packagesFolder(output).folder(name)
                var failed = 0
                for (i, picture) in pictures.enumerated() {
                    try operation.report(i, pictures.count, text: picture.name)
                    let isSaved = try autoreleasepool {
                        guard let data = try picture.read() else { return false }
                        try Self.writePicture(target, picture, data)
                        return true
                    }
                    if !isSaved {
                        failed += 1
                        operation.log(Texts.titled(picture.name, t("Not readable")))
                    }
                }
                let saved = pictures.count - failed
                let message = Texts.sentences(
                    t(saved, "{0} picture was saved.", "{0} pictures were saved.", saved),
                    failed > 0 ? t(failed, "{0} picture could not be read.", "{0} pictures could not be read.", failed) : nil
                )
                return ToolResult(message, state: failed > 0 ? .warning : .good, files: [target])
            }
        }
    }

    /// The name of a picture with the ending of its real format.
    private nonisolated static func nameOf(_ name: String, _ data: [UInt8]) -> String { FileNames.stem(name) + (Pictures.isPng(data) ? ".png" : ".jpg") }

    /// Writes a picture. The same picture needs no second file, and another one with this name stays.
    @discardableResult
    private nonisolated static func writePicture(_ target: StorageFolder, _ picture: PackagePicture, _ data: [UInt8]) throws -> StorageFile {
        let parts = try FileNames.partsInside(nameOf(picture.name, data))
        let folder = try parts.dropLast().reduce(target) { try $0.folder($1) }
        let name = parts[parts.count - 1]
        if let old = try folder.find(name) as? StorageFile, has(old, data) { return old }
        return try folder.write(folder.uniqueName(name), data)
    }

    private nonisolated static func dataOf(_ picture: PackagePicture) throws -> [UInt8] {
        guard let data = try picture.read() else { throw UserException(t("{0} cannot be read.", picture.shortName)) }
        return data
    }

    /// Saves the picture on the screen. The message appears below it, because the picture covers the page.
    func savePicture(_ opened: OpenedPackage, _ picture: PackagePicture) {
        let name = opened.folderName, output = AppHost.shared.output
        launch { [self] in
            do {
                let file = try await inBackgroundThrowing { try Self.writePicture(packagesFolder(output).folder(name), picture, Self.dataOf(picture)) }
                pictureMessage = t("{0} was saved.", file.location)
            } catch {
                pictureMessage = describe(error)
            }
        }
    }

    func sharePicture(_ picture: PackagePicture) {
        launch { [self] in
            do {
                let file = try await inBackgroundThrowing {
                    let data = try Self.dataOf(picture)
                    return try TemporaryFiles.folder.write(FileNames.clean(Self.nameOf(picture.shortName, data)), data)
                }
                FileActions.share([file])
            } catch {
                pictureMessage = describe(error)
            }
        }
    }

    func saveSfo(_ opened: OpenedPackage) {
        guard let sfo = opened.info.sfo else { return }
        launch { [self] in
            await saveSmall(opened.folderName, "PARAM.SFO", sfo.toBytes(), t("Save PARAM.SFO")) { file in [nextStep(sfoEditor, t("Edit"), [file], icon: .pencil)].compactMap { $0 } }
        }
    }

    func saveJson(_ opened: OpenedPackage) {
        guard let json = opened.info.json else { return }
        launch { [self] in await saveSmall(opened.folderName, "param.json", json.utf8Bytes, t("Save param.json")) }
    }

    func calculate(_ opened: OpenedPackage) {
        guard let chosen = opened.chosen else { return }
        let info = opened.info, rows = Atomic<[DetailRow]>([])
        launch { [self] in
            await perform(t("Calculate checksums")) { operation in
                try operation.begin(t("Reading the file"))
                let share = info.canVerify ? 0.5 : 1
                let sums = try use((chosen.problem == nil ? chosen.whole() : chosen.file).open()) { try FileChecksums.of($0, operation.part(0, share)) }
                let isIntact = try info.verify(operation.part(share, 1))
                let own = isIntact.map { DetailRow(label: t("Checksum in the package"), value: $0 ? t("Matches") : t("Does not match")) }
                let texts = [("CRC-32", sums.crc32Text), ("MD5", sums.md5), ("SHA-1", sums.sha1), ("SHA-256", sums.sha256)]
                rows.value = texts.map { DetailRow(label: $0, value: $1) } + [own].compactMap { $0 }
                return switch isIntact {
                case true?: ToolResult(t("The package is intact. Its own checksum matches."))
                case false?: ToolResult(t("The package is damaged or was changed. Its own checksum does not match."), state: .warning)
                case nil: ToolResult(t("The checksums were calculated."))
                }
            }
            if !rows.value.isEmpty { opened.checksums = rows.value }
        }
    }

    /// Other tools that work with the open file. The merger is only useful for a part.
    func otherTools(_ opened: OpenedPackage) -> [ToolInfo] {
        let isSplit = opened.entries.count > 1 || PackageMerger.isPart(opened.entries[0].name)
        return AppHost.shared.tools.accepting(opened.content.kind).filter { $0.id != info.id && ($0.id != Self.merger || isSplit) }
    }

    /// Short words for the usual steps. Two tools with the same word get their full names.
    func labelOf(_ tool: ToolInfo, among tools: [ToolInfo]) -> String {
        let label = shortNameOf(tool)
        return tools.filter { shortNameOf($0) == label }.count == 1 ? label : tool.name
    }

    private func shortNameOf(_ tool: ToolInfo) -> String {
        switch tool.id {
        case sender: t("Send to console")
        case Self.merger: t("Merge")
        case "ps5.pkg.check", "ps5.app-check": t("Check")
        case "ps3.pkg", "vita.pkg", "ps4.pkg", "ps5.pkg.extractor": t("Extract")
        default: tool.name
        }
    }
}

private struct PackageInfoPage: View {
    @Bindable var tool: PackageInfoTool

    var body: some View {
        let pickers = SourcePickers { tool.open($0) } onFolder: { tool.open([$0]) }
        PageFrame(tool.info.name) {
            if let opened = tool.shown {
                OpenedPackagePage(tool: tool, opened: opened, pickers: pickers)
            } else {
                ScrollContent {
                    JobPanel(tool: tool)
                    OpenPackageCard(
                        title: t("Open a package"), text: t("PKG files of PS3, PS4, PS5, PSP and PS Vita, EBOOT.PBP, PARAM.SFO and folders with games."),
                        pickers: pickers, enabled: !tool.isBusy
                    )
                }
            }
        } actions: { if tool.shown != nil { OpenPackageActions(pickers: pickers, enabled: !tool.isBusy) } }
            .pictureViewer(tool.shown?.content.pictures ?? [], index: $tool.picture, message: $tool.pictureMessage) { picture in
                if let opened = tool.shown { tool.savePicture(opened, picture) }
            } onShare: { tool.sharePicture($0) }
    }
}

private struct OpenedPackagePage: View {
    let tool: PackageInfoTool
    let opened: OpenedPackage
    let pickers: SourcePickers

    var body: some View {
        let list = opened.section == .files ? opened.files : nil
        SectionPage(tool, names: opened.sections.map(opened.nameOf), selected: selected, isSearching: list?.search.isEmpty == false, place: list?.place ?? ListPlace()) {
            PackageHead(opened: opened, isPlaying: opened.content.music == nil ? nil : tool.music.isPlaying) { tool.toggleMusic(opened) } onPicture: { tool.picture = opened.backgroundIndex }
            if let missing = opened.chosen?.problem {
                MissingPartNotice(problem: missing, pickers: pickers, enabled: !tool.isBusy)
            } else if let notice = opened.notice {
                WarningNotice(notice)
            }
            OtherTools(tool: tool, opened: opened)
        } pinned: {
            if let list { PackageFileSearch(list: list, enabled: !tool.isBusy) }
        } rows: { InfoRows(tool: tool, opened: opened) }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let list { PackageSelectionBar(list: list, action: t("Save"), icon: .save, enabled: !tool.isBusy) { tool.save(opened, opened.chosenFiles) } }
            }
            .task(id: opened.section) { await tool.loadTrophies(opened) }
            // Another package starts at the top of the page.
            .id(ObjectIdentifier(opened))
    }

    private var selected: Binding<Int> { Binding { opened.sections.firstIndex(of: opened.section) ?? 0 } set: { opened.section = opened.sections[$0] } }
}

/// The next steps with the open package. The most useful one comes first.
private struct OtherTools: View {
    let tool: PackageInfoTool
    let opened: OpenedPackage

    var body: some View {
        let tools = tool.otherTools(opened)
        if !tools.isEmpty {
            FlowRow {
                ForEach(Array(tools.enumerated()), id: \.element.id) { i, other in
                    let label = tool.labelOf(other, among: tools)
                    let open = { AppHost.shared.openTool(other.id, opened.entries) }
                    if i == 0 { PrimaryButton(label, icon: other.icon, action: open) } else { SecondaryButton(label, icon: other.icon, action: open) }
                }
            }
        }
    }
}
