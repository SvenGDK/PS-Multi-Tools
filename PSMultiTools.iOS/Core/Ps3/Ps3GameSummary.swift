import Foundation

/// What a page shows about a chosen game before it works with it.
struct Ps3GameSummary {
    private static let maxCover = 8 << 20

    /// Title of the game, or the name of the file.
    let title: String
    /// Title ID such as BLES01234, or "".
    let titleId: String
    /// Lowest firmware as "4.40", or "".
    let firmware: String
    /// Size of the image or folder.
    let size: Int
    /// State of a disc image, nil when it is not known.
    let isEncrypted: Bool?
    /// ICON0.PNG, or nil.
    let cover: [UInt8]?

    /// Second line on the page: "BLES01234, 7.98 GB, needs firmware 4.40, encrypted".
    var description: String {
        Texts.listOf([titleId, ByteSize.format(size), firmware.isEmpty ? nil : t("needs firmware {0}", firmware), isEncrypted.map { $0 ? t("encrypted") : t("decrypted") }])
    }

    /// Reads a disc image, the first part of a split image or a game folder. Nil when it is no PS3 disc.
    /// - Parameters:
    ///   - near: The files next to an image. Only a split image needs them.
    ///   - operation: Stops the reading of a large folder when it is cancelled.
    static func read(_ entry: StorageEntry, near: Neighbours = .none, operation: Operation? = nil) throws -> Ps3GameSummary? {
        if let folder = entry as? StorageFolder { return try Ps3GameFolder.isGame(folder) ? readFolder(folder, operation) : nil }
        guard let file = entry as? StorageFile else { return nil }
        return try use(Ps3Iso.open(file, near: near)) { iso in
            iso.isPs3 ? try create(iso.readTitle(), iso.readSfo(), iso.data.size, iso.isEncrypted, iso.readIcon(), file.name) : nil
        }
    }

    private static func readFolder(_ folder: StorageFolder, _ operation: Operation?) throws -> Ps3GameSummary {
        var size = 0
        try folder.visit(operation) { _, entry in
            size += (entry as? StorageFile)?.size ?? 0
            return true
        }
        let icon = try folder.fileAt("PS3_GAME/ICON0.PNG").flatMap { $0.size <= maxCover ? $0 : nil }
        return try create(Ps3GameFolder.readTitle(folder), Ps3GameFolder.readSfo(folder), size, nil, icon?.readAll(), folder.name)
    }

    private static func create(_ title: String, _ sfo: SfoFile?, _ size: Int, _ isEncrypted: Bool?, _ cover: [UInt8]?, _ name: String) -> Ps3GameSummary {
        Ps3GameSummary(
            title: title.nilIfEmpty ?? name, titleId: sfo?.text("TITLE_ID") ?? "", firmware: sfo.map { SfoKeys.firmware($0) } ?? "", size: size,
            isEncrypted: isEncrypted, cover: cover)
    }
}
