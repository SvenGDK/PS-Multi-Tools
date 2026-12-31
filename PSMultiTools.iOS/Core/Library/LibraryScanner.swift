import Foundation

/// A file or folder that looks like a backup but cannot be read.
struct SkippedBackup {
    let entry: StorageEntry
    let path: String
    let reason: String
}

/// Finds the backups of all consoles below a folder: extracted games, packages, disc images, PBP and VPK files.
final class LibraryScanner: @unchecked Sendable {
    private static let readers = 4
    private static let maxDepth = 64
    private static let smallestDisc = 300_000

    /// Highest firmware of the PS5 for which homebrew support is known: 10.01.
    private static let highestFirmware = 1001

    /// "PPSA01234-patch0" is the folder of an update.
    private static let patchFolder = Pattern("-patch[0-9]", ignoreCase: true)
    private static let dataCategories: Set<String> = ["GD", "SD", "MS"]
    private static let iconFiles = ["PS3_GAME/ICON0.PNG", "PS3_GAME/PKGDIR/ICON0.PNG", "PSP_GAME/ICON0.PNG"] + BackupInfo.umdFolders.map { $0 + "/ICON0.PNG" }
    private static let rawKinds: Set<FileKind> = [.rawImage, .popsImage, .cue]
    private static let classicKinds: Set<FileKind> = rawKinds.union([.ps1Iso, .ps2Iso])
    private static let signedKinds: Set<FileKind> = [.ps3Iso, .pspIso]

    private let foundIds: FoundIds?
    private let titleOf: (ConsoleId, String) -> String?
    private let reader: BackupReader
    private let smallestDisc: Int

    /// - Parameters:
    ///   - foundIds: Remembers IDs that ``searchId(_:_:)`` has found.
    ///   - titleOf: Finds the title of a PS1 or PS2 game by its ID. The discs do not have it.
    init(
        foundIds: FoundIds? = nil, titleOf: @escaping (ConsoleId, String) -> String? = { GameTitles.find($0, $1) }, reader: BackupReader = BackupFormats.shared,
        smallestDisc: Int = LibraryScanner.smallestDisc
    ) {
        self.foundIds = foundIds
        self.titleOf = titleOf
        self.reader = reader
        self.smallestDisc = smallestDisc
    }

    /// Searches a folder and everything below it. Both blocks are called from several threads as soon as something is found.
    /// - Parameter consoles: Backups of other consoles are left out.
    func scan(_ folder: StorageFolder, _ consoles: Set<ConsoleId>, _ operation: Operation, _ onFound: (LibraryEntry) -> Void, _ onSkipped: (SkippedBackup) -> Void) throws {
        try operation.begin(t("Searching for backups"))
        let candidates = try BackupSearch(reader: reader, options: FindOptions(), isLibrary: true).find(folder, operation)
        _ = try BackupSearch.read(candidates, operation) { candidate -> Void? in
            do {
                if let entry = try read(candidate, consoles, operation), consoles.contains(entry.console) { onFound(entry) }
            } catch {
                if error is CancellationException { throw error }
                onSkipped(SkippedBackup(entry: candidate.entry, path: candidate.path, reason: describe(error)))
            }
            return nil
        }
    }

    /// The entry with the size of its folder. Folders can have thousands of files, so this takes a while.
    func measure(_ entry: LibraryEntry, _ operation: Operation) throws -> LibraryEntry {
        guard let root = entry.entry as? StorageFolder else { return entry }
        var level = [root]
        var size = 0
        var depth = 0
        while !level.isEmpty && depth < Self.maxDepth {
            let parts = try level.mapParallel(operation, threads: Self.readers) { folder in
                try operation.throwIfCancelled()
                var size = 0
                var folders: [StorageFolder] = []
                // A folder without access has no size.
                for entry in (try? folder.list()) ?? [] {
                    if let next = entry as? StorageFolder { folders.append(next) }
                    guard let file = entry as? StorageFile else { continue }
                    try operation.throwIfCancelled()
                    size += file.size
                }
                return (size: size, folders: folders)
            }
            size += parts.reduce(0) { $0 + $1.size }
            level = parts.flatMap(\.folders)
            depth += 1
        }
        return entry.with(size)
    }

