import SwiftUI

/// One way to save a file, for example "Save as PNG".
struct MediaSave: Identifiable {
    let label: String
    let run: () -> Void

    var id: String { label }
}

/// The files of a folder or resource file with their filter, the chosen ones and the open one. It belongs to a tool, so nothing changes when the user turns the
/// device.
@MainActor @Observable
final class MediaBrowser {
    @ObservationIgnored let player = Player()
    @ObservationIgnored let thumbnails = Thumbnails()

    private(set) var items: [MediaItem] = []
    /// The kinds with their number of files.
    private(set) var kinds: [(kind: MediaKind, count: Int)] = []
    /// The files that match the filter.
    private(set) var shown: [MediaItem] = []
    /// The chosen files that the user can see. Files that the filter hides stay chosen, but nothing happens to them.
    private(set) var chosen: [MediaItem] = []
    /// True while a tap chooses a file instead of opening it.
    private(set) var isSelecting = false
    private var selected = Set<MediaItem>()
    /// Changes with every new list. It starts at its upper end then.
    private(set) var version = 0

    /// Nil shows files of all kinds.
    var kind: MediaKind? { didSet { filter() } }
    var search = "" { didSet { filter() } }

    /// The file in the viewer or beside the list.
    private(set) var current: MediaItem?
    /// True when the open file fills the screen. Narrow pages have no other place for it.
    var isFullScreen = false { didSet { if isFullScreen && !oldValue { viewers += 1 } } }
    /// Counts how often the viewer was opened. When the user opens it again while it is still closing, iOS would show the old one, which loads nothing any more.
    private(set) var viewers = 0
    /// Width and height of the pictures that were open already.
    private var pictureSizes: [String: String] = [:]

    func show(_ files: [MediaItem]) {
        close()
        thumbnails.clear()
        pictureSizes = [:]
        items = files
        kinds = MediaKind.allCases.map { kind in (kind, files.filter { $0.kind == kind }.count) }.filter { $0.count > 0 }
        selected = []
        isSelecting = false
        if !kinds.contains(where: { $0.kind == kind }) { kind = nil }
        search = ""
        version += 1
    }

    private func filter() {
        let text = search.trim().lowercased(), kind = kind
        shown = items.filter { (kind == nil || $0.kind == kind) && (text.isEmpty || $0.searchText.contains(text)) }
        choose()
    }

    private func choose() { chosen = selected.isEmpty ? [] : shown.filter { selected.contains($0) } }

    func isSelected(_ item: MediaItem) -> Bool { selected.contains(item) }

    /// Chooses a file, or takes the choice back.
    func select(_ item: MediaItem) {
        if selected.remove(item) == nil { selected.insert(item) }
        isSelecting = true
        choose()
    }

    func startSelecting() { isSelecting = true }

    func selectAll() {
        selected = Set(shown)
        choose()
    }

    func selectNone() {
        selected = []
        isSelecting = false
        choose()
    }

    /// Opens a file. A tap on the open sound or video stops it or goes on.
    func open(_ item: MediaItem) {
        if item === current {
            if item.playable != nil { player.toggle() }
            return
        }
        // Narrow pages open a new viewer for the first file.
        if current == nil { viewers += 1 }
        current = item
        if let playable = item.playable { player.open(playable, plays: true) } else { player.close() }
    }

    /// Opens the next file after a swipe. It only plays when the one before has played.
    func move(_ item: MediaItem) {
        if item === current { return }
        let plays = player.isPlaying
        current = item
        if let playable = item.playable { player.open(playable, plays: plays) } else { player.close() }
    }

    func close() {
        current = nil
        isFullScreen = false
        player.close()
    }

    func setPictureSize(_ item: MediaItem, _ text: String) { if pictureSizes[item.key] != text { pictureSizes[item.key] = text } }

    /// Size of the picture and of the file.
    func detailOf(_ item: MediaItem) -> String { Texts.listOf([pictureSizes[item.key], ByteSize.format(item.size)]) }
}

/// The files of a tool: a list, on wide pages with the open file beside it, and the viewer.
struct MediaPage<Header: View>: View {
    private let tool: MediaTool
    private let saveLabel: String
    private let header: Header
    /// The cards of a job stand above the files. After a long way down the list the user only sees a message.
    @State private var isHeaderVisible = true
    /// The file that was open in the viewer.
    @State private var last: MediaItem?
    /// The number of the viewer on the screen.
    @State private var viewer = 0
    @Environment(\.pageWidth) private var width

