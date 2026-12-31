import Foundation

/// What a search looks for.
struct FindOptions: Hashable {
    var folders = true
    var packages = true
    var discImages = true
    var subFolders = true

    /// False when nothing would be found.
    var isAnyChosen: Bool { folders || packages || discImages }
}

/// A backup or package that was found, with the files that belong to it.
final class FoundBackup: CustomStringConvertible {
    private let candidate: BackupCandidate
    let kind: FileKind
    /// Nil when the details cannot be read.
    let info: BackupInfo?
    /// Why the details cannot be read or the entry has to keep its name, or nil.
    let problem: String?

    init(candidate: BackupCandidate, kind: FileKind, info: BackupInfo?, problem: String?) {
        self.candidate = candidate
        self.kind = kind
        self.info = info
        self.problem = problem
    }

    /// The folder of a game, a file, the CUE sheet of a disc, or the part of a split package that has the details.
    var entry: StorageEntry { candidate.entry }

    /// All files of the backup: the parts of a split package, or a CUE sheet with its tracks. Empty for folders.
    var files: [StorageFile] { candidate.files }

    var name: String { entry.name }

    var isFolder: Bool { entry is StorageFolder }

    /// Its place below the folder that was searched, for example "PS1/Game.cue".
    var path: String { candidate.path }

    /// Size of all files, 0 for folders.
    var size: Int { files.reduce(0) { $0 + $1.size } }

    var place: KnownFolder? { candidate.place }

    var stem: String { candidate.stem }

    var sheet: Sheet? { candidate.sheet }

    var companions: [String] { candidate.companions }

    var description: String { path }
}

/// Finds backups and packages below a folder and reads their details.
final class BackupFinder {
    private let titleOf: (ConsoleId, String) -> String?
    private let reader: BackupReader

    /// - Parameter titleOf: Finds the title of a PS1 or PS2 game by its ID. The discs do not have it.
    init(titleOf: @escaping (ConsoleId, String) -> String? = { GameTitles.find($0, $1) }, reader: BackupReader = BackupFormats.shared) {
        self.titleOf = titleOf
        self.reader = reader
    }

    /// All backups of a folder, sorted by their place. Folders without access are left out.
    func find(_ folder: StorageFolder, _ options: FindOptions, _ operation: Operation) throws -> [FoundBackup] {
        try operation.begin(t("Searching"))
        let found = try BackupSearch.read(BackupSearch(reader: reader, options: options).find(folder, operation), operation) { try readDetails($0) }
        return found.sorted { Texts.isBefore($0.path, $1.path) }
    }

    /// Nil for files that have nothing to do with backups.
    private func readDetails(_ candidate: BackupCandidate) throws -> FoundBackup? {
        let entry = candidate.entry
        let kind = candidate.kind == .unknown ? reader.kindOf(entry, candidate.place?.near) : candidate.kind
        if BackupSearch.isOtherFile(entry, kind) { return nil }
        func without(_ problem: String) -> FoundBackup { FoundBackup(candidate: candidate, kind: kind, info: nil, problem: problem) }
        if let problem = candidate.problem { return without(problem) }
        if candidate.game?.isInstalled == true { return without(t("This is an installed game. The PS3 finds it by the name of its folder.")) }
        if kind == .otherIso { return without(t("This is not a disc for a PlayStation console.")) }
        if kind == .unknown { return without(t("The file is damaged or is not a package.")) }
        do {
            return FoundBackup(candidate: candidate, kind: kind, info: try read(candidate, kind), problem: nil)
        } catch {
            if error is CancellationException { throw error }
            // One damaged file must not stop the others.
            return without(describe(error))
        }
    }

    private func read(_ candidate: BackupCandidate, _ kind: FileKind) throws -> BackupInfo {
        if let game = candidate.game { return try game.read() }
        guard let file = candidate.entry as? StorageFile, !BackupSearch.isPackage(kind) else { return try reader.readPackage(candidate.entry, kind, candidate.place?.near) }
        return try use(reader.openDisc(file, candidate.place?.near)) { try BackupInfo.ofDisc($0, titleOf) }
    }
}
