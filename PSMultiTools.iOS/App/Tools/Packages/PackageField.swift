import SwiftUI

/// Files that the user has chosen together. iOS does not tell their folder, so they are all that the app knows of it.
final class ChosenFiles: StorageFolder {
    private let files: [StorageFile]

    init(_ files: [StorageFile]) { self.files = files }

    var name: String { "" }

    var modified: Int { 0 }

    var location: String { "" }

    var identity: String { files.map(\.identity).joined(separator: "\n") }

    var free: Int? { nil }

    func list() -> [StorageEntry] { files }

    func folder(_ name: String) throws -> StorageFolder { throw AccessException(name) }

    func create(_ name: String) throws -> PendingFile { throw AccessException(name) }

    func rename(_ name: String) throws -> StorageEntry { throw AccessException(name) }

    func delete() throws { throw AccessException() }
}

/// All parts of a split package as one file for reading, without a copy.
final class JoinedFile: StorageFile {
    let name: String
    let size: Int
    /// The part whose place stands for all.
    private let first: StorageFile
    private let join: () throws -> RandomSource

    /// - Parameter join: Opens the parts as one.
    init(name: String, size: Int, first: StorageFile, join: @escaping () throws -> RandomSource) {
        self.name = name
        self.size = size
        self.first = first
        self.join = join
    }

    var modified: Int { first.modified }

    var location: String { first.location }

    var identity: String { first.identity + "\n" + name }

    var isLocked: Bool { true }

    func open() throws -> RandomSource { try join() }

    func edit() throws -> RandomTarget { throw AccessException(name) }

    func replace(_ data: [UInt8]) throws { throw AccessException(name) }

    func rename(_ name: String) throws -> StorageEntry { throw AccessException(name) }

    func delete() throws { throw AccessException(name) }
}

/// A package that the user has chosen.
final class ChosenPackage: @unchecked Sendable {
    /// The chosen file. For a split package this is the first part, or the last one when the first is missing.
    let file: StorageFile
    /// All chosen parts of a split package in their order, else only ``file``.
    let parts: [StorageFile]
    private let set: PackageSet?
    let size: Int

    private init(_ file: StorageFile, _ parts: [StorageFile], _ set: PackageSet?) {
        self.file = file
        self.parts = parts
        self.set = set
        size = parts.reduce(0) { $0 + $1.size }
    }

    convenience init(_ set: PackageSet) {
        // The parts in the middle have no header. The last one has the details. The first of only two parts has no number in its name.
        let first = set.parts[0]
        let hasHeader = first.name.hasSuffixIgnoreCase("_0.pkg") || !PackageMerger.isPart(first.name)
        self.init(hasHeader ? first : set.parts[set.parts.count - 1], set.parts, set)
    }

    /// True for a part without its neighbours.
    var isLonelyPart: Bool { parts.count == 1 && PackageMerger.isPart(file.name) }

    /// Names the missing part. Nil for a complete package.
    var problem: String? { parts.count > 1 ? set?.problem : nil }

    /// What another tool gets to open the same package.
    var entries: [StorageEntry] { [file] + parts.filter { $0 !== file } }

    /// The complete package, also when it has several parts. Fails with the name of a missing part.
    func whole() throws -> StorageFile {
        guard parts.count > 1, let set else { return file }
        if let problem = set.problem { throw UserException(problem) }
        return JoinedFile(name: set.name + ".pkg", size: set.size, first: set.parts[0]) { try set.open() }
    }

    /// Reads the complete package, or what there is when parts are missing: the part with the details and the files next to it. Runs on a worker thread.
    func read<T>(_ block: (StorageFile, StorageFolder?) throws -> T) throws -> T {
        guard let missing = problem else { return try block(whole(), nil) }
        do {
            return try block(file, ChosenFiles(parts))
        } catch let error as UserException {
            throw UserException(missing, cause: error)
        }
    }

    /// Finds the packages in a list of files. The parts of a split package belong together. Runs on a worker thread.
    static func find(_ files: [StorageFile]) throws -> [ChosenPackage] {
        let sets = try PackageMerger.find(files).sets
        let others = files.filter { file in !sets.contains { $0.has(file) } }
        return (sets.map { ChosenPackage($0) } + others.map { ChosenPackage($0, [$0], nil) }).sortedBy { $0.file.name.lowercased() }
    }

