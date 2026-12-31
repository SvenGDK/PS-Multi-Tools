import Foundation

/// A backup in the library. Unknown values are "". An entry never changes: what is learned later makes a new one with the same ``key``.
/// Region, group and format are English, show them with t(entry.region).
final class LibraryEntry: CustomStringConvertible, @unchecked Sendable {
    let candidate: BackupCandidate
    let kind: FileKind
    let info: BackupInfo
    let title: String
    /// Something the user should know, for example that files are missing, or nil.
    let note: String?
    /// Size of all files. 0 for a folder until ``LibraryScanner/measure(_:_:)`` has looked at it.
    let size: Int
    /// What the internet knows about a PS1 or PS2 game, or nil.
    let data: GameData?
    /// True for a PS1 or PS2 game that is not in the title lists.
    let isNamedByFile: Bool
    /// "Folder", "PKG", "ISO", "BIN/CUE", ...
    let format: String

    init(
        candidate: BackupCandidate, kind: FileKind, info: BackupInfo, title: String, note: String? = nil, size: Int? = nil, data: GameData? = nil, isNamedByFile: Bool = false
    ) {
        self.candidate = candidate
        self.kind = kind
        self.info = info
        self.title = title
        self.note = note
        self.size = size ?? candidate.files.reduce(0) { $0 + $1.size }
        self.data = data
        self.isNamedByFile = isNamedByFile
        format = Self.formatOf(candidate.entry, kind)
    }

    private static func formatOf(_ entry: StorageEntry, _ kind: FileKind) -> String {
        if entry is StorageFolder { return mark("Folder") }
        if kind == .cue { return "BIN/CUE" }
        if entry.name.hasSuffixIgnoreCase(BackupSearch.ps2Classic) { return "BIN.ENC" }
        let ending = FileNames.ending(entry.name).dropFirst()
        // A split image ends with .iso.0.
        return ending.allSatisfy(\.isAsciiDigit) ? "ISO" : ending.uppercased()
    }

    /// The folder of a game, a file, or the CUE sheet of a disc.
    var entry: StorageEntry { candidate.entry }

    /// All files of the backup: the parts of a split package, or a CUE sheet with its tracks. Empty for folders.
    var files: [StorageFile] { candidate.files }

    var isFolder: Bool { entry is StorageFolder }

    /// Its place below the folder that was searched, for example "PS1/Game.cue".
    var path: String { candidate.path }

    /// The same for every version of an entry.
    var key: String { entry.identity }

    var console: ConsoleId { info.console }

    /// Title ID, for example SLES-01234 or CUSA00900.
    var id: String { info.id }

    var contentId: String { info.contentId }

    /// "Europe", "USA", "Japan", ... Homebrew of PS4 and PS5 has content IDs that belong to no region.
    var region: String { contentId.hasPrefix("IV") ? mark("Homebrew") : info.region }

    /// "Games", "Updates", "Add-ons", "Apps", "Homebrew", "PS1 classics", ...
    var group: String { info.group }

    /// Version of the game, for example 1.05.
    var version: String { TitleTexts.version(info.version) }

    /// Lowest firmware, for example 4.75.
    var firmware: String { TitleTexts.version(info.firmware) }

    /// Addresses of cover pictures, the best one first. PS1 and PS2 discs have no picture, all others have one inside.
    var covers: [String] { (CoverAddresses.of(console, id, title) + [data?.coverUrl ?? ""]).filter { !$0.isEmpty }.distinct() }

    /// True when the picture from the internet is better than the one in the backup. The icon of a PS Vita game is round and small.
    var prefersOnlineCover: Bool { console == .vita && !covers.isEmpty }

    /// ID and size for the line below the title. The size stays in one piece when both do not fit into it.
    var subtitle: String { [id, size > 0 ? ByteSize.format(size).replacing(" ", with: "\u{A0}") : ""].filter { !$0.isEmpty }.joined(separator: "  ") }

