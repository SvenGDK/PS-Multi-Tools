import Foundation

/// Kind of a game file, which decides how it is shown.
enum AssetKind: Int, CaseIterable {
    case video
    case sound
    case picture
    case font

    /// Name of the group, for a filter.
    var label: String {
        switch self {
        case .video: t("Videos")
        case .sound: t("Sounds")
        case .picture: t("Pictures")
        case .font: t("Fonts")
        }
    }
}

/// A file of a game that can be shown.
final class GameAsset {
    let file: StorageFile
    /// Starts at the opened folder.
    let path: String
    let kind: AssetKind
    let size: Int

    init(file: StorageFile, path: String, kind: AssetKind, size: Int) {
        self.file = file
        self.path = path
        self.kind = kind
        self.size = size
    }

    var name: String { path.substringAfterLast("/") }

    /// Folder below the opened one, "" for files directly in it.
    var folder: String { path.substringBeforeLast("/", "") }
}

/// A filter with the number of its files.
final class AssetFilter {
    let label: String
    /// Nil for all files.
    let kind: AssetKind?
    let count: Int

    init(name: String, kind: AssetKind?, count: Int) {
        label = "\(name) (\(count))"
        self.kind = kind
        self.count = count
    }
}

/// A picture of a game.
struct AssetPicture {
    let size: PictureSize
    /// Only there for DDS files. The system decodes all others.
    let texture: Picture?

    var sizeText: String { t("{0} x {1} pixels", size.width, size.height) }
}

/// Finds videos, sounds, pictures and fonts in a game folder.
enum GameAssets {
    private static let maxPicture = 256 << 20

    /// Enough for the largest texture that can be decoded. Smaller sizes of the same texture follow behind it.
    private static let maxTexture = (128 << 20) + 256
    private static let maxHeader = 1 << 20

    static func kindOf(_ name: String) -> AssetKind? {
        switch FileNames.ending(name) {
        case ".mp4", ".webm": .video
        case ".ogg", ".at9", ".wav": .sound
        case ".png", ".jpg", ".jpeg", ".dds": .picture
        case ".ttf", ".otf": .font
        default: nil
        }
    }

    /// All assets below a folder, videos first, then sounds, pictures and fonts.
    static func find(_ folder: StorageFolder, _ operation: Operation) throws -> [GameAsset] {
        try operation.begin(t("Searching {0}", folder.name))
        var found: [GameAsset] = []
        try folder.visit(operation) { path, entry in
            guard let kind = kindOf(entry.name), let file = entry as? StorageFile else { return true }
            found.append(GameAsset(file: file, path: path, kind: kind, size: file.size))
            if found.count % 500 == 0 { try operation.begin(t(found.count, "{0} file found", "{0} files found", found.count)) }
            return true
        }
        return found.sortedBy { $0.path.uppercased() }.sortedBy(\.kind.rawValue)
    }

    /// Text for a folder without assets.
    static func emptyText(_ folder: StorageFolder) -> String { t("{0} contains no videos, sounds, pictures or fonts that can be shown.", folder.name) }

    /// All files and every kind that has files.
    static func filters(_ assets: [GameAsset]) -> [AssetFilter] {
        let kinds = AssetKind.allCases.map { kind in AssetFilter(name: kind.label, kind: kind, count: assets.filter { $0.kind == kind }.count) }
        return [AssetFilter(name: t("All"), kind: nil, count: assets.count)] + kinds.filter { $0.count > 0 }
    }

    /// Assets of one kind, or of all kinds, whose path contains a text.
    static func filter(_ assets: [GameAsset], _ kind: AssetKind?, _ search: String) -> [GameAsset] {
        let text = search.trim()
        return assets.filter { (kind == nil || $0.kind == kind) && $0.path.containsIgnoreCase(text) }
    }

    /// Size of a picture, and the pixels of a texture.
    /// - Parameter maxSide: Longest side for the page. To save a texture as PNG, take Int.max.
    static func readPicture(_ asset: GameAsset, maxSide: Int = 1920) throws -> AssetPicture {
        if asset.size > maxPicture { throw UserException(t("The picture is too large to be shown.")) }
        return try use(asset.file.open()) { source in
            let header = try source.readUpTo(0, maxHeader)
            if !DdsImage.isDds(header) { return AssetPicture(size: try Pictures.sizeOf(header), texture: nil) }
            let picture = try DdsImage.decode(source.size <= header.count ? header : source.readUpTo(0, maxTexture))
            return AssetPicture(size: PictureSize(width: picture.width, height: picture.height), texture: maxSide == .max ? picture : picture.smaller(maxSide))
        }
    }
}