    /// Adds the parts of the last choice when the new files belong to the same packages. So the user can choose missing parts later. Runs on a worker thread.
    static func complete(_ files: [StorageFile], _ before: [StorageFile]) throws -> [StorageFile] {
        let old = before.filter { part in !files.contains { $0.name.equalsIgnoreCase(part.name) } }
        if old.isEmpty { return files }
        let sets = try PackageMerger.find(files + old).sets.filter { set in files.contains { set.has($0) } }
        return files + old.filter { part in sets.contains { $0.has(part) } }
    }
}

private extension PackageSet {
    func has(_ file: StorageFile) -> Bool { parts.contains { $0 === file } }
}

/// The package that a tool works with.
@MainActor @Observable
final class PackageState {
    private(set) var value: ChosenPackage?
    var error: String?

    func set(_ value: ChosenPackage?) {
        self.value = value
        error = nil
    }

    /// The package, or nil with an error at the field when there is none.
    func require() -> ChosenPackage? {
        if value == nil { error = t("Choose a file.") }
        return value
    }

    /// Takes over chosen files. False when there is nothing new.
    func choose(_ files: [StorageFile]) async throws -> Bool {
        guard let chosen = try await choosePackage(files, value) else { return false }
        set(chosen)
        return true
    }
}

/// The package in a list of files. Asks the user when there are several.
/// - Parameter before: The open package. The user can choose its missing parts later.
@MainActor
func choosePackage(_ files: [StorageFile], _ before: ChosenPackage?) async throws -> ChosenPackage? {
    let packages = try await inBackgroundThrowing { try ChosenPackage.find(ChosenPackage.complete(files, before?.parts ?? [])) }
    if packages.count < 2 { return packages.first }
    return await AppHost.shared.dialogs.choose(t("Open a package"), packages.map { DialogChoice(value: $0, title: $0.file.name, text: describeParts($0)) })
}

/// The packages in a folder. An empty folder is an error for the user.
func packagesIn(_ folder: StorageFolder) async throws -> [StorageFile] {
    try await inBackgroundThrowing {
        let found = try folder.list().compactMap { $0 as? StorageFile }.filter { $0.name.hasSuffixIgnoreCase(".pkg") }
        if found.isEmpty { throw UserException(t("No backups or packages were found in this folder.")) }
        return found
    }
}

/// "3 parts, 1.2 GB" for a split package, else the size.
func describeParts(_ chosen: ChosenPackage) -> String { describeParts(chosen.parts.count, chosen.size) }

func describeParts(_ count: Int, _ size: Int) -> String { Texts.listOf([count > 1 ? t(count, "{0} part", "{0} parts", count) : nil, ByteSize.format(size)]) }

/// Opens the page of iOS for several files or for a folder.
@MainActor
struct SourcePickers {
    let onFiles: ([StorageFile]) -> Void
    let onFolder: (StorageFolder) -> Void

    func openFiles() {
        Task {
            let files = await AppHost.shared.pickers.files()
            if !files.isEmpty { onFiles(files) }
        }
    }

    func openFolder() { Task { if let folder = await AppHost.shared.pickers.folder() { onFolder(folder) } } }
}

/// Shows chosen files or a folder. A tap on the field opens the usual way to choose them, the button at its end the other one.
struct SourceField: View {
    let label: String
    let icon: AppIcon
    /// What the user has chosen, nil while there is nothing.
    let name: String?
    var detail = ""
    var error: String?
    var help = ""
    let pickers: SourcePickers
    var enabled = true
    /// True when one file is never enough.
    var needsAll = false
    var isFolderFirst = false

