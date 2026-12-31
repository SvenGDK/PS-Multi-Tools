import SwiftUI

/// What the pages show of a package or game: its picture, title and the most important facts.
struct GameHead {
    let title: String
    /// Title ID or content ID.
    let ids: String
    /// Short facts such as "Game", "Europe" and the size.
    let tags: [String]
    let icon: [UInt8]?
}

/// What a page knows of a package before the start.
struct PackageCard {
    let head: GameHead
    /// Something that the user should know, for example that the file is incomplete.
    var warning: String?
    /// True when the package needs a passcode or a key that the app does not have.
    var isLocked = false
}

/// Reads the card of a package. Runs on a worker thread.
/// - Parameter more: More tags that only the tool knows.
func cardOf(_ chosen: ChosenPackage, isLocked: Bool = false, more: [String] = []) throws -> PackageCard {
    try chosen.read { file, neighbours in try cardOf(file, neighbours, describeParts(chosen), isLocked: isLocked, more: more) }
}

/// - Parameter size: The size in words, with the number of parts.
func cardOf(_ file: StorageFile, _ neighbours: StorageFolder?, _ size: String, isLocked: Bool = false, more: [String] = []) throws -> PackageCard {
    try use(PackageInfo.open(file, FileInspector.identify(file), folder: neighbours)) { info in
        let tags = [info.consoleName, t(info.kind), t(info.format), t(info.region), size] + more
        let head = GameHead(title: info.title, ids: info.contentId.nilIfEmpty ?? info.titleId, tags: tags, icon: try info.readIcon())
        return PackageCard(head: head, warning: info.warning ?? (info.files.isEmpty ? info.filesProblem : nil), isLocked: isLocked)
    }
}

/// Reads the card of a folder with a game. Runs on a worker thread.
func cardOf(_ folder: StorageFolder) throws -> PackageCard {
    try use(PackageInfo.open(folder, FileInspector.identify(folder))) { info in
        let head = GameHead(title: info.title, ids: info.contentId.nilIfEmpty ?? info.titleId, tags: [info.consoleName, t(info.kind), t(info.region)], icon: try info.readIcon())
        return PackageCard(head: head, warning: info.warning)
    }
}

/// The card with picture, title and facts of a package or game. More content of the page can follow below them.
struct GameCard<Content: View>: View {
    private let head: GameHead
    private let fallback: AppIcon
    private let content: Content

    /// - Parameter fallback: The symbol for a game without a picture.
    init(_ head: GameHead, fallback: AppIcon = .package, @ViewBuilder content: () -> Content = { EmptyView() }) {
        self.head = head
        self.fallback = fallback
        self.content = content()
    }

    var body: some View {
        AppCard {
            HStack(spacing: 14) {
                PackageIcon(head.icon, fallback, size: 72)
                Text(Texts.inOrder(head.title)).font(.headline).foregroundStyle(palette.fg).lineLimit(5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            Tags(head.tags)
            // The IDs are long. Beside the icon they would break in the middle.
            if !head.ids.isEmpty { Hint(head.ids).textSelection(.enabled) }
            content
        }
    }
}

/// The icon of a package. Icons are square on newer consoles and wide on PS3 and PSP.
struct PackageIcon: View {
    private let data: [UInt8]?
    private let fallback: AppIcon
    private let size: CGFloat

    init(_ data: [UInt8]?, _ fallback: AppIcon, size: CGFloat) {
        self.data = data
        self.fallback = fallback
        self.size = size
    }

    var body: some View {
        if data == nil {
            IconPlate(fallback, palette.accentText, palette.accentSoft, size: size)
        } else {
            DecodedPicture(data, size: 400) { picture in
                if let picture, Double(picture.width) >= Double(picture.height) * 1.3 {
                    Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFit().frame(width: size * 1.4).clipShape(.rect(cornerRadius: 8))
                } else {
                    SquareIcon(picture: picture, fallback: fallback, size: size)
                }
            }
        }
    }
}

/// Short facts next to each other. Empty ones are left out.
struct Tags: View {
    private let tags: [String]

    init(_ tags: [String]) { self.tags = tags.filter { !$0.isEmpty } }

    var body: some View {
        if !tags.isEmpty {
            FlowRow(spacing: 6) {
                ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                    Text(Texts.inOrder(tag))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.fgDim)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(palette.bgSunken, in: .rect(cornerRadius: 8))
                }
            }
        }
    }
}

/// Something that the user should know before the start.
struct WarningNotice<Content: View>: View {
    private let text: String
    private let content: Content

    init(_ text: String, @ViewBuilder content: () -> Content = { EmptyView() }) {
        self.text = text
        self.content = content()
    }

    var body: some View { Notice(text, .triangleExclamationPoint, palette.warn, palette.warnSoft) { content } }
}

/// Something that helps the user, without any problem.
struct InfoNotice<Content: View>: View {
    private let text: String
    private let content: Content

    init(_ text: String, @ViewBuilder content: () -> Content = { EmptyView() }) {
        self.text = text
        self.content = content()
    }

    var body: some View { Notice(text, .info, palette.accentText, palette.accentSoft) { content } }
}