    /// - Parameter header: What stands above the files.
    init(_ tool: MediaTool, saveLabel: String, @ViewBuilder header: () -> Header) {
        self.tool = tool
        self.saveLabel = saveLabel
        self.header = header()
    }

    var body: some View {
        let browser = tool.browser
        let isWide = width >= Metrics.widePage
        // iOS tells the end of a viewer only after its animation, also when the app has closed it. If the user has opened the next file by then, that one has to stay.
        let isCovered = Binding { browser.current != nil && (browser.isFullScreen || !isWide) } set: { if !$0 && viewer == browser.viewers { close(isWide) } }
        HStack(spacing: 0) {
            grid(isWide)
            if isWide { MediaPane(tool: tool).frame(width: min(max(width * 0.45, 300), 560)).padding(EdgeInsets(top: 6, leading: 0, bottom: 12, trailing: Metrics.edge)) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if browser.isSelecting { MediaSelectionBar(tool: tool, saveLabel: saveLabel) } }
        .cover(isPresented: isCovered) { MediaViewer(tool: tool) { close(isWide) }.id(browser.viewers).onAppear { viewer = browser.viewers } }
        .sensoryFeedback(.selection, trigger: browser.chosen.count)
    }

    private func close(_ isWide: Bool) {
        last = tool.browser.current
        if isWide { tool.browser.isFullScreen = false } else { tool.browser.close() }
    }

    private func grid(_ isWide: Bool) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: Metrics.gap) { header }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).maxY > 0 } action: { isHeaderVisible = $0 }
                    MediaGrid(tool: tool) { item in
                        Keyboard.close()
                        tool.browser.open(item)
                        if !isWide { tool.browser.isFullScreen = true }
                    }
                }
                .padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: isWide ? Metrics.gap : Metrics.edge))
            }
            .scrollDismissesKeyboard(.interactively)
            .id(tool.browser.version)
            .overlay(alignment: .bottom) { if !isHeaderVisible { JobMessage(tool: tool) } }
            // The list moves to the file that was the last one in the viewer.
            .onChange(of: last) { if let last { reader.scrollTo(last.key) } }
        }
    }
}

private struct MediaGrid: View {
    let tool: MediaTool
    let onOpen: (MediaItem) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let browser = tool.browser
        if browser.shown.isEmpty && !browser.items.isEmpty { Hint(t("Nothing matches the filter.")).padding(.vertical, 12) }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 150 : 100), spacing: 10, alignment: .top)], spacing: 12) {
            ForEach(browser.shown, id: \.key) { MediaTile(tool: tool, item: $0, onOpen: onOpen) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-files")
    }
}

/// Search and filter by kind.
struct MediaFilter: View {
    let browser: MediaBrowser
    let placeholder: String
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        @Bindable var browser = browser
        SearchInput(text: $browser.search, placeholder: placeholder)
        if browser.kinds.count > 1 {
            // On devices that lie on their side, the kinds stay in one line to leave room for the files.
            if height == .compact { ChipLine { chips }.padding(.horizontal, -Metrics.edge) } else { FlowRow { chips } }
        }
    }

    @ViewBuilder
    private var chips: some View {
        Chip("\(t("All")) (\(browser.items.count))", isSelected: browser.kind == nil) { browser.kind = nil }
        ForEach(browser.kinds, id: \.kind) { item in Chip("\(item.kind.label) (\(item.count))", isSelected: browser.kind == item.kind) { browser.kind = item.kind } }
    }
}

private struct MediaTile: View {
    private static let corner: CGFloat = 10
    let tool: MediaTool
    let item: MediaItem
    let onOpen: (MediaItem) -> Void
    @State private var picture: CGImage?

    init(tool: MediaTool, item: MediaItem, onOpen: @escaping (MediaItem) -> Void) {
        self.tool = tool
        self.item = item
        self.onOpen = onOpen
        _picture = State(initialValue: tool.browser.thumbnails.find(item))
    }

