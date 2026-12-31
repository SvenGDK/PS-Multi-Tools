import SwiftUI

/// Copies the screenshots and videos of a PS4 or PS5 to the device.
@MainActor @Observable
final class CapturesTool: Tool {
    enum Kind: CaseIterable { case all, screenshots, videos }

    private nonisolated static let convertsKey = "captures.converts"

    let console = ConsoleState(.ps5, .ps4, port: .ftp)
    /// Nil before the list was read.
    private(set) var captures: [Capture]?
    private(set) var kind = Kind.all
    /// Title ID of the shown game, nil for all.
    private(set) var game: String?
    /// Always a part of ``shown``, because every change of the filters ends the selection.
    private(set) var selected: Set<Capture> = []
    private(set) var converts = AppHost.shared.settings.value(convertsKey) != "false"
    private(set) var previews: CapturePreviews?
    /// Counts how often the page came to the screen. Tiles without a picture try it again then.
    private(set) var visits = 0
    private var names: [String: String] = [:]

    override var page: AnyView { AnyView(CapturesPage(tool: self)) }

    override func onShown() { visits += 1 }

    override func onHidden() { previews?.close() }

    var shown: [Capture] { (captures ?? []).filter { (kind == .all || $0.isVideo == (kind == .videos)) && (game == nil || $0.titleId == game) } }

    func choose(_ value: Kind) {
        kind = value
        selected = []
    }

    func choose(game value: String?) {
        game = value
        selected = []
    }

    func select(_ captures: [Capture]) { selected = Set(captures) }

    func toggle(_ capture: Capture) { if selected.remove(capture) == nil { selected.insert(capture) } }

    func setConverts(_ value: Bool) {
        converts = value
        AppHost.shared.settings.setValue(Self.convertsKey, String(value))
    }

    func read() async {
        guard isFree(), let address = console.require()?.ftp else { return }
        let found = await load(t("Reading the file list"), kind: .console) { operation in
            try operation.guarded(ConsoleFtp.connectToAny(address, operation)) { ftp in
                let list = try ConsoleCaptures.list(ftp, operation)
                try operation.begin(t("Reading the names of the games"))
                return (list, try ConsoleCaptures.names(ftp, list.map(\.titleId), operation))
            }
        }
        guard let (list, names) = found else { return }
        previews?.close()
        previews = CapturePreviews(address)
        captures = list
        self.names = names
        kind = .all
        game = nil
        selected = []
    }

    /// The user has chosen another console.
    func forget() {
        if captures == nil { return }
        previews?.close()
        captures = nil
        selected = []
        result = nil
    }

    /// Copies the selected captures, or all that the filters show.
    func copy(shares: Bool) {
        guard isFree(), let address = console.require()?.ftp else { return }
        let shown = shown, names = names, converts = converts, output = AppHost.shared.output
        let marked = shown.filter(selected.contains)
        let chosen = marked.isEmpty ? shown : marked
        let save: @MainActor ([StorageFile], Int) -> Void = { [weak self] in self?.savePhotos($0, others: $1) }
        launch { [self] in
            let files = Atomic<[StorageFile]>([])
            let end = await perform(t("Copying screenshots and videos"), kind: .console) { operation in
                let target = try output.open().folder("Captures")
                let copy = try operation.guarded(ConsoleFtp.connectToAny(address, operation)) { ftp in
                    try ConsoleCaptures.copy(ftp, chosen, target, operation, { Self.nameOf($0.titleId, names) }, converts ? { picture in try autoreleasepool { try SystemPictures.toJpg(picture) } } : nil)
                }
                files.value = copy.files
                return Self.resultOf(copy, copy.files.filter(PhotoLibrary.takes), save)
            }
            if end != nil && shares && !files.value.isEmpty { FileActions.share(files.value) }
        }
    }

