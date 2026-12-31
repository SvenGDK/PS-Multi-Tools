import SwiftUI

/// Plays AT9 and WAV sounds and saves AT9 sounds as WAV.
@Observable
final class SoundTool: Tool {
    /// A sound of the list. The row reads its format when it becomes visible.
    @MainActor @Observable
    final class Entry {
        @ObservationIgnored let file: StorageFile
        @ObservationIgnored let key: String
        /// The name tells it until the app has read the file.
        fileprivate(set) var isAtrac9: Bool
        fileprivate(set) var info: SoundInfo?
        fileprivate(set) var error: String?

        init(_ file: StorageFile) {
            self.file = file
            key = file.identity
            isAtrac9 = FileNames.ending(file.name) == ".at9"
        }

        fileprivate func toPlayable() -> Playable {
            let file = file
            return Playable(key: key, name: file.name, isVideo: false, samples: { try PcmReader.open(file) }, address: { addressOf(file) })
        }
    }

    /// The sounds that the open window converts.
    struct Conversion: Identifiable {
        let id = UUID()
        let entries: [Entry]
    }

    private static let repeats = "sound.repeats"
    private static let endings: Set<String> = [".at9", ".wav"]
    /// Folder for the WAV files below the output folder.
    private static let converted = "Converted"

    private(set) var sounds: [Entry] = []
    /// The AT9 sounds of the list. A game can have thousands, so the page does not count them again and again.
    private(set) var convertible: [Entry] = []
    var format = WaveFormat.pcm16
    var conversion: Conversion?
    @ObservationIgnored private(set) lazy var player = Player(onEnd: { [weak self] in self?.playNext() }, onFailed: { [weak self] in if self?.isAutomatic == true { self?.playNext() } })
    @ObservationIgnored private let readers = ReadQueue(2)
    /// True when a sound started by itself after the one before. The player skips damaged files then.
    @ObservationIgnored private var isAutomatic = false

    override init(_ info: ToolInfo) {
        super.init(info)
        player.repeat(AppHost.shared.settings.value(Self.repeats) == "true")
    }

    override var page: AnyView { AnyView(SoundPage(tool: self)) }

    /// The place of the open sound in the list.
    var index: Int? { sounds.firstIndex { $0.key == player.item?.key } }

    override func open(_ files: [StorageEntry]) { add(files.onlyFiles) }

    override func onHidden() { player.release() }

    private func add(_ files: [StorageFile]) {
        // An error from before says nothing about these files.
        if !isBusy && result?.state == .bad {
            result = nil
            log.clear()
        }
        var known = Set(sounds.map(\.key))
        let new = files.filter { known.insert($0.identity).inserted }.map(Entry.init)
        sounds += new
        convertible = sounds.filter(\.isAtrac9)
        guard let first = new.first ?? files.first.flatMap({ file in sounds.first { $0.key == file.identity } }) else { return }
        if !player.isPlaying { player.open(first.toPlayable()) }
    }

    func addFiles() { launch { self.add(await AppHost.shared.pickers.files()) } }

    func addFolder() {
        launch {
            guard let folder = await AppHost.shared.pickers.folder(), self.isFree() else { return }
            let found = await self.load(t("Searching {0}", folder.name)) { operation in
                var files: [StorageFile] = []
                try folder.visit(operation) { _, entry in
                    if let file = entry as? StorageFile, Self.endings.contains(FileNames.ending(file.name)) { files.append(file) }
                    return true
                }
                if files.isEmpty { throw UserException(t("There are no AT9 or WAV files in {0}.", folder.name)) }
                return files
            }
            if let found { self.add(found) }
        }
    }

    func remove(_ entry: Entry) {
        guard let at = sounds.firstIndex(where: { $0 === entry }) else { return }
        let isOpen = entry.key == player.item?.key
        sounds.remove(at: at)
        convertible.removeAll { $0 === entry }
        if !isOpen { return }
        if let next = sounds.at(min(at, sounds.count - 1)) { player.open(next.toPlayable()) } else { player.close() }
    }

    func clear() {
        player.close()
        sounds = []
        convertible = []
        result = nil
        log.clear()
    }

    func play(_ entry: Entry) {
        isAutomatic = false
        if entry.key == player.item?.key { player.toggle() } else { player.open(entry.toPlayable(), plays: true) }
    }

    /// Previous and next go on playing only when something plays already.
    func move(_ step: Int) {
        isAutomatic = false
        if let index, let next = sounds.at(index + step) { player.open(next.toPlayable(), plays: player.isPlaying) }
    }

    private func playNext() {
        guard let index, let next = sounds.at(index + 1) else { return }
        isAutomatic = true
        player.open(next.toPlayable(), plays: true)
    }