    var body: some View {
        let chooseFile = needsAll ? t("Choose files") : t("Choose file")
        let chooseFolder = t("Choose folder")
        VStack(alignment: .leading, spacing: 6) {
            FieldFrame(label: label, error: error) {
                HStack(spacing: 4) {
                    Button { if isFolderFirst { pickers.openFolder() } else { pickers.openFiles() } } label: {
                        HStack(spacing: 12) {
                            IconView(icon, size: 22).foregroundStyle(name == nil ? palette.fgMuted : palette.accentText)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(name.map(Texts.inOrder) ?? (isFolderFirst ? chooseFolder : chooseFile))
                                    .font(.body)
                                    .foregroundStyle(name == nil ? palette.fgMuted : palette.fg)
                                    .lineLimit(2)
                                if !detail.isEmpty { Hint(detail, maxLines: 2) }
                            }
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 10)
                        .frame(minHeight: 60)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                    .accessibilityValue(name ?? "")
                    .accessibilityHint(isFolderFirst ? chooseFolder : chooseFile)
                    if isFolderFirst { IconAction(.files, chooseFile) { pickers.openFiles() } } else { IconAction(.folderOpen, chooseFolder) { pickers.openFolder() } }
                }
                .padding(.trailing, -8)
            }
            .disabled(!enabled)
            if !help.isEmpty { Hint(help) }
        }
    }
}

/// Shows the chosen package. The user can choose the parts of a split package together, one after another or with their folder.
struct PackageField: View {
    private let state: PackageState
    private let label: String
    private let enabled: Bool
    private let help: String?
    private let onFiles: ([StorageFile]) -> Void

    /// - Parameters:
    ///   - help: A sentence for a field without a package, and for a single part. Nil for the usual one about split packages.
    ///   - onFiles: Gets the chosen files, or the packages of a chosen folder.
    init(_ state: PackageState, _ label: String, enabled: Bool = true, help: String? = nil, onFiles: @escaping ([StorageFile]) -> Void) {
        self.state = state
        self.label = label
        self.enabled = enabled
        self.help = help
        self.onFiles = onFiles
    }

    var body: some View {
        let chosen = state.value
        SourceField(
            label: label, icon: .package, name: chosen?.file.name, detail: chosen.map { Texts.listOf([describeParts($0), $0.file.location.substringBeforeLast("/", "")]) } ?? "",
            error: state.error ?? chosen?.problem, help: chosen == nil || chosen!.isLonelyPart ? help ?? splitHelp() : chosen!.problem != nil ? missingHelp() : "",
            pickers: SourcePickers(onFiles: onFiles, onFolder: open), enabled: enabled
        )
    }

    private func open(_ folder: StorageFolder) {
        Task { do { onFiles(try await packagesIn(folder)) } catch { state.error = describe(error) } }
    }
}

/// What a page about one package shows before it is open.
struct OpenPackageCard: View {
    let title: String
    let text: String
    let pickers: SourcePickers
    let enabled: Bool

    var body: some View {
        AppCard(padding: 0) {
            EmptyState(.packageSearch, title, text) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { buttons }
                    VStack(spacing: 8) { buttons }
                }
                .padding(.top, 6)
                Text(splitHelp()).font(.footnote).foregroundStyle(palette.fgMuted)
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        PrimaryButton(t("Open file"), icon: .file, enabled: enabled) { pickers.openFiles() }
        SecondaryButton(t("Open folder"), icon: .folderOpen, enabled: enabled) { pickers.openFolder() }
    }
}

/// The buttons beside the title that open another package.
struct OpenPackageActions: View {
    let pickers: SourcePickers
    let enabled: Bool

    var body: some View {
        BarAction(.file, t("Open file")) { pickers.openFiles() }.disabled(!enabled)
        BarAction(.folderOpen, t("Open folder")) { pickers.openFolder() }.disabled(!enabled)
    }
}

private func splitHelp() -> String { t("A split package has several files. Choose all of them, or their folder.") }

func missingHelp() -> String { t("Choose the missing files as well. The app keeps the other parts.") }

/// Names the missing part of an open package and lets the user add it.
struct MissingPartNotice: View {
    let problem: String
    let pickers: SourcePickers
    let enabled: Bool

    var body: some View {
        WarningNotice(problem) {
            Hint(missingHelp())
            SecondaryButton(t("Choose files"), icon: .files, enabled: enabled) { pickers.openFiles() }
        }
    }
}
