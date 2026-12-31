import Foundation

/// A file that belongs to a package.
struct PackageFile: Hashable, CustomStringConvertible {
    let name: String
    let size: Int
    var isFolder = false
    var isEncrypted = false

    var description: String { name }
}

/// Titles can have line breaks and more than one space.
func oneLine(_ text: String) -> String {
    text.unicodeScalars.split { $0 == "\r" || $0 == "\n" || $0 == "\t" || $0 == " " }.map { String($0) }.joined(separator: " ")
}

/// Text about one version of a game from changeinfo.xml.
struct VersionNote: Hashable {
    let version: String
    let text: String
}

/// Everything that can be read from a package of any console, a folder with a game, a PBP file or a single PARAM.SFO.
/// Methods that read files can be used from several threads. The file stays open until ``close()``. All texts are translated already.
class PackageInfo: Closeable, @unchecked Sendable {
    private static let mostTrophyFiles = 50
    private static let mostForTrophies = 128 << 20
    private static let shownKeys = [
        "PARENTAL_LEVEL", "APP_TYPE", "RESOLUTION", "SOUND_FORMAT", "ATTRIBUTE", "BOOTABLE", "REGION", "NP_COMMUNICATION_ID", "DOWNLOAD_DATA_SIZE",
    ]
    private static let gameFolders: Set<FileKind> = [.ps3Folder, .pspFolder, .ps4Folder, .ps5Folder, .vitaFolder]

    /// Name of the file or folder.
    let name: String
    /// Its place in words for the user.
    let location: String

    // The classes for the single formats fill in everything that follows. After that nobody changes it.

    /// Nil when the file does not tell its console.
    var console: ConsoleId?
    /// Title of the game, else its ID, else the file name.
    var title = ""
    var titleId = ""
    var contentId = ""
    /// "Game", "Update", "Add-on", "Theme", ...
    var kind = ""
    /// "Retail package", "Fake package", "Debug package", "Folder", ...
    var format = ""
    var region = ""
    /// Size of the file, 0 for folders.
    var size = 0
    var sfo: SfoFile?
    /// Text of param.json, for the PS5.
    var json: String?
    /// Says why files are missing in the list, or nil.
    var filesProblem: String?
    /// Something the user should know, for example that the download is incomplete.
    var warning: String?

    private let rows = Details()
    private var index = NameIndex<PackageFile> { $0.name }
    var files: [PackageFile] = [] { didSet { index = NameIndex(files) { $0.name } } }

    init(name: String, location: String) {
        self.name = name
        self.location = location
    }

    /// Opens a package, a folder with a game, a PBP file or a PARAM.SFO.
    /// - Parameters:
    ///   - kind: What `entry` is.
    ///   - folder: The folder of a file, nil when the app only knows the file itself. Split PS5 packages and single parameter files have more details there.
    static func open(_ entry: StorageEntry, _ kind: FileKind, folder: StorageFolder? = nil) throws -> PackageInfo {
        guard let file = entry as? StorageFile else {
            if !gameFolders.contains(kind) { throw notPackage(entry.name) }
            return try FolderInfo(entry: entry)
        }
        if kind == .paramSfo || kind == .paramJson { return try FolderInfo(entry: file, parent: folder) }
        return try open(file.open(), file.name, kind: kind, location: file.location, neighbor: folder?.neighbors)
    }

    /// Opens a package from any source, for example a web server. Only the parts with the details are read. The source is also closed when this fails.
    /// - Parameters:
    ///   - kind: What the source has, or nil to find it out.
    ///   - location: The place for the user, nil when it is the same as the name.
    ///   - neighbor: Opens another file next to this one, or gives nil when it does not exist. Only split PS5 packages need it.
    static func open(_ source: RandomSource, _ name: String, kind: FileKind? = nil, location: String? = nil,
                     neighbor: ((String) throws -> RandomSource?)? = nil) throws -> PackageInfo {
        let location = location ?? name
        return try source.closeOnError { opened in
            let file = ReadAheadSource.of(opened)
            let found = try kind ?? kindOf(file)
            switch found {
            case .ps3Package, .pspPackage, .vitaPackage: return try NpPackage.open(file, name).closeOnError { try NpPackageInfo(content: $0, location: location) }
            case .ps4Package: return try Ps4Package.open(file, name).closeOnError { try Ps4PackageInfo(content: $0, location: location) }
            case .ps5Package: return try Ps5PackageInfo(content: Ps5Package.open(file, name, neighbor: neighbor), location: location)
            case .pbp: return try PbpInfo(source: file, name: name, location: location)
            // The middle parts of split PS5 packages have no header. Their reader says which file to open instead.
            case .unknown where FileNames.ending(name) == ".pkg": return try Ps5PackageInfo(content: Ps5Package.open(file, name, neighbor: neighbor), location: location)
            default: throw notPackage(name)
            }
        }
    }