    /// Searches the complete image of a PS1 or PS2 disc for its title ID, which takes up to some minutes. Returns the entry with all that depends on the ID.
    func searchId(_ entry: LibraryEntry, _ operation: Operation) throws -> LibraryEntry {
        try operation.begin(t("Searching"))
        guard let image = Self.imageOf(entry.candidate), let id = try reader.findDiscId(image, entry.candidate.place?.near, true, operation) else {
            throw UserException(t("The image contains no title ID."))
        }
        try foundIds?.add(image, id)
        return ofClassic(entry.candidate, entry.kind, consoleOf(id, entry.console), id, entry.note)
    }

    /// The picture in the backup as PNG, JPG or DDS, nil when it has none.
    func readIcon(_ entry: LibraryEntry) throws -> [UInt8]? {
        let candidate = entry.candidate
        if let game = candidate.game { return try game.readIcon() }
        if BackupSearch.isPackage(entry.kind) { return try reader.readIcon(candidate.entry, entry.kind, candidate.place?.near) }
        guard entry.console == .ps3 || entry.console == .psp, let file = candidate.entry as? StorageFile else { return nil }
        return try use(reader.openDisc(file, candidate.place?.near)) { disc in
            for name in Self.iconFiles { if let icon = try disc.readFile(name, GameFolder.maxPicture) { return icon } }
            return nil
        }
    }

    /// Nil for backups of other consoles and for files that are no backups.
    private func read(_ candidate: BackupCandidate, _ consoles: Set<ConsoleId>, _ operation: Operation) throws -> LibraryEntry? {
        let entry = candidate.entry
        if entry.name.hasSuffixIgnoreCase(BackupSearch.ps2Classic) { return ofPs2Classic(candidate) }
        let kind = candidate.kind != .unknown ? candidate.kind : FileNames.ending(entry.name) == ".vpk" ? .archive : reader.kindOf(entry, candidate.place?.near)
        if BackupSearch.isOtherFile(entry, kind) { return nil }
        if let console = Self.consoleOf(kind), !consoles.contains(console) { return nil }
        if let problem = candidate.problem { throw UserException(problem) }
        if let game = candidate.game { return try ofFolder(candidate, kind, game) }
        if BackupSearch.isPackage(kind) { return try ofPackage(candidate, kind) }
        guard let file = entry as? StorageFile, kind != .unknown else { throw UserException(t("The file is damaged or is not a package.")) }
        if kind == .otherIso { throw UserException(t("This is not a disc for a PlayStation console.")) }
        // An audio CD is no backup of a game.
        if let sheet = candidate.sheet { if !sheet.hasData { return nil } } else if BackupNames.isLaterTrack(entry.name) { return nil }
        // Smaller files are programs or parts of other tools.
        if Self.classicKinds.contains(kind) && candidate.files.reduce(0, { $0 + $1.size }) < smallestDisc { return nil }
        return try ofDisc(candidate, file, kind, consoles, operation)
    }

    private func ofFolder(_ candidate: BackupCandidate, _ kind: FileKind, _ game: GameFolder) throws -> LibraryEntry? {
        var info = try game.read()
        // Game data belongs to another game, and save data cannot be started.
        if game.isInstalled && Self.dataCategories.contains(info.category) { return nil }
        if info.console == .ps5 && Self.patchFolder.isIn(candidate.entry.name) {
            info.group = BackupGroups.updates
            info.type = "Update"
        }
        let isGame = info.group == BackupGroups.games
        let missing = info.console == .ps5 && isGame ? try game.missingFiles() : []
        let note = Texts.sentences(
            info.console == .ps4 && isGame && !game.hasProgram ? t("The program file eboot.bin is missing.") : nil,
            Self.firmwareNote(info),
            missing.isEmpty ? nil : t("Files are missing: {0}.", Texts.listOf(missing))
        )
        return create(candidate, kind, info, note)
    }