    var body: some View {
        let browser = tool.browser
        let isSelected = browser.isSelected(item)
        Button { if browser.isSelecting { browser.select(item) } else { onOpen(item) } } label: {
            VStack(alignment: .leading, spacing: 4) {
                square(isMarked: isSelected || item === browser.current)
                    .overlay(alignment: .topTrailing) { if browser.isSelecting { TileCheck(isOn: isSelected).padding(6) } }
                VStack(alignment: .leading, spacing: 0) {
                    Text(Texts.inOrder(item.name)).font(.caption).foregroundStyle(palette.fg).lineLimit(1).truncationMode(.middle)
                    Text(ByteSize.format(item.size)).font(.caption2).foregroundStyle(palette.fgMuted).lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { MediaMenu(tool: tool, item: item) }
        .accessibilityLabel(item.name)
        .accessibilityValue(Texts.listOf([item.view.label, ByteSize.format(item.size)]))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: item.key) { if picture == nil { picture = await browser.thumbnails.load(item) } }
    }

    private func square(isMarked: Bool) -> some View {
        MediaColors.ground(item.view == .picture ? picture : nil, palette)
            .aspectRatio(1, contentMode: .fit)
            .overlay { content }
            .overlay { if item.view == .video && picture != nil { IconView(.play, size: 18).foregroundStyle(.white).frame(width: 34, height: 34).background(.black.opacity(0.6), in: .circle) } }
            .clipShape(.rect(cornerRadius: Self.corner))
            .overlay { RoundedRectangle(cornerRadius: Self.corner).strokeBorder(isMarked ? palette.accent : palette.line, lineWidth: isMarked ? 2.5 : 1) }
    }

    @ViewBuilder
    private var content: some View {
        if let picture {
            let image = Image(decorative: picture, scale: 1)
            if item.view == .font {
                image.renderingMode(.template).resizable().scaledToFit().foregroundStyle(palette.fg)
            } else if max(picture.width, picture.height) < 96 {
                // Tiny textures would be points on a screen with small pixels.
                GeometryReader { area in image.resizable().interpolation(.none).scaledToFit().frame(width: area.size.width / 2, height: area.size.height / 2).frame(maxWidth: .infinity, maxHeight: .infinity) }
            } else {
                image.resizable().interpolation(.medium).scaledToFit()
            }
        } else {
            IconView(item.view.icon, size: 30).foregroundStyle(palette.fgMuted)
        }
    }
}

private struct TileCheck: View {
    let isOn: Bool

    var body: some View {
        Circle().fill(isOn ? palette.accent : .black.opacity(0.35)).strokeBorder(.white, lineWidth: 1.5).frame(width: 24, height: 24)
            .overlay { if isOn { IconView(.check, size: 14).foregroundStyle(palette.fgOnAccent) } }
    }
}

/// What the user can do with one file, for a long press on its tile.
private struct MediaMenu: View {
    let tool: MediaTool
    let item: MediaItem

    var body: some View {
        let browser = tool.browser
        if !browser.isSelected(item) { Button { browser.select(item) } label: { Label { Text(t("Select")) } icon: { Image(icon: .check) } } }
        Button { tool.share([item]) } label: { Label { Text(t(mark("button", "Share"))) } icon: { Image(icon: .share2) } }
        ForEach(tool.savesOf(item)) { save in Button(action: save.run) { Label { Text(save.label) } icon: { Image(icon: .save) } } }
    }
}

/// How many files the user has chosen, and what to do with them.
private struct MediaSelectionBar: View {
    let tool: MediaTool
    let saveLabel: String

    var body: some View {
        let browser = tool.browser
        let chosen = browser.chosen
        let canStart = !chosen.isEmpty && !tool.isBusy
        MediaBar {
            IconAction(.x, t("Select none")) { browser.selectNone() }
            Text(t(chosen.count, "{0} selected", "{0} selected", chosen.count)).font(.subheadline).foregroundStyle(palette.fg).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if chosen.count < browser.shown.count { IconAction(.listChecks, t("Select all")) { browser.selectAll() } }
            IconAction(.share2, t(mark("button", "Share")), enabled: canStart) { tool.share(chosen) }
            PrimaryButton(saveLabel, icon: .save, enabled: canStart) { tool.save(chosen) }
        }
    }
}

enum MediaColors {
    /// The color behind a picture. Icons with transparent parts are white or black, so they need something in between.
    static func ground(_ picture: CGImage?, _ palette: Palette) -> Color { picture?.hasTransparency == true ? transparent : palette.bgControl }

    static let transparent = Color(.sRGB, red: 0x7B / 255, green: 0x85 / 255, blue: 0x94 / 255)
}

extension CGImage {
    /// True for a picture that can have transparent parts.
    var hasTransparency: Bool { ![.none, .noneSkipFirst, .noneSkipLast].contains(alphaInfo) }
}
