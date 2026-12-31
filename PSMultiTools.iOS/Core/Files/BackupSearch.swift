import Foundation

/// A file or folder that looks like a backup. Its details are not read yet.
struct BackupCandidate {
    /// The folder with the entry. Nil when the chosen folder itself is a backup.
    let place: KnownFolder?
    let entry: StorageEntry
    /// The part of the name that a new name replaces: "Game" of "Game.iso" and of the split package "Game_0.pkg".
    let stem: String
    /// All files of the backup: the parts of a split package, or a CUE sheet with its tracks. Empty for folders.
    let files: [StorageFile]
    var kind = FileKind.unknown
    var game: GameFolder?
    var sheet: Sheet?
    /// Why it cannot be read, or nil.
    var problem: String?
    /// Names of other files with the same name, for example covers.
    var companions: [String] = []

    /// Its place below the folder that was searched.
    var path: String { place?.pathOf(entry.name) ?? entry.name }
}

/// Finds everything below a folder that looks like a backup.
struct BackupSearch {
    private struct Waiting {
        let folder: StorageFolder
        let parent: KnownFolder?
    }

    private struct Seen {
        var found: [BackupCandidate] = []
        var next: [Waiting] = []
    }

    /// Name of a PS2 game that was made for the PS3.
    static let ps2Classic = ".bin.enc"

    private static let readers = 4

    /// Deeper folders do not occur. Links that lead back to a folder above would never end.
    private static let maxDepth = 32

    /// Windows keeps deleted files and its own data in these folders of a USB drive. It hides them, iOS does not.
    private static let windowsFolders: Set<String> = ["$recycle.bin", "system volume information"]

    private static let imageExtensions: Set<String> = [".iso", ".cso", ".zso", ".dax", ".bin", ".img", ".cue"]
    private static let libraryExtensions: Set<String> = [".mdf", ".vcd", ".pbp", ".vpk"]

    /// Files with these extensions can be anything.
    private static let uncertainExtensions: Set<String> = [".bin", ".img", ".mdf"]
    private static let rawKinds: Set<FileKind> = [.rawImage, .ps1Iso, .ps2Iso]
    private static let packageKinds: Set<FileKind> = [.ps3Package, .pspPackage, .vitaPackage, .ps4Package, .ps5Package, .ps5DiscBackup, .pbp, .archive]

    private let reader: BackupReader
    private let options: FindOptions
    private let isLibrary: Bool

    /// - Parameter isLibrary: A library shows more kinds of files than the ones that can be renamed.
    init(reader: BackupReader, options: FindOptions, isLibrary: Bool = false) {
        self.reader = reader
        self.options = options
        self.isLibrary = isLibrary
    }

    /// Looks at all folders of one level at the same time, because the drive has to be asked for every folder on its own.
    func find(_ root: StorageFolder, _ operation: Operation) throws -> [BackupCandidate] {
        var found: [BackupCandidate] = []
        var level = [Waiting(folder: root, parent: nil)]
        var depth = 0
        while !level.isEmpty && depth < Self.maxDepth {
            let isGameOnly = depth > 0 && !options.subFolders
            let seen = try level.mapParallel(operation, threads: Self.readers) { waiting in
                try operation.throwIfCancelled()
                return try look(waiting, isGameOnly)
            }
            found += seen.flatMap(\.found)
            level = seen.flatMap(\.next)
            depth += 1
        }
        return found
    }

    /// Lists a folder. A game is one entry, all other folders are searched for files and more folders.
    private func look(_ waiting: Waiting, _ isGameOnly: Bool) throws -> Seen {
        let folder = waiting.folder
        let content: [StorageEntry]
        let game: BackupCandidate?
        do {
            content = try folder.list()
            game = try gameOf(folder, waiting.parent, content)
        } catch {
            // The chosen folder has to be readable. Others may belong to the system.
            if waiting.parent == nil || error is CancellationException { throw error }
            return Seen()
        }
        // The files of an extracted backup are never renamed one by one.
        if let game { return options.folders ? Seen(found: [game]) : Seen() }
        if isGameOnly { return Seen() }
        // Names of trash, previews and unfinished files begin with a point.
        let visible = content.filter { !$0.name.hasPrefix(".") && !Self.windowsFolders.contains($0.name.lowercased()) }
        let place = KnownFolder(folder: folder, path: waiting.parent?.pathOf(folder.name) ?? "", entries: visible)
        let folders = options.subFolders || options.folders ? visible.compactMap { $0 as? StorageFolder } : []
        return Seen(found: filesOf(place), next: folders.map { Waiting(folder: $0, parent: place) })
    }

