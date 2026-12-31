import UIKit

/// The folder for results: the one of the app in the Files app, or the one that the user has chosen in the settings.
@MainActor @Observable
final class OutputFolder {
    @ObservationIgnored private let settings: SettingsStore
    /// Jobs read the choice on their own thread.
    private nonisolated let chosen = Atomic<String?>(nil)
    /// The folder of a slow drive with its bookmark.
    private var late: (address: String, place: String)?
    /// The bookmark of the folder whose slow drive has not answered yet.
    @ObservationIgnored private var asked: String?

    init(_ settings: SettingsStore) {
        self.settings = settings
        chosen.value = settings.current.outputFolder
    }

    var isUsual: Bool { settings.current.outputFolder == nil }

    /// Name for the user.
    var label: String {
        // The words of the Files app. Some languages inflect the name of the device.
        guard let address = settings.current.outputFolder else { return UIDevice.current.userInterfaceIdiom == .pad ? t("On My iPad/PS Multi Tools") : t("On My iPhone/PS Multi Tools") }
        if let late, late.address == address { return late.place }
        // Pages ask for the name many times, and only the first question may wait.
        if asked != address {
            let found = RememberedFolder.open(address) { [weak self] found in
                self?.asked = nil
                if case let .success(folder) = found { self?.late = (address, folder.location) }
            }
            switch found {
            case let .success(folder): return folder.location
            case let .failure(error): return describe(error)
            case nil: asked = address
            }
        }
        return t("The folder is not available. Connect its drive or choose it again.")
    }

    /// Nil goes back to the folder of the app.
    func choose(_ url: URL?) throws {
        let address = try url.map(Bookmarks.save)
        settings.update { $0.outputFolder = address }
        chosen.value = address
    }

    /// Opens the folder and creates it when it is missing.
    nonisolated func open() throws -> StorageFolder {
        if let address = chosen.value { return try Bookmarks.folder(address) }
        return DiskFolder(AppFolders.documents.path)
    }

    /// The folder when it exists already.
    nonisolated func find() -> StorageFolder? { try? open() }
}

/// A list that some tools can use. It belongs to other developers. Complete releases contain it, in other builds the user adds it once.
enum DataFile: CaseIterable, Identifiable {
    case redump, ps1Titles, ps2Titles

    var id: Self { self }

    var fileName: String {
        switch self {
        case .redump: RedumpTitles.fileName
        case .ps1Titles: "ps1ids.txt"
        case .ps2Titles: "ps2ids.txt"
        }
    }

    var description: String {
        switch self {
        case .redump: t("Names of PS3 discs from the Redump database and their disc keys")
        case .ps1Titles: t("Titles of PS1 games")
        case .ps2Titles: t("Titles of PS2 games")
        }
    }
}

/// The lists that the user has added, else the ones of the release.
@MainActor @Observable
final class DataFiles {
    @ObservationIgnored private let folder = DiskFolder(AppFolders.support.appendingPathComponent("lists").path)
    private var counts: [DataFile: Int] = [:]
    /// The lists with a copy that the user has added.
    private var own: Set<DataFile> = []
    /// False until the lists are read after the start of the app.
    private(set) var isLoaded = false

    /// Number of games in a list, nil when there is none.
    func countOf(_ kind: DataFile) -> Int? { counts[kind] }

    /// True for a list that the user has added. The ones of the release cannot be removed.
    func isOwn(_ kind: DataFile) -> Bool { own.contains(kind) }

    private nonisolated static func findOwn(_ folder: DiskFolder, _ kind: DataFile) -> StorageFile? { (try? folder.find(kind.fileName)) as? StorageFile }

    private nonisolated static func find(_ folder: DiskFolder, _ kind: DataFile) -> StorageFile? {
        if let file = findOwn(folder, kind) { return file }
        let included = AppFiles.url("lists/" + kind.fileName).path
        return FileManager.default.fileExists(atPath: included) ? DiskFile(included) : nil
    }

    func find(_ kind: DataFile) -> StorageFile? { Self.find(folder, kind) }

    /// Reads the lists in the background.
    func load() async {
        for kind in DataFile.allCases { await load(kind) }
        isLoaded = true
    }

    private func load(_ kind: DataFile) async {
        let folder = folder
        let (count, isOwn): (Int?, Bool) = await inBackground {
            do {
                return (try Self.find(folder, kind).map { try Self.read(kind, $0) }, Self.findOwn(folder, kind) != nil)
            } catch {
                AppLog.error("DataFiles", "\(kind.fileName) could not be read", error)
                return (nil, false)
            }
        }
        guard let count else { return }
        counts[kind] = count
        if isOwn { own.insert(kind) }
    }

    /// Checks a list, keeps a copy of it and uses it from now on. Fails with a message when it is another kind of file.
    func add(_ kind: DataFile, _ file: StorageFile) async throws {
        let folder = folder
        counts[kind] = try await inBackgroundThrowing {
            let count = try Self.read(kind, file)
            try folder.write(kind.fileName, file.readAll())
            return count
        }
        own.insert(kind)
    }

    /// Deletes the copy of a list that the user has added. The one of the release takes its place.
    func remove(_ kind: DataFile) async {
        counts[kind] = nil
        own.remove(kind)
        switch kind {
        case .redump: RedumpTitles.current = nil
        case .ps1Titles: GameTitles.ps1 = GameTitles(text: "")
        case .ps2Titles: GameTitles.ps2 = GameTitles(text: "")
        }
        let folder = folder
        await inBackground { quietly { try Self.findOwn(folder, kind)?.delete() } }
        await load(kind)
    }

    private nonisolated static func read(_ kind: DataFile, _ file: StorageFile) throws -> Int {
        switch kind {
        case .redump:
            let titles = try RedumpTitles.read(file)
            RedumpTitles.current = titles
            return titles.size
        case .ps1Titles, .ps2Titles:
            let titles = try GameTitles.read(file)
            if titles.size == 0 { throw UserException(t("{0} is not a list of titles. Each line needs an ID, a semicolon and the title.", file.name)) }
            if kind == .ps1Titles { GameTitles.ps1 = titles } else { GameTitles.ps2 = titles }
            return titles.size
        }
    }
}

/// Runs blocking work away from the main thread and waits for its result.
func inBackground<T>(_ work: @escaping () -> T) async -> T {
    await withCheckedContinuation { next in DispatchQueue.global(qos: .userInitiated).async { next.resume(returning: work()) } }
}

func inBackgroundThrowing<T>(_ work: @escaping () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { next in DispatchQueue.global(qos: .userInitiated).async { next.resume(with: Result { try work() }) } }
}
