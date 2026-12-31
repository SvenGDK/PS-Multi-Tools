import Foundation

/// A homebrew folder that websrv shows in its menu.
struct HomebrewItem: Hashable {
    let path: String
    let hasScript: Bool

    var folderName: String { RemotePath.nameOf(path) }

    var scriptPath: String { path + "/" + Homebrew.scriptName }

    var iconPath: String { path + "/sce_sys/icon0.png" }
}

/// Homebrew for the payload websrv: folders with a homebrew.js or an eboot.elf in "homebrew" on the internal drive, USB and M.2 drives.
enum Homebrew {
    static let scriptName = "homebrew.js"
    static let programName = "eboot.elf"
    static let mainFolder = "/data/homebrew"
    private static let pictureEndings = [".jpg", ".jpeg", ".png"]
    private static let drive = Pattern("(usb|ext)[0-9]")

    /// The beginnings of paths outside of the folder of a homebrew.
    private static let ownPlaces = ["/mnt/", "/user/", "/system", "/data/homebrew/"]

    /// All installed homebrew, the internal drive first.
    static func list(_ ftp: ConsoleFtp, _ operation: Operation) throws -> [HomebrewItem] {
        var roots: [String] = []
        if try ftp.exists(mainFolder, operation) { roots.append(mainFolder) }
        if try ftp.exists("/mnt", operation) {
            let folders = try ftp.list("/mnt", operation).filter { $0.isFolder && drive.matches($0.name) }.map { $0.path + "/homebrew" }
            roots += try folders.filter { try ftp.exists($0, operation) }
        }
        return try roots.flatMap { try ftp.list($0, operation) }.filter(\.isFolder).compactMap { folder in
            let names = Set(try ftp.list(folder.path, operation).map(\.name))
            let hasScript = names.contains(scriptName)
            return hasScript || names.contains(programName) ? HomebrewItem(path: folder.path, hasScript: hasScript) : nil
        }
    }

    /// Checks a folder of this device before it is copied to the console. Returns an error text or nil.
    static func checkFolder(_ folder: StorageFolder) throws -> String? {
        if try hasFile(folder, scriptName) || hasFile(folder, programName) { return nil }
        return t("{0} is not homebrew for websrv: it has no {1} and no {2}.", folder.name, scriptName, programName)
    }

    /// Copies a homebrew folder to the console. Files that exist already are replaced, other files stay.
    static func install(_ ftp: ConsoleFtp, _ folder: StorageFolder, _ operation: Operation) throws -> HomebrewItem {
        if let problem = try checkFolder(folder) { throw UserException(problem) }
        let target = RemotePath.combine(mainFolder, folder.name)
        _ = try ftp.uploadFolder(folder, target, operation)
        return HomebrewItem(path: target, hasScript: try hasFile(folder, scriptName))
    }

    /// Folder of the ROM or media files. Normally the value of the script is a path below the folder of the homebrew.
    /// - Parameter isComplete: Nothing stands in front of the value in the script. In that case it can also be a place of its own on the console, for example
    ///   "/mnt/usb0/roms".
    static func contentFolder(_ item: HomebrewItem, _ value: String, _ isComplete: Bool) -> String {
        isOwnPlace(value, isComplete) ? RemotePath.clean(value) : RemotePath.combine(item.path, value)
    }

    /// True for a path of a script that leads out of the folder of the homebrew, see ``contentFolder(_:_:_:)``.
    static func isOwnPlace(_ value: String, _ isComplete: Bool) -> Bool { isComplete && ownPlaces.contains(where: value.hasPrefix) }

    /// All files of a content folder with its subfolders. Pictures that belong to a ROM can be left out.
    static func listContent(_ ftp: ConsoleFtp, _ folder: String, _ withoutPictures: Bool, _ operation: Operation) throws -> [FtpEntry] {
        if try !ftp.exists(folder, operation) { return [] }
        return try ftp.listTree(folder, operation).filter { !$0.isFolder && !(withoutPictures && isPicture($0.name)) }.sortedBy { $0.path.lowercased() }
    }

    static func isPicture(_ name: String) -> Bool { pictureEndings.contains(FileNames.ending(name)) }

    /// The picture of a ROM has the same name with another ending.
    static func picturePath(_ rom: String, _ ending: String) -> String { RemotePath.combine(RemotePath.folderOf(rom), FileNames.stem(RemotePath.nameOf(rom)) + ending) }

    /// The picture of a ROM, or nil when there is none.
    static func readPicture(_ ftp: ConsoleFtp, _ rom: String, _ ending: String, _ operation: Operation) throws -> [UInt8]? {
        try ftp.read(picturePath(rom, ending), operation) ?? ftp.read(picturePath(rom, ending == ".png" ? ".jpg" : ".png"), operation)
    }

    /// Deletes a ROM and its pictures.
    static func deleteRom(_ ftp: ConsoleFtp, _ rom: String, _ operation: Operation) throws {
        try ftp.deleteFile(rom, operation)
        for ending in pictureEndings {
            let picture = picturePath(rom, ending)
            if try ftp.exists(picture, operation) { try ftp.deleteFile(picture, operation) }
        }
    }

    private static func hasFile(_ folder: StorageFolder, _ name: String) throws -> Bool { try folder.find(name) is StorageFile }
}
