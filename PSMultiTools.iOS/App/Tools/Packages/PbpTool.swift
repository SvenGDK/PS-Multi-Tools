import SwiftUI

/// Splits a PBP file into its eight parts and builds a PBP file from single files.
@MainActor @Observable
final class PbpTool: PackageTool {
    private static let parameters = "PARAM.SFO"
    private static let ending = ".PBP"
    private static let usualName = "game" + ending
    private static let mostSfo = 1 << 20
    private static let spaces = Pattern("\\s+")

    /// What the page knows of an open file.
    struct Content {
        let card: PackageCard
        let parts: [DetailRow]
        /// Name for the folder with the parts.
        let folder: String
    }

    /// A field for one of the parts.
    @MainActor
    struct PartField: Identifiable {
        let name: String
        let state = FileState()

        nonisolated var id: String { name }

        /// A PBP does not work without these parts.
        var isRequired: Bool { ["PARAM.SFO", "DATA.PSP"].contains(name) }
    }

    private(set) var isBuilding = false
    let source = FileState()
    private(set) var content: Content?

    /// In the order of the file.
    let parts = PbpFile.names.map { PartField(name: $0) }

    var name = usualName

    /// The last name that did not come from the user.
    @ObservationIgnored private var suggestion = usualName

    override var page: AnyView { AnyView(PbpPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard let file = files.onlyFiles.first, isFree() else { return }
        isBuilding = false
        source.set(file)
        show(file)
    }

    func choose(_ building: Bool) {
        if building == isBuilding { return }
        isBuilding = building
        // The last result belongs to the other half of the page.
        result = nil
        log.clear()
    }

    func show(_ file: StorageFile?) {
        content = nil
        guard let file else { return }
        launch { [self] in
            content = await load(t("Reading {0}", file.name)) { _ in try Self.read(file) }
            if content == nil { source.error = takeError() }
        }
    }

    private nonisolated static func read(_ file: StorageFile) throws -> Content {
        try use(PbpFile.open(file)) { pbp in
            let card = try cardOf(file, nil, ByteSize.format(file.size), more: [try pbp.content().label])
            let stem = FileNames.stem(file.name)
            // Every game has a file with this name, so it says nothing about the content.
            let folder = stem.equalsIgnoreCase("EBOOT") ? try card.head.title.nilIfEmpty ?? pbp.discId() : stem
            let parts = pbp.sections.filter { !$0.isEmpty }.map { DetailRow(label: $0.name, value: ByteSize.format($0.size)) }
            return Content(card: card, parts: parts, folder: FileNames.clean(folder, fallback: "EBOOT"))
        }
    }

    func extract() {
        launch { [self] in
            guard let file = source.require() else { return }
            let name = content?.folder ?? FileNames.stem(file.name), output = AppHost.shared.output
            await perform(t("Unpack a PBP")) { operation in
                try use(PbpFile.open(file)) { pbp in
                    let packages = try packagesFolder(output)
                    let folder = try packages.folder(packages.uniqueName(name, isFolder: true))
                    let written = try pbp.extract(folder, operation)
                    return ToolResult(t(written.count, "{0} part was written: {1}.", "{0} parts were written: {1}.", written.count, Texts.listOf(written.map(\.name))), files: [folder])
                }
            }
        }
    }

    /// Takes the parts out of a folder by their names.
    func fill(_ folder: StorageFolder) {
        launch { [self] in
            let files = try await inBackgroundThrowing { try folder.list().compactMap { $0 as? StorageFile } }
            for part in parts { if let file = files.first(where: { $0.name.equalsIgnoreCase(part.name) }) { part.state.set(file) } }
            if parts.allSatisfy({ $0.state.file == nil }) { result = ToolResult(t("There is no file with the name of a part in this folder."), state: .bad) }
            await suggest()
        }
    }

    /// Runs after the choice of a part.
    func onChange(_ part: PartField) { if part.name == Self.parameters { launch { [self] in await suggest() } } }

    private func suggest() async {
        var title = ""
        if let file = parts.first(where: { $0.name == Self.parameters })?.state.file, file.size <= Self.mostSfo {
            title = await inBackground { (try? file.readAll()).flatMap { SfoFile.tryParse($0) }?.text("TITLE") } ?? ""
        }
        let better = title.isBlank ? Self.usualName : FileNames.clean(Self.spaces.replace(title, with: " ").trim()) + Self.ending
        if name.isBlank || name == suggestion { name = better }
        suggestion = better
    }

    /// Why a file cannot be this part, nil when everything is right.
    private nonisolated static func problemOf(_ name: String, _ file: StorageFile?) -> String? {
        do { return try file.flatMap { try PbpFile.checkPart(name, $0) } } catch { return describe(error) }
    }

    func build() {
        launch { [self] in
            parts.forEach { $0.state.error = nil }
            // All missing parts get their message at once.
            if parts.filter(\.isRequired).filter({ $0.state.require() == nil }).count > 0 { return }
            let files = parts.map { ($0.name, $0.state.file) }
            let problems = await inBackground { files.map(Self.problemOf) }
            for (part, problem) in zip(parts, problems) { if let problem { part.state.error = problem } }
            if problems.contains(where: { $0 != nil }) { return }
            let clean = FileNames.clean(name.trim().nilIfEmpty ?? suggestion)
            let wanted = clean.hasSuffixIgnoreCase(Self.ending) ? clean : clean + Self.ending
            let output = AppHost.shared.output
            await perform(t("Build a PBP")) { operation in
                let folder = try packagesFolder(output)
                let file = try PbpFile.pack(files.map(\.1), folder, folder.uniqueName(wanted), operation)
                let show = nextStep("pkg.info", t("Show package"), [file])
                return ToolResult(t("{0} was built ({1}).", file.name, ByteSize.format(file.size)), files: [file], actions: [show].compactMap { $0 })
            }
        }
    }
}

private struct PbpPage: View {
    let tool: PbpTool