    /// - Parameter photos: The files that iOS can put into the photo library.
    private nonisolated static func resultOf(_ copy: CaptureCopy, _ photos: [StorageFile], _ save: @escaping @MainActor ([StorageFile], Int) -> Void) -> ToolResult {
        var texts: [String] = []
        if copy.copied > 0 { texts.append(t(copy.copied, "The folder has {0} new file.", "The folder has {0} new files.", copy.copied)) }
        if copy.existing > 0 { texts.append(t(copy.existing, "{0} file was in the folder already.", "{0} files were in the folder already.", copy.existing)) }
        if !copy.failures.isEmpty {
            let failed = Texts.firstOf(copy.failures.map { RemotePath.nameOf($0.path) })
            texts.append(t(copy.failures.count, "{0} file could not be copied: {1}. The log shows the reason.", "{0} files could not be copied: {1}. The log shows the reasons.", copy.failures.count, failed))
        }
        let others = copy.files.count - photos.count
        let actions = photos.isEmpty ? [] : [ResultAction(label: t("Save to Photos"), icon: .images) { save(photos, others) }]
        return ToolResult(Texts.sentences(texts), state: copy.failures.isEmpty ? .good : .warning, files: copy.files, actions: actions)
    }

    /// Adds copied files to the photo library.
    /// - Parameter others: The number of copied files that iOS cannot put into the library.
    private func savePhotos(_ files: [StorageFile], others: Int) {
        guard isFree() else { return }
        launch { [self] in
            if await !PhotoLibrary.isAllowed() {
                let text = t("iOS does not allow the app to add pictures and videos to your photo library. Open the settings of the app, tap Photos and allow it.")
                if await AppHost.shared.dialogs.confirm(t("Save to Photos"), text, t("Settings")) { FileActions.browse(UIApplication.openSettingsURLString) }
                return
            }
            await perform(t("Save to Photos")) { operation in
                var failed: [String] = []
                for (i, file) in files.enumerated() {
                    try operation.report(i, files.count, text: t("{0} ({1} of {2})", file.name, i + 1, files.count))
                    do {
                        try PhotoLibrary.add(file)
                    } catch {
                        failed.append(file.name)
                        operation.log(Texts.titled(file.name, describe(error)))
                    }
                }
                try operation.report(1, 1)
                let count = files.count - failed.count
                let done = count == 0 ? nil : t(count, "{0} file was saved in Photos.", "{0} files were saved in Photos.", count)
                let left = failed.isEmpty ? nil : t(
                    failed.count, "{0} file could not be saved in Photos: {1}. The log shows the reason.", "{0} files could not be saved in Photos: {1}. The log shows the reasons.", failed.count, Texts.firstOf(failed)
                )
                let only = others == 0 ? nil : t(
                    others, "{0} file is only in the folder, because Photos does not support its format.", "{0} files are only in the folder, because Photos does not support their format.", others
                )
                return ToolResult(Texts.sentences(done, left, only), state: failed.isEmpty ? .good : count == 0 ? .bad : .warning, files: files)
            }
        }
    }

    /// Name of the game, its ID when the console has no name, or "Other" for pictures of the menus.
    func nameOf(_ titleId: String) -> String { Self.nameOf(titleId, names) }

    private nonisolated static func nameOf(_ titleId: String, _ names: [String: String]) -> String { titleId.isEmpty ? t("Other") : names[titleId] ?? titleId }
}

/// Loads the small pictures over a connection of its own and remembers the last ones.
@MainActor
final class CapturePreviews {
    private nonisolated static let width = 480
    private static let memory = 64 << 20

    /// The connection. Only one thread at a time reads from it, but the page can close it at any moment.
    private final class Reader: @unchecked Sendable {
        private struct State {
            let operation = Operation()
            var ftp: ConsoleFtp?
        }

        private let address: FtpAddress
        private let state = Atomic(State())

        init(_ address: FtpAddress) { self.address = address }

        /// The next picture opens a new connection.
        func close() {
            let old = state.run { state in
                defer { state = State() }
                return state
            }
            DispatchQueue.global().async {
                old.operation.cancel()
                old.ftp?.close()
            }
        }

        /// Nil when the console has no small picture.
        func read(_ capture: Capture) throws -> CGImage? {
            let (operation, known) = state.run { ($0.operation, $0.ftp) }
            let ftp = try known ?? connect(operation)
            let data = try operation.watch(ftp) { try ConsoleCaptures.preview($0, capture, operation) }
            return data.flatMap { data in autoreleasepool { SystemPictures.decode(data, CapturePreviews.width) } }
        }

        private func connect(_ operation: Operation) throws -> ConsoleFtp {
            let ftp = try ConsoleFtp.connectToAny(address, operation)
            let isWanted = state.run { state in
                if state.operation === operation { state.ftp = ftp }
                return state.operation === operation
            }
            if isWanted { return ftp }
            ftp.close()
            throw CancellationException()
        }
    }