    /// Two letters for entries without cover.
    var initials: String { title.split(separator: " ").compactMap(\.first).filter { $0.isLetter || $0.isNumber }.prefix(2).map { $0.uppercased() }.joined() }

    /// The rows for the details, in the language of the app.
    func details() -> [DetailRow] {
        let details = Details()
        details.add(t("Format"), formatText)
        details.add(t("Size"), size > 0 ? ByteSize.format(size) : nil)
        details.add(t("Region"), t(region))
        details.add(t("Category"), categoryText)
        details.add(t("Version"), version)
        details.add(t("Firmware"), firmware.isEmpty ? nil : t("{0} or newer", firmware))
        details.add(t("Content ID"), contentId)
        if files.count > 1 && kind != .cue { details.add(t("Files"), Counts.files(files.count)) }
        details.add(t("Folder"), isFolder ? entry.location : candidate.place?.folder.location)
        if let data {
            details.add(t("Genre"), data.genre)
            details.add(t("Developer"), data.developer)
            details.add(t("Publisher"), data.publisher)
            details.add(t("Release date"), data.releaseDate)
        }
        return details.rows
    }

    func with(_ size: Int) -> LibraryEntry {
        LibraryEntry(candidate: candidate, kind: kind, info: info, title: title, note: note, size: size, data: data, isNamedByFile: isNamedByFile)
    }

    /// The title lists do not know every game. Then the title of the site is better than the name of the file.
    func with(_ data: GameData) -> LibraryEntry {
        let title = isNamedByFile ? data.title.nilIfEmpty ?? title : title
        return LibraryEntry(candidate: candidate, kind: kind, info: info, title: title, note: note, size: size, data: data, isNamedByFile: isNamedByFile)
    }

    private var formatText: String {
        if candidate.game?.isProtected == true { return t("Folder, files encrypted (PFS)") }
        if kind == .popsImage { return t("VCD for POPS") }
        if kind == .cue && files.count > 2 { return t(files.count - 1, "BIN/CUE with {0} file", "BIN/CUE with {0} files", files.count - 1) }
        return format == "BIN.ENC" ? t("PS2 classic for the PS3") : t(format)
    }

    private var categoryText: String {
        switch console {
        case .ps3: SfoKeys.categoryName(info.category, .ps3)
        case .ps4: TitleTexts.ps4Category(info.category)
        case .ps5: group == BackupGroups.homebrew ? t(group) : t(info.type)
        case .psp: group == BackupGroups.ps1Classics ? t("PS1 classic") : group == BackupGroups.homebrew ? t(group) : TitleTexts.pspCategory(info.category)
        case .vita: group == BackupGroups.themes ? t("Theme") : group == BackupGroups.mobile ? group : TitleTexts.vitaCategory(info.category)
        default: ""
        }
    }

    var description: String { title }
}

/// Entries are the same when they are the same object.
extension LibraryEntry: Hashable {
    static func == (a: LibraryEntry, b: LibraryEntry) -> Bool { a === b }

    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// Where covers are found in the internet.
enum CoverAddresses {
    private static let collection = "https://raw.githubusercontent.com/SvenGDK/PSMT-Covers/main/"

    /// Addresses to try for a game, the best one first. Only PS1, PS2 and PS Vita have a collection of covers.
    /// - Parameter title: The site for PS1 games sorts its covers by the title.
    static func of(_ console: ConsoleId, _ id: String, _ title: String) -> [String] {
        if id.isEmpty { return [] }
        switch console {
        case .ps1, .ps2: return [collection + console.label + "/" + id + ".jpg"] + [PsxDataCenter.guessCover(console, id, title)].compactMap { $0 }
        case .vita: return id.hasPrefixIgnoreCase("PCS") && !BackupInfo.regionOf(id).isEmpty ? [collection + "PSVita/" + id + ".png"] : []
        default: return []
        }
    }
}