    func saveRepeat(_ isOn: Bool) { AppHost.shared.settings.setValue(Self.repeats, String(isOn)) }

    /// Reads the format of a sound for its row.
    func read(_ entry: Entry) async {
        if entry.info != nil || entry.error != nil { return }
        let file = entry.file
        guard let found = await readers.run({ Result { try SoundInfo.read(file) } }) else { return }
        switch found {
        case let .success(info):
            entry.info = info
            if info.isAtrac9 == entry.isAtrac9 { return }
            entry.isAtrac9 = info.isAtrac9
            convertible = sounds.filter(\.isAtrac9)
        case let .failure(error): entry.error = describe(error)
        }
    }

    func convert(_ entries: [Entry]) {
        let files = entries.map(\.file), format = format, output = AppHost.shared.output
        launch {
            await self.perform(t(files.count, "Saving {0} file", "Saving {0} files", files.count)) { operation in
                let folder = try output.open().folder(Self.converted)
                let names = FreeNames(folder)
                var saved: [StorageFile] = []
                try operation.begin(t("Creating the WAV file"))
                let failed = try MediaJobs.forEach(files, operation, name: \.name) { file, part in
                    saved.append(try SoundConverter.toWave(file, folder, part, format: format, name: names.next(SoundConverter.waveName(file.name))))
                }
                let text = files.count == 1 ? t("{0} was saved.", saved[0].name) : t(saved.count, "{0} file was converted.", "{0} files were converted.", saved.count)
                return MediaJobs.result(text, saved.count > MediaJobs.mostListed ? [folder] : saved, failed: failed)
            }
        }
    }
}

private struct SoundPage: View {
    @Bindable var tool: SoundTool

    var body: some View {
        PageFrame(tool.info.name) {
            if tool.sounds.isEmpty { SoundStart(tool: tool) } else { SoundList(tool: tool) }
        } actions: {
            if !tool.sounds.isEmpty {
                BarAction(.plus, t("Add files")) { tool.addFiles() }
                Menu {
                    Button { tool.addFolder() } label: { Label { Text(t("Add folder")) } icon: { Image(icon: .folderPlus) } }
                    Button { tool.clear() } label: { Label { Text(t("Clear the list")) } icon: { Image(icon: .x) } }
                } label: {
                    Image(icon: .ellipsisVertical)
                }
                .disabled(tool.isBusy)
                .accessibilityLabel(t("More options"))
            }
        }
        .window($tool.conversion) { ConvertSheet(tool: tool, entries: $0.entries) }
    }
}

private struct SoundStart: View {
    let tool: SoundTool

    var body: some View {
        ScrollContent {
            Hint(tool.info.summary)
            EmptyState(.fileMusic, t("Open AT9 or WAV files"), t("AT9 is the sound format of the PS Vita, PS4 and PS5. The file snd0.at9 of a game is its music on the home screen.")) {
                VStack(spacing: 10) {
                    PrimaryButton(t("Open files"), icon: .fileMusic, enabled: !tool.isBusy, isWide: true) { tool.addFiles() }
                    SecondaryButton(t("Open folder"), icon: .folderOpen, enabled: !tool.isBusy, isWide: true) { tool.addFolder() }
                }
                .frame(maxWidth: 320)
                .padding(.top, 6)
            }
            JobPanel(tool: tool)
        }
    }
}

/// The player with the list of sounds. Wide pages show them side by side.
private struct SoundList: View {
    private static let playerId = "player", panelId = "panel"
    let tool: SoundTool
    @State private var isPlayerVisible = true
    @Environment(\.pageWidth) private var width

    var body: some View {
        let isWide = width >= Metrics.widePage
        ScrollViewReader { reader in
            HStack(alignment: .top, spacing: 0) {
                if isWide {
                    ScrollView { SoundPlayer(tool: tool).frame(maxWidth: Metrics.column).padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: Metrics.edge / 2)).frame(maxWidth: .infinity) }
                    if tool.sounds.count > 1 || tool.hasPanel { list(isWide: true) }
                } else {
                    list(isWide: false)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    // After a long way down the list, the player is out of sight.
                    if !isWide && !isPlayerVisible { SmallSoundPlayer(tool: tool) { withAnimation(.snappy) { reader.scrollTo(Self.playerId, anchor: .top) } } }
                    ConvertBar(tool: tool)
                }
            }
            .onChange(of: tool.job?.id) { if tool.job?.kind != .short { showPanel(reader) } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { showPanel(reader) } }
        }
    }

    private func list(isWide: Bool) -> some View {
        let sounds = tool.sounds
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !isWide {
                    SoundPlayer(tool: tool).padding(.bottom, Metrics.gap).id(Self.playerId)
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).maxY > 90 } action: { isPlayerVisible = $0 }
                }
                JobPanel(tool: tool).padding(.bottom, tool.hasPanel ? Metrics.gap : 0).id(Self.panelId)
                if sounds.count > 1 {
                    ForEach(Array(sounds.enumerated()), id: \.element.key) { i, entry in SoundRow(tool: tool, entry: entry).cardPart(isFirst: i == 0, isLast: i == sounds.count - 1) }
                }
            }
            .frame(maxWidth: isWide ? .infinity : Metrics.column)
            .padding(EdgeInsets(top: 6, leading: isWide ? Metrics.edge / 2 : Metrics.edge, bottom: 20, trailing: Metrics.edge))
            .frame(maxWidth: .infinity)
        }
    }

    private func showPanel(_ reader: ScrollViewProxy) {
        // The panel gets its size with the next frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(Self.panelId, anchor: .top) } }
    }
}