    private static func notPackage(_ name: String) -> UserException {
        UserException(t("{0} is not a package. Open a PKG or PBP file, a PARAM.SFO or the folder of a game.", name))
    }

    static func missing(_ file: PackageFile) -> UserException { UserException(t("The file {0} is missing.", file.name)) }

    var consoleName: String { console?.label ?? t("Unknown") }

    var details: [DetailRow] { rows.rows }

    /// True when the files are inside of a package and saving them makes sense.
    var canSaveFiles: Bool { true }

    func find(_ name: String) -> PackageFile? { index[name] }

    /// A small file, or nil when it is missing, empty, encrypted, cut off or larger than `maxSize`.
    func readFile(_ name: String, maxSize: Int = 64 << 20) throws -> [UInt8]? {
        guard let file = find(name), !file.isFolder, !file.isEncrypted, file.size > 0, file.size <= maxSize else { return nil }
        do {
            return try use(openFile(file)) { try $0.readAt(0, file.size) }
        } catch is EOFException {
            return nil
        }
    }

    /// The content of a file of ``files``. Encrypted files are returned as they are stored. Every format has its own way.
    func openFile(_ file: PackageFile) throws -> RandomSource { throw Self.missing(file) }

    /// Saves files with their folders. Existing files are replaced.
    func saveFiles(_ files: [PackageFile], _ target: StorageFolder, _ operation: Operation) throws {
        let total = files.reduce(0) { $0 + $1.size }
        try target.requireSpace(total)
        let writer = FolderWriter(target)
        var done = 0
        for file in files {
            try operation.throwIfCancelled()
            if file.isFolder {
                try writer.folder(file.name)
                continue
            }
            try use(openFile(file)) { source in
                try writer.write(file.name) { output in
                    try source.copyTo(output, operation, count: file.size, doneBefore: done, total: max(1, total), status: t("Saving {0}", file.name))
                }
            }
            done += file.size
        }
        try operation.report(1, 1)
    }

    /// The icon as PNG, or nil.
    func readIcon() throws -> [UInt8]? { try readPicture("ICON0.PNG", "icon0.dds") }

    /// The large picture as PNG, or nil.
    func readBackground() throws -> [UInt8]? { try readPicture("PIC1.PNG", "PIC0.PNG", "PIC2.PNG", "pic1.dds", "pic0.dds") }

    /// Address of a cover for packages whose own pictures cannot be read.
    var coverUrl: String? { nil }

    /// The pictures that belong to the game. Textures are left out when the same picture is there as PNG. ``readPicture(_:)`` reads them.
    func pictures() -> [PackageFile] {
        files.filter { file in
            if file.isFolder || file.isEncrypted || file.size == 0 || file.name.hasPrefixIgnoreCase("USRDIR/") { return false }
            switch FileNames.ending(file.name) {
            case ".png", ".jpg": return true
            case ".dds": return find(file.name.dropLast(4) + ".png") == nil
            default: return false
            }
        }.sortedBy { $0.name.lowercased() }.sortedBy { $0.name.contains("/") ? 1 : 0 }
    }

    /// The first of the pictures that can be read, as PNG or JPG. Textures become PNG.
    func readPicture(_ names: String...) throws -> [UInt8]? {
        for name in names {
            guard let data = try readFile(name) else { continue }
            // When one is damaged, the next one may be readable.
            if let shown = try? Pictures.toDisplayable(data) { return shown }
        }
        return nil
    }

    /// The music of the game (AT3 or AT9), or nil.
    func sound() -> PackageFile? { find("SND0.AT3") ?? find("snd0.at9") }

    func readTrophies() throws -> [TrophySet] {
        // The pictures of all sets stay in memory.
        var left = Self.mostForTrophies
        var sets: [TrophySet] = []
        let found = files.lazy.filter { !$0.isFolder && [".trp", ".ucp"].contains(FileNames.ending($0.name)) && !$0.name.containsIgnoreCase("uds") }
        for file in found.prefix(Self.mostTrophyFiles) {
            guard let data = try readFile(file.name, maxSize: left) else { continue }
            left -= data.count
            if let set = TrophySet.tryRead(data) { sets.append(set) }
        }
        return sets
    }

    /// What is new in each version, newest first. English when there are several languages.
    func readChanges() throws -> [VersionNote] {
        guard let data = try readFile("changeinfo/changeinfo_01.xml") ?? readFile("changeinfo/changeinfo.xml") else { return [] }
        var notes: [VersionNote] = []
        do {
            try XmlText.read(data.text().trimMarks(), { "" }, start: { if $0.name == "changes" { $0.keepsText = true } }, end: {
                if $0.name == "changes" { notes.append(VersionNote(version: $0.attribute("app_ver"), text: $0.text.trim())) }
            })
        } catch is FormatException {
            return []
        }
        // Notes with the same version keep their order.
        return notes.filter { !$0.text.isEmpty }.enumerated().sorted { a, b in
            a.element.version == b.element.version ? a.offset < b.offset : a.element.version > b.element.version
        }.map(\.element)
    }

