import Foundation

/// An extracted game: a folder with the parameters that its console reads.
final class GameFolder {
    static let maxPicture = 16 << 20
    private static let maxParameters = 8 << 20
    private static let ps5Files = ["eboot.bin", "sce_module/libc.prx", "sce_sys/icon0.png", "sce_sys/keystone", "sce_sys/nptitle.dat", "sce_sys/about/right.sprx"]

    /// The title in the script of homebrew. It is missing when the script calculates it.
    private static let scriptTitle = Pattern("mainText[\(blanks)]*:[\(blanks)]*([\"'`])(.*?)\\1")

    let kind: FileKind
    private let parameters: StorageFile
    /// The folder with the parameters and pictures.
    private let system: [StorageEntry]
    private let content: [StorageEntry]
    /// True for a PS3 game from the folder "game" of the hard disk. The PS3 finds it by the name of its folder.
    let isInstalled: Bool
    private let isScript: Bool
    /// Nil until somebody asks whether the files are encrypted.
    private let protection = Atomic<Bool?>(nil)

    private init(_ kind: FileKind, _ parameters: StorageFile, _ system: [StorageEntry], _ content: [StorageEntry], isInstalled: Bool = false, isScript: Bool = false) {
        self.kind = kind
        self.parameters = parameters
        self.system = system
        self.content = content
        self.isInstalled = isInstalled
        self.isScript = isScript
    }

    /// Recognizes the folder of a game by its content, nil for all other folders.
    static func of(_ content: [StorageEntry]) throws -> GameFolder? {
        if let system = try content.folder(named: "sce_sys")?.list() {
            if let param = system.file(named: "param.json") { return GameFolder(.ps5Folder, param, system, content) }
            if let param = system.file(named: "param.sfo") { return GameFolder(try isVita(param) ? .vitaFolder : .ps4Folder, param, system, content) }
        }
        if let game = try content.folder(named: "PS3_GAME")?.list(), let param = game.file(named: "PARAM.SFO") { return GameFolder(.ps3Folder, param, game, content) }
        if let param = content.file(named: "PARAM.SFO"), content.folder(named: "USRDIR") != nil {
            return GameFolder(.ps3Folder, param, content, content, isInstalled: true)
        }
        if let game = try content.folder(named: "PSP_GAME")?.list(), let param = game.file(named: "PARAM.SFO") { return GameFolder(.pspFolder, param, game, content) }
        return nil
    }

    /// Homebrew of the PS5 that consists of a script, nil for all other folders.
    static func ofScript(_ content: [StorageEntry]) throws -> GameFolder? {
        guard let script = content.file(named: "homebrew.js") else { return nil }
        return GameFolder(.ps5Folder, script, try content.folder(named: "sce_sys")?.list() ?? [], content, isScript: true)
    }

    /// True for the folder of an application whose parameters are missing.
    static func isIncomplete(_ content: [StorageEntry]) -> Bool { content.folder(named: "sce_sys") != nil }

    /// True when a folder may be the copy of a PS5 disc. Its list app.json names the parts of the package.
    static func mayBeDiscCopy(_ content: [StorageEntry]) -> Bool {
        content.file(named: "app.json") != nil || (content.folder(named: "app") != nil && content.folder(named: "bd") != nil)
    }

    /// True when the file is there that starts a game of PS4 or PS5.
    var hasProgram: Bool { content.file(named: "eboot.bin") != nil }

    /// True when the files of a PS Vita game are still encrypted by its file system.
    var isProtected: Bool {
        if kind != .vitaFolder { return false }
        return protection.run { known in
            if known == nil, let folder = content.folder(named: "sce_pfs") { known = (try? folder.list()).map { $0.file(named: "files.db") != nil } }
            return known ?? false
        }
    }

    /// Reads the parameters.
    func read() throws -> BackupInfo {
        if isScript {
            let title = Self.titleOfScript(String(decoding: try Self.bytesOf(parameters), as: UTF8.self))
            return BackupInfo(console: .ps5, title: title, type: mark("Homebrew"), group: BackupGroups.homebrew)
        }
        switch kind {
        case .ps5Folder: return try BackupInfo.ofPs5(Self.bytesOf(parameters))
        case .ps4Folder: return try BackupInfo.ofPs4(SfoFile.load(parameters))
        case .vitaFolder: return BackupInfo.ofVita(try SfoFile.load(parameters))
        case .pspFolder: return BackupInfo.ofPsp(try SfoFile.load(parameters))
        default:
            let sfo = try SfoFile.load(parameters)
            guard BackupInfo.isPackageDisc(sfo), let inner = try packages().file(named: "PARAM.SFO") else { return BackupInfo.ofPs3(sfo) }
            return BackupInfo.ofPs3(sfo, packages: SfoFile.tryParse(try Self.bytesOf(inner)))
        }
    }

    /// Files that every complete backup of a PS5 game has and this one does not have.
    func missingFiles() throws -> [String] {
        let places: [String: [StorageEntry]] = [
            "": content,
            "sce_module": try content.folder(named: "sce_module")?.list() ?? [],
            "sce_sys": system,
            "sce_sys/about": try system.folder(named: "about")?.list() ?? [],
        ]
        return Self.ps5Files.filter { places[$0.substringBeforeLast("/", "")]?.file(named: $0.substringAfterLast("/")) == nil }
    }

    /// The icon of the game, nil when it has none. A PS5 game can have it as DDS texture only.
    func readIcon() throws -> [UInt8]? {
        let isOld = kind == .ps3Folder || kind == .pspFolder
        let picture = isOld ? try picture(system, "ICON0.PNG") ?? picture(packages(), "ICON0.PNG") : picture(system, "icon0.png") ?? picture(system, "icon0.dds")
        return try picture?.readAll()
    }

    /// Files of discs that install packages.
    private func packages() throws -> [StorageEntry] { kind == .ps3Folder ? try system.folder(named: "PKGDIR")?.list() ?? [] : [] }

    private func picture(_ folder: [StorageEntry], _ name: String) -> StorageFile? {
        guard let file = folder.file(named: name), (1...Self.maxPicture).contains(file.size) else { return nil }
        return file
    }

    static func titleOfScript(_ script: String) -> String { scriptTitle.find(script)?[2].trim() ?? "" }

    /// Applications of PS4 and PS Vita have the same structure. The IDs in the parameters tell them apart.
    private static func isVita(_ parameters: StorageFile) throws -> Bool {
        let data = try bytesOf(parameters)
        return data.indexOf("PCS".utf8Bytes) >= 0 && data.indexOf("CUSA".utf8Bytes) < 0
    }

    private static func bytesOf(_ file: StorageFile) throws -> [UInt8] {
        if file.size > maxParameters { throw FormatException(t("{0} is too large for this file type.", file.name)) }
        return try file.readAll()
    }
}

private extension [StorageEntry] {
    /// The console tells upper and lower case apart, its drives do not. The exact name counts first.
    func file(named name: String) -> StorageFile? { first(name) { $0 as? StorageFile } }

    func folder(named name: String) -> StorageFolder? { first(name) { $0 as? StorageFolder } }

    func first<T>(_ name: String, _ kind: (StorageEntry) -> T?) -> T? {
        let length = name.utf8.count
        var other: T?
        for entry in self {
            let own = entry.name
            guard own.utf8.count == length, own.equalsIgnoreCase(name), let found = kind(entry) else { continue }
            if own == name { return found }
            other = other ?? found
        }
        return other
    }
}