/// The controls that people need while they look through the list.
private struct SmallSoundPlayer: View {
    let tool: SoundTool
    let onOpen: () -> Void

    var body: some View {
        let index = tool.index ?? -1
        let onNext = index >= 0 && index < tool.sounds.count - 1 ? { tool.move(1) } : nil
        MediaBar { SmallPlayer(player: tool.player, onNext: onNext, onOpen: onOpen) }
    }
}

private struct SoundPlayer: View {
    let tool: SoundTool

    var body: some View {
        let index = tool.index ?? -1, count = tool.sounds.count
        let onPrevious = index > 0 ? { tool.move(-1) } : nil
        let onNext = index >= 0 && index < count - 1 ? { tool.move(1) } : nil
        PlayerCard(player: tool.player, onPrevious: onPrevious, onNext: onNext, hasList: count > 1, onRepeat: tool.saveRepeat)
    }
}

private struct SoundRow: View {
    let tool: SoundTool
    let entry: SoundTool.Entry

    var body: some View {
        let isOpen = entry.key == tool.player.item?.key
        ListRow(entry.file.name, text: entry.error ?? entry.info?.description ?? ByteSize.format(entry.file.size), maxTextLines: 3) {
            if entry.error != nil {
                IconPlate(.triangleExclamationPoint, palette.warn, palette.bgControl, size: 36)
            } else {
                IconPlate(isOpen && tool.player.isPlaying ? .pause : .play, isOpen ? palette.accentText : palette.fgDim, isOpen ? palette.accentSoft : palette.bgControl, size: 36)
            }
        } trailing: {
            Menu { actions } label: { IconView(.ellipsisVertical, size: 20).foregroundStyle(palette.fgDim).frame(width: 44, height: 44).contentShape(.rect) }
                .accessibilityLabel(t("More options"))
                .padding(.trailing, -10)
        } action: {
            tool.play(entry)
        }
        .background(isOpen ? palette.accentSoft : .clear)
        .contextMenu { actions }
        .task(id: entry.key) { await tool.read(entry) }
    }

    @ViewBuilder
    private var actions: some View {
        if entry.isAtrac9 { Button { tool.conversion = .init(entries: [entry]) } label: { Label { Text(t("Save as WAV")) } icon: { Image(icon: .save) } }.disabled(tool.isBusy) }
        Button(role: .destructive) { tool.remove(entry) } label: { Label { Text(t("Remove from list")) } icon: { Image(icon: .x) } }
    }
}

/// The main action of the page, as long as there is something to convert.
private struct ConvertBar: View {
    let tool: SoundTool

    var body: some View {
        let entries = tool.convertible
        if !entries.isEmpty {
            MediaBar {
                PrimaryButton(t("Convert sounds to WAV"), icon: .fileMusic, enabled: !tool.isBusy, isWide: true) { tool.conversion = .init(entries: entries) }.frame(maxWidth: 420)
                if entries.count > 1 { Hint(t(entries.count, "{0} file", "{0} files", entries.count)).padding(.leading, 6) }
            }
        }
    }
}

private struct ConvertSheet: View {
    @Bindable var tool: SoundTool
    let entries: [SoundTool.Entry]

    var body: some View {
        MediaSheet(entries.count == 1 ? t("Save as WAV") : t("Convert sounds to WAV")) {
            Hint(Texts.firstOf(entries.map(\.file.name), most: 3))
            VStack(alignment: .leading, spacing: 8) {
                Text(t("Sample format")).font(.footnote.weight(.medium)).foregroundStyle(palette.fgDim)
                ChipChoice(selected: $tool.format, choices: WaveFormat.allCases) { $0.label }
                Hint(t("16-bit plays everywhere. The other formats keep more detail for editing."))
            }
            OutputRow()
            PrimaryButton(t("Convert"), icon: .fileMusic, enabled: !tool.isBusy, isWide: true) {
                tool.conversion = nil
                tool.convert(entries)
            }
        }
    }
}