    private let reader: Reader
    private let cache = NSCache<NSString, CGImage>()
    private var missing: Set<String> = []
    private var isBusy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ address: FtpAddress) {
        reader = Reader(address)
        cache.totalCostLimit = Self.memory
    }

    func cached(_ capture: Capture) -> CGImage? { cache.object(forKey: capture.path as NSString) }

    /// One picture comes after the other. Tiles that scroll out of sight before their turn need none any more.
    func load(_ capture: Capture) async -> CGImage? {
        if isBusy { await withCheckedContinuation { waiting.append($0) } }
        isBusy = true
        defer { if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() } }
        if let known = cached(capture) { return known }
        if Task.isCancelled || missing.contains(capture.path) { return nil }
        let reader = reader
        do {
            guard let picture = try await inBackgroundThrowing({ try reader.read(capture) }) else {
                missing.insert(capture.path)
                return nil
            }
            cache.setObject(picture, forKey: capture.path as NSString, cost: picture.bytesPerRow * picture.height)
            return picture
        } catch is CancellationException {
            return nil
        } catch {
            // The tile keeps its symbol. Copying works without the small pictures.
            missing.insert(capture.path)
            return nil
        }
    }

    func close() { reader.close() }
}

private struct CapturesPage: View {
    let tool: CapturesTool

    var body: some View {
        let shown = tool.shown
        let hasAll = tool.selected.count == shown.count
        PageFrame(tool.info.name) {
            CapturesContent(tool: tool, shown: shown).safeAreaInset(edge: .bottom, spacing: 0) { if !shown.isEmpty { CopyBar(tool: tool, shown: shown) } }
        } actions: {
            if !shown.isEmpty { BarAction(hasAll ? .x : .listChecks, hasAll ? t("Select none") : t("Select all")) { tool.select(hasAll ? [] : shown) } }
        }
    }
}

private struct CapturesContent: View {
    let tool: CapturesTool
    let shown: [Capture]
    @State private var isPanelVisible = true

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.gap) {
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        Hint(tool.info.summary)
                        if tool.captures == nil {
                            AppCard { Connection(tool: tool, wasRead: false) }
                        } else {
                            ExpandCard(ConsoleInfo.of(tool.console.console).name, summary: tool.console.host) { Connection(tool: tool, wasRead: true) }
                        }
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 0).id("panel")
                            JobPanel(tool: tool)
                        }
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).maxY > 40 } action: { isPanelVisible = $0 }
                        if let all = tool.captures { if all.isEmpty { EmptyState(.images, t("This console has no screenshots and no videos.")) } else { Filters(tool: tool, all: all) } }
                    }
                    .frame(maxWidth: Metrics.column, alignment: .leading)
                    if !shown.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10, alignment: .top)], spacing: Metrics.gap) {
                            ForEach(shown, id: \.path) { capture in
                                CaptureTile(capture: capture, title: tool.nameOf(capture.titleId), isSelected: tool.selected.contains(capture), previews: tool.previews, visit: tool.visits) { tool.toggle(capture) }
                            }
                        }
                    }
                }
                .padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: Metrics.edge))
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await tool.read() }
            .onChange(of: tool.job?.id) { if tool.isBusy { show(reader) } }
            .onChange(of: tool.result?.id) {
                guard let result = tool.result, !result.isEmpty else { return }
                // Progress and result stand above the pictures. Somebody who looks at the pictures stays there.
                if isPanelVisible { show(reader) } else { AppHost.shared.toast(result.message, t("Show")) { show(reader) } }
            }
        }
    }

    private func show(_ reader: ScrollViewProxy) {
        Keyboard.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo("panel", anchor: .top) } }
    }
}

private struct Connection: View {
    let tool: CapturesTool
    let wasRead: Bool

    var body: some View {
        ConsoleField(state: tool.console, enabled: !tool.isBusy) { tool.forget() }
        if !wasRead { Hint(t("Start an FTP server on the console, for example GoldHEN, etaHEN or the ftpsrv payload. The files on the console stay as they are.")) }
        PrimaryButton(wasRead ? t("Read again") : t("Read the list"), icon: wasRead ? .refreshCw : .images, enabled: !tool.isBusy, isWide: true) { tool.launch { await tool.read() } }
    }
}

private struct Filters: View {
    let tool: CapturesTool
    let all: [Capture]