    private func ofPackage(_ candidate: BackupCandidate, _ kind: FileKind) throws -> LibraryEntry {
        let info = try reader.readPackage(candidate.entry, kind, candidate.place?.near)
        let note: String?
        if info.missingBytes == 0 {
            note = Self.firmwareNote(info)
        } else if info.console == .ps4 && candidate.files.count > 1 {
            note = t("This package consists of several files. The PKG sender joins them while it sends. Merge the parts before you extract the package.")
        } else {
            note = t("The package is incomplete. {0} is missing.", ByteSize.format(info.missingBytes))
        }
        return create(candidate, kind, info, note)
    }

    private func ofDisc(_ candidate: BackupCandidate, _ file: StorageFile, _ kind: FileKind, _ consoles: Set<ConsoleId>, _ operation: Operation) throws -> LibraryEntry {
        var console = Self.consoleOf(kind)
        var problem: String?
        do {
            let entry = try use(reader.openDisc(file, candidate.place?.near)) { disc -> LibraryEntry? in
                if let info = try parametersOf(disc) { return create(candidate, kind, info, Self.sizeNote(candidate, info)) }
                let id = try disc.titleId
                if id == nil, let signed = console, Self.signedKinds.contains(kind) { return ofName(candidate, kind, signed) }
                if let id { return ofClassic(candidate, kind, try disc.isPs2 ? .ps2 : .ps1, id, nil) }
                let isGame = try disc.hasFile("SYSTEM.CNF") || disc.hasFile("PSX.EXE")
                // An image without any sign of the console can be anything.
                if kind == .compressedIso && !isGame { throw UserException(t("This is not a disc for a PlayStation console.")) }
                if isGame { console = try disc.isPs2 ? .ps2 : .ps1 }
                return nil
            }
            if let entry { return entry }
        } catch {
            // The raw data of a damaged disc can still tell the ID.
            if !Self.rawKinds.contains(kind) || error is CancellationException { throw error }
            try operation.throwIfCancelled()
            problem = t("The files on this disc cannot be read. {0}", describe(error))
        }
        let image = Self.imageOf(candidate) ?? file
        let id = try reader.findDiscId(image, candidate.place?.near, false, operation) ?? foundIds?.find(image) ?? BackupNames.discId(candidate.entry.name)
        // PS2 games on CD are rare, so an image that does not tell its console counts as PS1 disc.
        return ofClassic(candidate, kind, console ?? consoleOf(id, consoles.contains(.ps1) ? .ps1 : .ps2), id.orEmpty, problem)
    }

    /// The parameters of a PS3, PSP or UMD disc, nil for all others.
    private func parametersOf(_ disc: DiscReader) throws -> BackupInfo? {
        if try disc.hasFile("PS3_GAME/PARAM.SFO") || disc.hasFile("PSP_GAME/PARAM.SFO") { return try BackupInfo.ofDisc(disc, titleOf) }
        return try BackupInfo.ofUmd(disc)
    }

    /// A PS2 game that was made for the PS3. It is encrypted, so the file name is all there is.
    private func ofPs2Classic(_ candidate: BackupCandidate) -> LibraryEntry {
        let entry = ofName(candidate, .unknown, .ps2)
        guard let title = listedTitle(.ps2, entry.id) else { return entry }
        return LibraryEntry(candidate: candidate, kind: entry.kind, info: entry.info, title: title, size: entry.size)
    }

