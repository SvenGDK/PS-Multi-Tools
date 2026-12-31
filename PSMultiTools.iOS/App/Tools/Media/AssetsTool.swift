import SwiftUI

/// Shows the videos, sounds, pictures and fonts of a game folder.
@Observable
final class AssetsTool: MediaTool {
    /// The files that the open window saves.
    struct Order: Identifiable {
        let id = UUID()
        let items: [MediaItem]
    }

    private static let folderName = "Game assets"
    private(set) var folder: StorageFolder?
    var order: Order?
    var toPng = true
    var toWave = true

    override var page: AnyView { AnyView(AssetsPage(tool: self)) }

    override var target: [String] { [Self.folderName, folder?.name ?? ""] }

    override func open(_ files: [StorageEntry]) {
        guard let folder = files.compactMap({ $0 as? StorageFolder }).first else { return }
        if isFree() { read(folder) }
    }

    func choose() { launch { if let folder = await AppHost.shared.pickers.folder(), self.isFree() { self.read(folder) } } }

    private func read(_ folder: StorageFolder) {
        launch {
            let found = await self.load(t("Searching {0}", folder.name)) { operation in
                let assets = try GameAssets.find(folder, operation)
                if assets.isEmpty { throw UserException(GameAssets.emptyText(folder)) }
                return assets.map(AssetItem.init)
            }
            guard let found else { return }
            self.folder = folder
            self.browser.show(found)
        }
    }

    override func save(_ items: [MediaItem]) { order = Order(items: items) }
}

private struct AssetsPage: View {
    @Bindable var tool: AssetsTool

    var body: some View {
        PageFrame(tool.info.name) {
            if let folder = tool.folder {
                MediaPage(tool, saveLabel: t("Save")) {
                    Hint(folder.location, maxLines: 2)
                    JobPanel(tool: tool)
                    MediaFilter(browser: tool.browser, placeholder: t("Filter by name or folder"))
                }
            } else {
                ScrollContent {
                    Hint(tool.info.summary)
                    EmptyState(.images, t("Choose a game folder"), t("Choose the folder of a decrypted PS5 or PS4 game.")) {
                        PrimaryButton(t("Choose folder"), icon: .folderOpen, enabled: !tool.isBusy) { tool.choose() }.padding(.top, 6)
                    }
                    JobPanel(tool: tool)
                }
            }
        } actions: {
            if tool.folder != nil {
                if !tool.browser.isSelecting { BarAction(.listChecks, t("Select")) { tool.browser.startSelecting() } }
                BarAction(.folderOpen, t("Choose folder")) { tool.choose() }.disabled(tool.isBusy)
            }
        }
        .window($tool.order) { AssetsSheet(tool: tool, items: $0.items) }
    }
}

private struct AssetsSheet: View {
    @Bindable var tool: AssetsTool
    let items: [MediaItem]

    var body: some View {
        MediaSheet(t("Save files")) {
            Hint(Texts.titled(t(items.count, "{0} file", "{0} files", items.count), Texts.firstOf(items.map(\.name), most: 3)))
            if items.contains(where: \.isTexture) { SwitchRow(t("Save textures as PNG"), isOn: $tool.toPng, help: t("Other apps cannot open DDS textures.")) }
            if items.contains(where: \.isAtrac9) { SwitchRow(t("Save AT9 sounds as WAV"), isOn: $tool.toWave, help: t("Other apps cannot play AT9 sounds.")) }
            OutputRow(enabled: !tool.isBusy)
            PrimaryButton(t("Save"), icon: .save, enabled: !tool.isBusy, isWide: true) {
                tool.order = nil
                tool.saveCopies(items, toPng: tool.toPng, toWave: tool.toWave)
            }
        }
    }
}

/// A file of a game folder.
private final class AssetItem: MediaItem, @unchecked Sendable {
    private let asset: GameAsset
    private let own: Playable?

    init(_ asset: GameAsset) {
        self.asset = asset
        let file = asset.file
        let isOgg = FileNames.ending(asset.name) == ".ogg"
        own = switch asset.kind {
        case .video: Playable(key: file.identity, name: asset.name, isVideo: true, samples: nil, address: { addressOf(file) })
        case .sound: Playable(key: file.identity, name: asset.name, isVideo: false, samples: isOgg ? nil : { try PcmReader.open(file) }, address: { addressOf(file) })
        default: nil
        }
        super.init(key: file.identity, path: asset.path, size: asset.size, kind: Self.kindOf(asset.kind))
    }

    private static func kindOf(_ kind: AssetKind) -> MediaKind {
        switch kind {
        case .video: .video
        case .sound: .sound
        case .picture: .picture
        case .font: .font
        }
    }

    override var file: StorageFile? { asset.file }

    override var playable: Playable? { own }

    override func open() throws -> RandomSource { try asset.file.open() }

    override func font() throws -> ShownFont { ShownFont(name: try FontSample.nameOf(asset.file), font: try FontPicture.read(asset.file)) }
}
