import Foundation

/// A disc game as folder: the folder that contains PS3_GAME.
enum Ps3GameFolder {
    /// Folder with the packages, the title and the picture of a disc that only installs a game.
    static let packageFolder = "PS3_GAME/PKGDIR"

    /// The name that every PS3 disc has.
    static let discLabel = "PS3VOLUME"

    private static let parameters = "PS3_GAME/PARAM.SFO"

    /// True for a folder that contains PS3_GAME with its parameters.
    static func isGame(_ folder: StorageFolder) throws -> Bool { try folder.fileAt(parameters) != nil }

    /// Stops with a clear error when the folder is no disc game.
    static func require(_ folder: StorageFolder) throws {
        if try !isGame(folder) { throw notGame(folder) }
    }

    static func readSfo(_ gameFolder: StorageFolder) throws -> SfoFile {
        guard let file = try gameFolder.fileAt(parameters) else { throw notGame(gameFolder) }
        return try SfoFile.load(file)
    }

    /// The title ID for a disc image, nil when the folder is no disc game.
    static func titleId(_ folder: StorageFolder) throws -> String? {
        guard let file = try folder.fileAt(parameters) else { return nil }
        let id = try SfoFile.load(file).text("TITLE_ID")
        if id.unicodeScalars.count < 5 { throw UserException(t("PARAM.SFO has no title ID. The game folder is damaged.")) }
        return id
    }

    /// Title of the game, "" when there is none.
    static func readTitle(_ gameFolder: StorageFolder) throws -> String {
        try titleOf(readSfo(gameFolder)) { try gameFolder.fileAt("\(packageFolder)/PARAM.SFO").map { try SfoFile.load($0) } }
    }

    /// The title on one line. Discs that only install packages are called "Install Disc" and name the game in the parameters of the packages.
    static func titleOf(_ sfo: SfoFile?, packages: () throws -> SfoFile? = { nil }) rethrows -> String {
        let title = oneLine(sfo)
        return title.equalsIgnoreCase("Install Disc") ? try oneLine(packages()).nilIfEmpty ?? title : title
    }

    /// File name for a disc image: "Game title-BLES-01234". Only letters that every file system and the console can show, at most 32 for the title.
    static func isoName(_ title: String, _ titleId: String) -> String {
        var text = ""
        var count = 0
        for sign in title.decomposedStringWithCanonicalMapping.unicodeScalars where sign.value > 0xFFFF || sign.properties.generalCategory != .nonspacingMark {
            if count == 32 { break }
            let plain: Unicode.Scalar = switch sign {
            case ":", "?", "\"", "<", ">", "|", "*": "_"
            case "/", "\\": "-"
            case "!"..."~": sign
            default: " "
            }
            if plain == " " && (text.isEmpty || text.last == " ") { continue }
            text.unicodeScalars.append(plain)
            count += 1
        }
        return "\(text.trim().nilIfEmpty ?? "PS3")-\(dashedId(titleId))"
    }

    /// "BLES01234" as it is on the disc: "BLES-01234".
    static func dashedId(_ titleId: String) -> String {
        let signs = Array(titleId.unicodeScalars)
        return signs.count > 4 && signs[4] != "-" ? titleId.prefix(4) + "-" + titleId.dropFirst(4) : titleId
    }

    private static func oneLine(_ sfo: SfoFile?) -> String { (sfo?.text("TITLE") ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    static func notGame(_ folder: StorageFolder) -> UserException {
        UserException(t("{0} is not a disc game. Choose the folder that contains PS3_GAME with the file PARAM.SFO.", folder.location))
    }
}
