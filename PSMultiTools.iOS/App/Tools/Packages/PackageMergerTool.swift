import SwiftUI

/// Joins the parts of split PS4 and PS5 packages.
@MainActor @Observable
final class PackageMergerTool: PackageTool {
    /// A split package and what the page knows about its content.
    struct Found: Identifiable {
        let set: PackageSet
        let head: GameHead?

        var id: String { self.set.name }
    }

    /// The folder with the parts, nil when the user has chosen the files themselves.
    private(set) var folder: StorageFolder?
    private(set) var found: [Found] = []
    private(set) var chosen: Set<String> = []
    var error: String?

    var chosenSets: [PackageSet] { found.map(\.set).filter { chosen.contains($0.name) } }

    override var page: AnyView { AnyView(PackageMergerPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard let first = files.first, isFree() else { return }
        launch { [self] in await search(first as? StorageFolder, files.onlyFiles) }
    }

    func choose(_ set: PackageSet, _ isOn: Bool) { if isOn { chosen.insert(set.name) } else { chosen.remove(set.name) } }

    /// Looks for split packages in a folder or in chosen files.
    private func search(_ source: StorageFolder?, _ files: [StorageFile], keepsChoice: Bool = false) async {
        error = nil
        // The user can choose missing parts later. The parts of another package replace the ones before.
        let before = source == nil ? found.flatMap(\.set.parts) : []
        let sets = await load(t("Reading the files")) { operation in
            try (source.map { try PackageMerger.find($0) } ?? PackageMerger.find(ChosenPackage.complete(files, before))).sets.map { set in
                try operation.throwIfCancelled()
                return Found(set: set, head: try Self.readHead(set))
            }
        }
        guard let sets else {
            error = takeError()
            return
        }
        if sets.isEmpty {
            error = source != nil
                ? t("There are no split packages in this folder.")
                : t("These files are not parts of a split package. The names of parts end with _0.pkg, _1.pkg and _sc.pkg.")
            if source == nil { return }
        }
        folder = source
        found = sets
        let usable = Set(sets.filter { $0.set.problem == nil }.map(\.set.name))
        chosen = keepsChoice ? usable.intersection(chosen) : usable
    }

    private nonisolated static func readHead(_ set: PackageSet) throws -> GameHead? {
        do {
            return try cardOf(ChosenPackage(set)).head
        } catch is UserException {
            // Without the last part a package has no readable details.
            return nil
        }
    }

    func start() {
        launch { [self] in
            if found.isEmpty {
                if error == nil { error = t("Choose the parts of a package.") }
                return
            }
            // Downloads can have finished since the choice of the folder.
            if let folder { await search(folder, [], keepsChoice: true) }
            let sets = chosenSets
            if sets.isEmpty {
                if error == nil { error = t("Select at least one package.") }
                return
            }
            var names: [String] = []
            for set in sets {
                guard let name = await packageName(set.outputName) else { return }
                names.append(name)
            }
            await merge(sets, names)
        }
    }

    private func merge(_ sets: [PackageSet], _ names: [String]) async {
        let output = AppHost.shared.output
        await perform(t("Merging packages")) { operation in
            let target = try packagesFolder(output)
            let total = sets.reduce(0) { $0 + $1.size }
            try target.requireSpace(total)
            var done = 0
            var merged: [StorageFile] = []
            for (set, name) in zip(sets, names) {
                operation.log(set.name)
                let part = operation.part(Double(done) / Double(total), Double(done + set.size) / Double(total))
                done += set.size
                merged.append(try PackageMerger.merge(set, NamedOutput(target, name), part))
            }
            let count = sets[0].parts.count
            let message = sets.count > 1
                ? t(sets.count, "{0} package was merged.", "{0} packages were merged.", sets.count)
                : t(count, "{0} part was merged into {1}.", "{0} parts were merged into {1}.", count, merged[0].name)
            let actions = [
                nextStep("pkg.info", t("Show package"), merged),
                merged.count == 1 && FileInspector.identify(merged[0]) == .ps5Package ? nextStep("ps5.pkg.check", t("Check package"), merged) : nil,
                nextStep(sender, t("Send to console"), merged),
            ]
            return ToolResult(message, files: merged, actions: actions.compactMap { $0 })
        }
    }
}

/// Gives a new file another name than the one that ``PackageMerger`` chooses.
private final class NamedOutput: StorageFolder {
    private let folder: StorageFolder
    private let fileName: String