    /// A disc without readable parameters.
    private func ofName(_ candidate: BackupCandidate, _ kind: FileKind, _ console: ConsoleId) -> LibraryEntry {
        let name = BackupNames.parse(candidate.entry.name)
        return LibraryEntry(candidate: candidate, kind: kind, info: BackupInfo(console: console, id: name.id, region: BackupInfo.regionOf(name.id)), title: name.title)
    }

    private func ofClassic(_ candidate: BackupCandidate, _ kind: FileKind, _ console: ConsoleId, _ id: String, _ note: String?) -> LibraryEntry {
        let listed = listedTitle(console, id)
        let title = listed ?? BackupNames.discTitle(candidate.entry.name, folderName: candidate.place?.folder.name)
        let info = BackupInfo(console: console, id: id, region: BackupInfo.regionOf(id))
        return LibraryEntry(candidate: candidate, kind: kind, info: info, title: title, note: note, isNamedByFile: listed == nil)
    }

    private func listedTitle(_ console: ConsoleId, _ id: String) -> String? { titleOf(console, id).map(GameTitles.tidy) }

    private func create(_ candidate: BackupCandidate, _ kind: FileKind, _ info: BackupInfo, _ note: String?) -> LibraryEntry {
        var info = info
        // The PSP writes ULES-01234 on its discs and ULES01234 everywhere else.
        if info.console == .psp { info.id = info.id.replacingOccurrences(of: "-", with: "") }
        return LibraryEntry(candidate: candidate, kind: kind, info: info, title: info.title.nilIfEmpty ?? Self.nameOf(candidate), note: note?.nilIfEmpty)
    }

    private static func nameOf(_ candidate: BackupCandidate) -> String {
        let name = candidate.entry.name
        // Games on a Memory Stick are all called EBOOT.PBP. Their folder has the name.
        return BackupNames.parse(name.equalsIgnoreCase("EBOOT.PBP") ? candidate.place?.folder.name ?? name : name).title
    }

    /// A PS3 disc knows its size.
    private static func sizeNote(_ candidate: BackupCandidate, _ info: BackupInfo) -> String? {
        if info.missingBytes == 0 { return nil }
        let size = candidate.files.reduce(0) { $0 + $1.size }
        return t("The image is incomplete: {0} of {1}.", ByteSize.format(size), ByteSize.format(size + info.missingBytes))
    }

    private static func firmwareNote(_ info: BackupInfo) -> String? {
        if info.console != .ps5 { return nil }
        let numbers = info.firmware.components(separatedBy: ".").map { Int($0) ?? 0 } + [0]
        if numbers[0] * 100 + numbers[1] <= highestFirmware { return nil }
        return t("Needs firmware {0}. It may not start on consoles with homebrew support (10.01 and older).", info.firmware)
    }

    /// The title lists tell the console of an ID.
    private func consoleOf(_ id: String?, _ usual: ConsoleId) -> ConsoleId {
        let other: ConsoleId = usual == .ps1 ? .ps2 : .ps1
        guard let id, titleOf(usual, id) == nil, titleOf(other, id) != nil else { return usual }
        return other
    }

    /// The file with the data: the first track of a sheet, else the file itself. Nil for a folder.
    private static func imageOf(_ candidate: BackupCandidate) -> StorageFile? { candidate.files.at(candidate.sheet == nil ? 0 : 1) ?? candidate.entry as? StorageFile }

    /// The console of a file kind, nil when the content has to tell it.
    private static func consoleOf(_ kind: FileKind) -> ConsoleId? {
        switch kind {
        case .ps1Iso, .popsImage: .ps1
        case .ps2Iso: .ps2
        case .ps3Folder, .ps3Package, .ps3Iso: .ps3
        case .pspFolder, .pspPackage, .pspIso, .pbp: .psp
        case .vitaFolder, .vitaPackage, .archive: .vita
        case .ps4Folder, .ps4Package: .ps4
        case .ps5Folder, .ps5Package, .ps5DiscBackup, .otherFolder: .ps5
        default: nil
        }
    }
}
