import CoreText
import SwiftUI

/// The groups of the filter, in their order.
enum MediaKind: Int, CaseIterable {
    case video, sound, picture, font, text, other

    var label: String {
        switch self {
        case .video: t("Videos")
        case .sound: t("Sounds")
        case .picture: t("Pictures")
        case .font: t("Fonts")
        case .text: t("Texts")
        case .other: t("Other files")
        }
    }

    var icon: AppIcon {
        switch self {
        case .video: .film
        case .sound: .fileMusic
        case .picture: .image
        case .font: .type
        case .text: .fileText
        case .other: .file
        }
    }
}

/// A picture in the size that the page needs. `width` and `height` are the ones of the file.
struct ShownPicture {
    let image: CGImage
    let width: Int
    let height: Int

    var sizeText: String { t("{0} x {1} pixels", width, height) }
}

/// A text, or a note why there is none.
struct ShownText {
    let text: String
    var note = ""
}

/// A font with its own name. Only the app can use it, iOS does not install it.
struct ShownFont {
    let name: String
    let font: CTFont
}

/// A file that the pages can show, from a folder or a resource file. The functions read the file, so they belong on a worker thread.
class MediaItem: Hashable, @unchecked Sendable {
    /// A small picture of a larger file takes so much time or memory that the app makes only one at a time.
    private static let heavy = 24 << 20

    let key: String
    /// Starts at the opened folder or resource file.
    let path: String
    let size: Int
    /// The group of the filter.
    let kind: MediaKind
    let name: String
    /// The end of the name with its point in lower case, such as ".dds".
    let ending: String
    /// The path in lower case. Games can have tens of thousands of files, so the search does not change it again and again.
    let searchText: String

    init(key: String, path: String, size: Int, kind: MediaKind) {
        self.key = key
        self.path = path
        self.size = size
        self.kind = kind
        name = path.substringAfterLast("/")
        ending = FileNames.ending(name)
        searchText = path.lowercased()
    }

    /// How the page shows the file. It differs from ``kind`` for files without preview.
    var view: MediaKind { kind }

    /// The file itself, nil when it is a part of another file.
    var file: StorageFile? { nil }

    /// For the player, nil when the file is no sound or video.
    var playable: Playable? { nil }

    func open() throws -> RandomSource { throw FileNotFoundException(path) }

    func font() throws -> ShownFont { throw UserException(t("This file is not a readable font.")) }

    func text() -> ShownText { ShownText(text: "", note: t("There is no preview for this kind of file.")) }

    final var isHeavy: Bool { view == .video || size > Self.heavy }

    /// True for textures, which other apps cannot open.
    final var isTexture: Bool { ending == ".dds" }

    /// True for sounds that other apps cannot play.
    final var isAtrac9: Bool { ending == ".at9" }

    /// The picture, or one picture of a video. Its longer side has about `side` pixels, or fewer when the file has not that many.
    final func picture(_ side: Int) throws -> ShownPicture {
        if view != .video { return try use(open()) { try PictureReader.read($0, side) } }
        guard let file else { throw UserException(t("There is no preview for this kind of file.")) }
        return try VideoStills.read(file, side)
    }

    static func == (a: MediaItem, b: MediaItem) -> Bool { a === b }

    final func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// Small pictures for the tiles. A tile asks for its picture when it becomes visible, and the last ones stay in the memory.
@MainActor
final class Thumbnails {
    private static let side = 300

    private final class Shown {
        let image: CGImage

        init(_ image: CGImage) { self.image = image }
    }

    private let readers = ReadQueue(4)
    private let heavyReader = ReadQueue(1)
    private let pictures = NSCache<NSString, Shown>()
    /// The files that have no picture.
    private var missing = Set<String>()

    init() { pictures.totalCostLimit = min(Int(ProcessInfo.processInfo.physicalMemory / 40), 128 << 20) }

    func clear() {
        pictures.removeAllObjects()
        missing = []
    }

    func find(_ item: MediaItem) -> CGImage? { pictures.object(forKey: item.key as NSString)?.image }

    /// Nil for a file without picture, and for a tile that is not visible any more before it was its turn.
    func load(_ item: MediaItem) async -> CGImage? {
        if let known = find(item) { return known }
        if missing.contains(item.key) || ![.picture, .video, .font].contains(item.view) { return nil }
        let result = await (item.isHeavy ? heavyReader : readers).run { () -> CGImage? in
            do {
                return try item.view == .font ? FontPicture.letters(item.font().font, Self.side) : item.picture(Self.side).image
            } catch {
                AppLog.info("Media", "No preview of \(item.path)", error)
                return nil
            }
        }
        guard let result else { return nil }
        if let image = result { pictures.setObject(Shown(image), forKey: item.key as NSString, cost: image.bytesPerRow * image.height) } else { missing.insert(item.key) }
        return result
    }
}

/// Reads fonts without installing them, and draws them.
enum FontPicture {
    private static let largest = 64 << 20
    private static let sample = "Aa"

    static func read(_ file: StorageFile) throws -> CTFont {
        let data = Data(try file.readAll(maxSize: largest))
        guard let first = (CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor])?.first else { throw UserException(t("This file is not a readable font.")) }
        return CTFontCreateWithFontDescriptor(first, 40, nil)
    }

    /// Two letters of a font. The page gives them its own color.
    static func letters(_ font: CTFont, _ side: Int) -> CGImage? {
        let size = CGFloat(side)
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var line = lineOf(font, size * 0.5)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil), widest = size * 0.8
        if width > widest { line = lineOf(font, size * 0.5 * widest / width) }
        let area = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        if area.isNull || area.isEmpty { return nil }
        context.textPosition = CGPoint(x: size / 2 - area.midX, y: size / 2 - area.midY)
        CTLineDraw(line, context)
        return context.makeImage()
    }

    private static func lineOf(_ font: CTFont, _ size: CGFloat) -> CTLine {
        let text = NSAttributedString(string: sample, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateCopyWithAttributes(font, size, nil, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
        ])
        return CTLineCreateWithAttributedString(text)
    }
}