    var body: some View {
        let videos = all.count(where: \.isVideo)
        let games = Dictionary(grouping: all, by: \.titleId).mapValues(\.count)
        VStack(alignment: .leading, spacing: 10) {
            if videos > 0 && videos < all.count {
                ChipChoice(selected: Binding { tool.kind } set: { tool.choose($0) }, choices: CapturesTool.Kind.allCases) { kind in
                    switch kind {
                    case .all: "\(t("All")) (\(all.count))"
                    case .screenshots: "\(t("Screenshots")) (\(all.count - videos))"
                    case .videos: "\(t("Videos")) (\(videos))"
                    }
                }
            }
            if games.count > 1 {
                let ids: [String?] = [nil] + Array(games.keys).sortedBy { tool.nameOf($0).lowercased() }
                ChoiceInput(t("Game"), selected: Binding { tool.game } set: { tool.choose(game: $0) }, choices: ids) { id in id.map { "\(tool.nameOf($0)) (\(games[$0] ?? 0))" } ?? t("All games") }
            }
            if all.contains(where: \.isHdr) {
                SwitchRow(
                    t("Save HDR screenshots as JPG"), isOn: Binding { tool.converts } set: { tool.setConverts($0) },
                    help: t("The PS5 saves HDR screenshots as JPEG XR files, which most programs cannot open."), enabled: !tool.isBusy
                )
            }
        }
    }
}

private struct CaptureTile: View {
    let capture: Capture
    let title: String
    let isSelected: Bool
    let previews: CapturePreviews?
    let visit: Int
    let onTap: () -> Void
    @State private var picture: CGImage?

    /// The tile asks for its picture again when one of these values changes.
    private struct Request: Equatable {
        let source: ObjectIdentifier?
        let visit: Int
    }

    private var date: String { FileDates.of(Int(capture.taken.timeIntervalSince1970 * 1000)) }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 5) {
                frame
                VStack(alignment: .leading, spacing: 1) {
                    Text(Texts.inOrder(title)).font(.subheadline).foregroundStyle(palette.fg).lineLimit(1)
                    Hint(date, maxLines: 1)
                }
                .padding(.horizontal, 2)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Texts.listOf([capture.isVideo ? t("Video") : nil, title, date]))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: Request(source: previews.map(ObjectIdentifier.init), visit: visit)) {
            if picture == nil, let loaded = await previews?.load(capture) { picture = loaded }
        }
    }

    private var frame: some View {
        // A picture that was on the screen a moment ago is there at once.
        let image = picture ?? previews?.cached(capture)
        return Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } else { IconView(capture.isVideo ? .film : .image, size: 30).foregroundStyle(palette.fgMuted) }
            }
            .background(palette.bgControl)
            .overlay(alignment: .bottomLeading) {
                if capture.isVideo { badge { IconView(.play, size: 12) } } else if capture.isHdr { badge { Text("HDR").font(.caption2.weight(.semibold)) } }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected { IconView(.check, size: 16).foregroundStyle(palette.fgOnAccent).frame(width: 26, height: 26).background(palette.accent, in: .circle).padding(6) }
            }
            .clipShape(.rect(cornerRadius: 12))
            .overlay { if isSelected { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.accent, lineWidth: 2.5) } }
    }

    private func badge(@ViewBuilder _ content: () -> some View) -> some View {
        content().foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 4).background(.black.opacity(0.7), in: .rect(cornerRadius: 6)).padding(6)
    }
}

/// The main action stays at the lower edge, because the list of pictures can be long.
private struct CopyBar: View {
    let tool: CapturesTool
    let shown: [Capture]

    var body: some View {
        let chosen = tool.selected.isEmpty ? shown : Array(tool.selected)
        let size = ByteSize.format(chosen.reduce(0) { $0 + $1.size })
        HStack(spacing: 6) {
            PrimaryButton(t(chosen.count, "Copy {0} file ({1})", "Copy {0} files ({1})", chosen.count, size), icon: .download, enabled: !tool.isBusy, isWide: true) { tool.copy(shares: false) }
            IconAction(.share2, t("Copy and share"), enabled: !tool.isBusy && !tool.selected.isEmpty) { tool.copy(shares: true) }
        }
        .frame(maxWidth: Metrics.column)
        .padding(.horizontal, Metrics.edge)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background { palette.solid.overlay(palette.bgCard).ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) { RowDivider() }
    }
}