    /// The folder as a backup, nil when it is a normal folder.
    private func gameOf(_ folder: StorageFolder, _ parent: KnownFolder?, _ content: [StorageEntry]) throws -> BackupCandidate? {
        func candidate(_ kind: FileKind, _ game: GameFolder? = nil, problem: String? = nil) -> BackupCandidate {
            BackupCandidate(place: parent, entry: folder, stem: folder.name, files: [], kind: kind, game: game, problem: problem)
        }
        if let game = try GameFolder.of(content) { return candidate(game.kind, game) }
        if GameFolder.mayBeDiscCopy(content) && reader.kindOf(folder, nil) == .ps5DiscBackup { return candidate(.ps5DiscBackup) }
        if !isLibrary { return nil }
        if let game = try GameFolder.ofScript(content) { return candidate(game.kind, game) }
        return GameFolder.isIncomplete(content) ? candidate(.otherFolder, problem: t("The file sce_sys/param.json is missing.")) : nil
    }

    /// The backups among the files of a folder.
    private func filesOf(_ place: KnownFolder) -> [BackupCandidate] {
        let files = place.near.files.sortedBy { $0.name.uppercased() }
        let index = RenameFiles.Index(files.map(\.name))
        // Track files belong to their sheet, and only the first file of a split package or image is an entry.
        var taken = Set<String>()
        var found: [BackupCandidate] = []
        if options.discImages {
            for file in files where FileNames.ending(file.name) == ".cue" {
                let candidate = readSheet(file, place)
                found.append(candidate)
                taken.insert(file.name.lowercased())
                for entry in candidate.sheet?.files ?? [] where entry.isInFolder { taken.insert(entry.name.lowercased()) }
            }
        }
        for file in files {
            let isPackage = RenameFiles.isPackage(file.name)
            let isWanted = isPackage ? options.packages : options.discImages && isImage(file.name)
            if !isWanted || taken.contains(file.name.lowercased()) { continue }
            var parts = index.partsOf(file.name).compactMap { place.find($0) as? StorageFile }
            if parts.isEmpty && isPackage { parts = PackageMerger.pairOf(file, files) }
            for part in parts { taken.insert(part.name.lowercased()) }
            // The details of a split PS5 package are in its last part.
            let main = parts.first { $0.name.hasSuffixIgnoreCase("_sc.pkg") } ?? parts.first ?? file
            let stem = (parts.isEmpty ? nil : RenameFiles.stemOfPart(main.name)) ?? FileNames.stem(main.name)
            found.append(BackupCandidate(place: place, entry: main, stem: stem, files: parts.isEmpty ? [file] : parts))
        }
        if isLibrary { return found }
        return found.map { candidate in
            var candidate = candidate
            let name = candidate.entry.name
            if !RenameFiles.isPackage(name) { candidate.companions = index.companionsOf(name, candidate.stem).filter { !taken.contains($0.lowercased()) } }
            return candidate
        }
    }

    private func isImage(_ name: String) -> Bool {
        let ending = FileNames.ending(name)
        if Self.imageExtensions.contains(ending) || name.hasSuffixIgnoreCase(".iso.0") { return true }
        return isLibrary && (Self.libraryExtensions.contains(ending) || name.hasSuffixIgnoreCase(Self.ps2Classic))
    }

    private func readSheet(_ file: StorageFile, _ place: KnownFolder) -> BackupCandidate {
        let stem = FileNames.stem(file.name)
        do {
            let content = try reader.readSheet(file, place.near)
            // A sheet can name files of other folders.
            let entries = content.files.map { SheetEntry(name: $0.file.name, track: $0.track, isInFolder: place.find($0.file.name)?.identity == $0.file.identity) }
            let sheet = Sheet(files: entries, trackCount: content.trackCount, hasData: content.hasData)
            return BackupCandidate(place: place, entry: file, stem: stem, files: [file] + content.files.map(\.file), kind: .cue, sheet: sheet)
        } catch {
            return BackupCandidate(place: place, entry: file, stem: stem, files: [file], kind: .cue, problem: describe(error))
        }
    }

    static func isPackage(_ kind: FileKind) -> Bool { packageKinds.contains(kind) }

    /// True for files that have nothing to do with backups, such as payloads with the extension .bin.
    static func isOtherFile(_ entry: StorageEntry, _ kind: FileKind) -> Bool { !rawKinds.contains(kind) && uncertainExtensions.contains(FileNames.ending(entry.name)) }

    /// Reads the details of all candidates on several threads. The ones without a result are left out.
    static func read<T>(_ candidates: [BackupCandidate], _ operation: Operation, _ block: (BackupCandidate) throws -> T?) throws -> [T] {
        let done = Atomic(0)
        return try candidates.mapParallel(operation, threads: readers) { candidate in
            let result = try block(candidate)
            try operation.report(done.add(1), candidates.count, text: candidate.entry.name)
            return result
        }.compactMap { $0 }
    }
}