    /// True for formats that contain a checksum of the complete file.
    var canVerify: Bool { false }

    /// Compares the package with the checksum it contains. Nil when it has none.
    func verify(_ operation: Operation) throws -> Bool? { nil }

    func close() {}

    /// Adds a row to the details. Rows without a value are left out.
    func add(_ label: String, _ value: String?) { rows.add(label, value) }

    /// Fills title, IDs and the rows that all consoles share. Called after the console is known.
    func describe(_ sfo: SfoFile?) {
        self.sfo = sfo
        if let sfo {
            title = oneLine(sfo.text("TITLE"))
            if titleId.isEmpty { titleId = sfo.text("TITLE_ID").nilIfEmpty ?? sfo.text("DISC_ID") }
            if contentId.isEmpty { contentId = sfo.text("CONTENT_ID") }
            if kind.isEmpty { kind = SfoKeys.categoryName(sfo.text("CATEGORY"), console) }
        }
        if region.isEmpty { region = t(PackageRegions.of(contentId, titleId)) }
        let shown = title
        if title.isEmpty { title = titleId.nilIfEmpty ?? FileNames.stem(name) }

        add(t("Title"), shown)
        add(t("Title ID"), titleId)
        add(t("Content ID"), contentId)
        add(t("Console"), consoleName)
        add(t("Type"), kind)
        add(t("Format"), format)
        add(t("Region"), region)
    }

    /// Rows with values of the PARAM.SFO.
    func describeValues(firmware: String = "") {
        guard let sfo else { return add(t("Required firmware"), firmware) }
        let category = sfo.text("CATEGORY")
        if !category.isEmpty {
            let name = SfoKeys.categoryName(category, console)
            add(t("Category"), name != category ? "\(name) (\(category))" : category)
        }
        add(t("Version"), sfo.text("VERSION").nilIfEmpty ?? sfo.text("DISC_VERSION"))
        add(t("App version"), sfo.text("APP_VER"))
        add(t("Required firmware"), SfoKeys.firmware(sfo).nilIfEmpty ?? firmware)
        for key in Self.shownKeys {
            guard let entry = sfo.find(key), let info = SfoKeys.find(key, console) else { continue }
            add(key == "REGION" ? t("Allowed regions") : info.label, SfoKeys.describe(entry, sfo))
        }

        let tool = Self.publishingInfo(sfo.text("PUBTOOLINFO"))
        add(t("Build date"), tool["c_date"].map { Self.dateText($0) })
        add(t("SDK version"), tool["sdk_ver"].flatMap { SfoKeys.parseVersion($0) }.map { SfoKeys.versionText($0) })
        add(t("Storage type"), tool["st_type"])
        add(t("Languages"), Texts.listOf(sfo.entries.filter { $0.key.hasPrefix("TITLE_") }.map { SfoKeys.languageOf($0.key) }))
    }

    func describeSize(_ expected: Int) {
        add(t("Size"), t("{0} ({1} bytes)", ByteSize.format(size), Texts.number(size)))
        if expected <= size { return }
        add(t("Complete size"), t("{0} ({1} bytes)", ByteSize.format(expected), Texts.number(expected)))
        warning = t("The file is incomplete: {0} is missing at the end. Download or copy it again.", ByteSize.format(expected - size))
    }

    /// The kind of a package by its first bytes. All packages of PS3, PSP and PS Vita are `.ps3Package`, because one class reads them.
    static func kindOf(_ source: RandomSource) throws -> FileKind {
        let head = try source.readUpTo(0, 0x78)
        if head.hasAt(0, "\u{7F}PKG") { return .ps3Package }
        // PS4 and PS5 have the same container with other content types.
        if head.hasAt(0, "\u{7F}CNT") { return head.count == 0x78 && head.u32be(0x74) >= 0x20 ? .ps5Package : .ps4Package }
        if head.hasAt(0, "\u{7F}FIH") { return .ps5Package }
        return head.hasAt(0, "\0PBP") ? .pbp : .unknown
    }

    /// "c_date=20200101,sdk_ver=07508000" as pairs. The first of two equal names counts.
    static func publishingInfo(_ text: String) -> [String: String] {
        let pairs = text.components(separatedBy: ",").map { $0.trim() }.filter { $0.contains("=") }.map { ($0.substringBefore("="), $0.substringAfter("=")) }
        return Dictionary(pairs) { first, _ in first }
    }

    /// 20200131 becomes 2020-01-31. Everything else stays as it is.
    static func dateText(_ digits: String) -> String { PackageDates.of(digits) ?? digits }
}