    init(_ folder: StorageFolder, _ fileName: String) {
        self.folder = folder
        self.fileName = fileName
    }

    var name: String { folder.name }

    var modified: Int { folder.modified }

    var location: String { folder.location }

    var identity: String { folder.identity }

    var free: Int? { folder.free }

    func list() throws -> [StorageEntry] { try folder.list() }

    func find(_ name: String) throws -> StorageEntry? { try folder.find(name) }

    func folder(_ name: String) throws -> StorageFolder { try folder.folder(name) }

    func create(_ name: String) throws -> PendingFile { try folder.create(fileName) }

    func rename(_ name: String) throws -> StorageEntry { try folder.rename(name) }

    func delete() throws { try folder.delete() }
}

private struct PackageMergerPage: View {
    let tool: PackageMergerTool

    var body: some View {
        let parts = tool.found.flatMap(\.set.parts)
        let help = t("Games and updates from the store come as name_0.pkg, name_1.pkg and name_sc.pkg. Choose all parts of a package, or their folder. You do not have to rename any file.")
        ToolPage(tool) {
            AppCard {
                SourceField(
                    label: t("Parts"), icon: .combine, name: tool.folder?.name ?? (parts.isEmpty ? nil : Counts.files(parts.count)),
                    detail: tool.folder?.location ?? Texts.listOf(parts.map(\.name)), error: tool.error, help: tool.found.isEmpty ? help : "",
                    pickers: SourcePickers { tool.open($0) } onFolder: { tool.open([$0]) }, enabled: !tool.isBusy, needsAll: true
                )
            }
            if tool.found.count == 1 {
                OneSplitPackage(tool: tool, found: tool.found[0])
            } else if !tool.found.isEmpty {
                CardSection(t("Packages")) { ForEach(tool.found) { SplitPackageRow(tool: tool, found: $0) } }
            }
            AppCard {
                OutputRow(enabled: !tool.isBusy)
                Hint(t("The files go into the folder {0}.", packages))
                // The page says above what is missing.
                PrimaryButton(t("Merge"), icon: .merge, enabled: !tool.isBusy && (tool.found.isEmpty || !tool.chosen.isEmpty), isWide: true) { tool.start() }
            }
            if !tool.chosen.isEmpty, !tool.isBusy, tool.result == nil, let info = AppHost.shared.tools.find(sender) {
                InfoNotice(t("A console does not need the merged package. The PKG sender passes the parts on as one file.")) {
                    SecondaryButton(t("Send to console"), icon: info.icon) { AppHost.shared.openTool(sender, tool.chosenSets.flatMap(\.parts)) }
                }
            }
        }
    }
}

private struct OneSplitPackage: View {
    let tool: PackageMergerTool
    let found: PackageMergerTool.Found

    var body: some View {
        let set = found.set
        GameCard(found.head ?? GameHead(title: set.name, ids: "", tags: [describeParts(set.parts.count, set.size)], icon: nil)) {
            // The field names files already that the user has chosen one by one.
            if tool.folder != nil { Hint(Texts.firstOf(set.parts.map(\.name), most: 4)) }
            SplitPackageProblem(tool: tool, set: set)
        }
    }
}

private struct SplitPackageRow: View {
    let tool: PackageMergerTool
    let found: PackageMergerTool.Found

    var body: some View {
        let set = found.set, size = describeParts(set.parts.count, set.size)
        VStack(alignment: .leading, spacing: 2) {
            CheckRow(
                found.head?.title ?? set.name, isOn: Binding { tool.chosen.contains(set.name) } set: { tool.choose(set, $0) }, text: found.head == nil ? size : Texts.listOf([size, set.name]),
                enabled: !tool.isBusy && set.problem == nil, leading: { PackageIcon(found.head?.icon, .package, size: 44) }
            )
            // In line with the title of the row.
            SplitPackageProblem(tool: tool, set: set).padding(.leading, 104).padding(.trailing, 12)
        }
    }
}

private struct SplitPackageProblem: View {
    let tool: PackageMergerTool
    let set: PackageSet

    var body: some View {
        if let problem = set.problem {
            VStack(alignment: .leading, spacing: 4) {
                ErrorText(problem)
                if tool.folder == nil { Hint(missingHelp()) }
            }
        }
    }
}