    var body: some View {
        ToolPage(tool) {
            ChipChoice(selected: Binding { tool.isBuilding } set: { tool.choose($0) }, choices: [false, true], enabled: !tool.isBusy, icon: { $0 ? .packagePlus : .packageOpen }) {
                $0 ? t("Build a PBP") : t("Unpack a PBP")
            }
            if tool.isBuilding { PbpBuildCards(tool: tool) } else { PbpExtractCards(tool: tool) }
        }
    }
}

private struct PbpExtractCards: View {
    let tool: PbpTool

    var body: some View {
        AppCard { FileInput(t("PBP file"), tool.source, enabled: !tool.isBusy) { tool.show($0) } }
        if let content = tool.content {
            GameCard(content.card.head) {
                RowDivider()
                VStack(spacing: 6) {
                    ForEach(content.parts, id: \.label) { part in
                        HStack(spacing: 12) {
                            Text(part.label).font(.subheadline).foregroundStyle(palette.fg).frame(maxWidth: .infinity, alignment: .leading)
                            Hint(part.value)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: 360)
            }
            if let warning = content.card.warning { WarningNotice(warning) }
        }
        AppCard {
            OutputRow(enabled: !tool.isBusy)
            Hint(t("The files go into the folder {0}.", packages))
            PrimaryButton(t("Unpack"), icon: .packageOpen, enabled: !tool.isBusy, isWide: true) { tool.extract() }
        }
    }
}

private struct PbpBuildCards: View {
    @Bindable var tool: PbpTool

    var body: some View {
        CardSection(t(mark("parts of a PBP file such as PARAM.SFO and ICON0.PNG", "Parts")), help: t("Choose the files one by one, or a folder that has them with the names of the parts.")) {
            SecondaryButton(t("Choose folder"), icon: .folderOpen, enabled: !tool.isBusy) { Task { if let folder = await AppHost.shared.pickers.folder() { tool.fill(folder) } } }
            ForEach(tool.parts.filter(\.isRequired)) { input($0) }
        }
        let optional = tool.parts.filter { !$0.isRequired }
        let chosen = optional.filter { $0.state.file != nil }
        ExpandCard(t("Optional parts"), summary: Texts.listOf((chosen.isEmpty ? optional : chosen).map(\.name))) { ForEach(optional) { input($0) } }
        // The closed card hides the fields.
        ForEach(chosen.filter { $0.state.error != nil }) { ErrorText(Texts.titled($0.name, $0.state.error ?? "")) }
        AppCard {
            TextInput(t("Save the PBP as"), text: $tool.name, enabled: !tool.isBusy)
            OutputRow(enabled: !tool.isBusy)
            Hint(t("The files go into the folder {0}.", packages))
            PrimaryButton(t("Build"), icon: .packagePlus, enabled: !tool.isBusy, isWide: true) { tool.build() }
        }
    }

    private func input(_ part: PbpTool.PartField) -> some View { FileInput(part.name, part.state, enabled: !tool.isBusy, canClear: true) { _ in tool.onChange(part) } }
}
