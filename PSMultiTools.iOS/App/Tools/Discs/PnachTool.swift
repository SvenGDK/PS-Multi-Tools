import SwiftUI

/// Converts cheats between PNACH files of PCSX2 and RAW codes, while the user types.
@MainActor @Observable
final class PnachTool: DiscTool {
    /// Result of a conversion.
    struct Converted {
        var text = ""
        /// Number of lines.
        var lines = 0
        /// The number of codes in words.
        var count = ""
    }

    /// The text in the editor that fills the screen.
    struct Editing: Identifiable {
        let id = UUID()
        let document: TextDocument
    }

    /// The text before another one has replaced it.
    private struct Before {
        let text: String
        let sourceName: String
        let isToRaw: Bool
    }

    /// Texts with more letters are converted when the user pauses, because this takes longer than typing the next letter.
    private static let longText = 20_000
    /// One conversion at a time.
    private static let worker = DispatchQueue(label: "cheats", qos: .userInitiated)

    private(set) var text = ""
    private(set) var error: String?
    /// Changes when the user has to do something at the text. The page scrolls to it.
    private(set) var calls = 0
    /// The user has typed or changed the text and has not saved the result yet.
    private var isEdited = false

    private(set) var isToRaw = true
    // The page changes the options with ``option(_:)``.
    var letters = CodeLetters.unchanged
    var skipsBlankLines = false
    var skipsTitle = false
    var namesAsGroups = true
    var title = ""

    private(set) var converted = Converted()
    private var isConverting = false
    /// The next conversion takes the direction from the content of the text.
    private var findsDirection = false
    /// Number of the last conversion. The results of older ones do not count any more.
    @ObservationIgnored private let turn = Atomic(0)

    let name = NameState()
    /// Name of the opened file, which the name of the new file comes from.
    private var sourceName = ""
    private var suggestion = ""

    /// Disc image of the game, only for the name of the new file.
    let game = DiscSource()
    private(set) var program: Ps2Program?
    private(set) var readsGame = false

    private(set) var editing: Editing?
    /// Changes at the end of a job. The page scrolls to its result.
    private(set) var ends = 0
    @ObservationIgnored private let drafts: DraftStore
    @ObservationIgnored private var draftTimer: Task<Void, Never>?

    override init(_ info: ToolInfo) {
        drafts = DraftStore(info.id)
        super.init(info)
        restore()
    }

    override var folderName: String { "Cheats" }

    override var page: AnyView { AnyView(PnachPage(tool: self)) }

    private var endings: [String] { isToRaw ? [".cht", ".raw", ".txt"] : [".pnach"] }

    private func labelOf(isPnach: Bool) -> String { isPnach ? "PNACH" : t("RAW codes") }

    var sourceLabel: String { labelOf(isPnach: isToRaw) }

    var resultLabel: String { labelOf(isPnach: !isToRaw) }

    override func open(_ files: [StorageEntry]) { if let file = files.onlyFiles.first { openFile(file) } }

    override func onHidden() { keepDraft() }

    /// Shows the text that the user had not saved when iOS ended the app.
    private func restore() {
        guard let draft = drafts.read(), let content = EditorDraft.decode(draft.content) else { return }
        text = content.text()
        sourceName = draft.name
        isEdited = true
        convert(findsDirection: true)
    }

    private func keepDraft() {
        draftTimer?.cancel()
        let changed = editing.flatMap { $0.document.hasChanges ? $0.document.text : nil } ?? (isEdited ? text : nil)
        drafts.write(changed.map { EditorDraft(content: EditorDraft.encode($0.utf8Bytes), name: sourceName) })
    }

    /// Keeps the text when the user stops typing.
    func keepDraftSoon() {
        draftTimer?.cancel()
        draftTimer = Task {
            try? await Task.sleep(for: DraftStore.wait)
            if !Task.isCancelled { keepDraft() }
        }
    }

    func chooseFile() { launch { [self] in if let file = await AppHost.shared.pickers.file() { openFile(file) } } }

    private func openFile(_ file: StorageFile) {
        closeEditor()
        readsGame = false
        read({ _ in try CheatCodes.read(file) }) { [self] result in
            switch result {
            case let .success(content): replaceText(content, file.name)
            case let .failure(problem): error = describe(problem)
            }
        }
    }

    /// Takes over another text. When the user loses typed text this way, the message has a way back.
    private func replaceText(_ content: String, _ source: String) {
        let before = Before(text: text, sourceName: sourceName, isToRaw: isToRaw), wasEdited = isEdited && text.isNotBlank
        text = content
        sourceName = source
        error = nil
        isEdited = false
        clearJob()
        convert(findsDirection: true)
        keepDraftSoon()
        if !wasEdited { return }
        AppHost.shared.toast(t("Removed: {0}", before.sourceName.nilIfEmpty ?? labelOf(isPnach: before.isToRaw)), t("Undo")) { [self] in
            editing = nil
            text = before.text
            sourceName = before.sourceName
            isEdited = true
            choose(isToRaw: before.isToRaw)
            keepDraftSoon()
        }
    }

    func clear() { replaceText("", "") }

    func paste() {
        let content = UIPasteboard.general.string ?? ""
        if content.isNotBlank { edit(Texts.withoutMarks(content)) }
    }

    func edit(_ new: String) {
        // More than one letter at once comes from the clipboard. Its content knows the direction.
        let isPasted = Self.isPasted(text, new)
        text = new
        error = nil
        isEdited = new.isNotBlank
        convert(findsDirection: isPasted)
        keepDraftSoon()
    }

    /// True when more was added at once than one letter, which has up to four bytes.
    private static func isPasted(_ before: String, _ after: String) -> Bool {
        var before = before, after = after
        return before.withUTF8 { old in
            after.withUTF8 { new in
                let most = min(old.count, new.count)
                var start = 0, end = 0
                while start < most && old[start] == new[start] { start += 1 }
                while end < most - start && old[old.count - 1 - end] == new[new.count - 1 - end] { end += 1 }
                return new.count - start - end > 4
            }
        }
    }

    func openEditor() { editing = Editing(document: TextDocument(text)) }

    /// Takes over the text of the editor.
    func closeEditor() {
        guard let document = editing?.document else { return }
        editing = nil
        if !document.hasChanges { return }
        text = document.text
        isEdited = text.isNotBlank
        convert()
        keepDraftSoon()
    }

    func choose(isToRaw: Bool) {
        self.isToRaw = isToRaw
        findsDirection = false
        convert()
    }

    /// A value of the options. The app converts the text again after every change.
    func option<T>(_ path: ReferenceWritableKeyPath<PnachTool, T>) -> Binding<T> {
        Binding { self[keyPath: path] } set: { value in
            self[keyPath: path] = value
            self.convert()
        }
    }

    /// Converts in the background. When the user types on, only the last conversion counts.
    private func convert(findsDirection: Bool = false) {
        if findsDirection { self.findsDirection = true }
        let turn = turn, number = turn.add(1)
        let source = text, asRaw = isToRaw, finds = self.findsDirection
        let letters = letters, skipsBlank = skipsBlankLines, skipsTitle = skipsTitle, groups = namesAsGroups, title = title
        isConverting = true
        Task {
            if source.utf8.count > Self.longText { try? await Task.sleep(for: .milliseconds(300)) }
            let done: (toRaw: Bool, result: Converted)? = await withCheckedContinuation { next in
                Self.worker.async {
                    if turn.value != number { return next.resume(returning: nil) }
                    let clean = Texts.withoutMarks(source)
                    let toRaw = finds && CheatCodes.count(clean) > 0 ? CheatCodes.isPnach(clean) : asRaw
                    if clean.isBlank { return next.resume(returning: (toRaw, Converted())) }
                    let output = toRaw
                        ? CheatCodes.toRaw(clean, skipTitle: skipsTitle, skipBlankLines: skipsBlank, letters: letters)
                        : CheatCodes.toPnach(clean, title: title, namesAsGroups: groups, skipBlankLines: skipsBlank, letters: letters)
                    next.resume(returning: (toRaw, Converted(text: output, lines: output.utf8.count { $0 == 10 }, count: output.isEmpty ? "" : CheatCodes.countText(output))))
                }
            }
            guard let done, turn.value == number else { return }
            self.findsDirection = false
            isToRaw = done.toRaw
            converted = done.result
            isConverting = false
            suggestName()
        }
    }

    /// A name that the user has entered stays, until the user takes the one of a game.
    private func suggestName(isWanted: Bool = false) {
        let next = CheatCodes.fileName(!isToRaw, source: sourceName, game: program)
        if isWanted || name.text.isBlank || name.text == suggestion { name.set(next) }
        suggestion = next
    }

    func chooseGame() {
        launch { [self] in
            let files = await AppHost.shared.pickers.files()
            guard let main = files.first(where: { CueSheet.isSheet($0.name) }) ?? files.first else { return }
            game.set(main, files)
            readGame()
        }
    }

    func readGame() {
        program = nil
        guard let file = game.file else { return }
        let near = game.near
        readsGame = true
        read({ try Ps2Elf.ofDisc(file, near: near, operation: $0) }) { [self] result in
            switch result {
            case let .success(found):
                program = found
                suggestName(isWanted: true)
            case let .failure(error):
                game.refuse(error)
            }
        }
    }

    func save() {
        start { [self] in
            while isConverting { try await Task.sleep(for: .milliseconds(20)) }
            let source = text, content = converted.text
            if content.isEmpty {
                error = t("Open a file or paste the cheats here")
                calls += 1
                return
            }
            guard let wanted = name.require(endings), let target = try await chooseName(wanted) else { return }
            defer { ends += 1 }
            let result = await write(t("Saving {0}", target), kind: .short) { _, folder in
                JobOutcome(message: t("{0} was saved.", target), files: [try folder.write(target, content.utf8Bytes)])
            }
            // The user may have typed on while the question was open.
            if result == nil || text != source { return }
            isEdited = false
            keepDraft()
        }
    }

    func share() {
        let content = converted.text, fileName = name.find(endings) ?? suggestion, folder = TemporaryFiles.folder
        launch { FileActions.share([try await inBackgroundThrowing { try folder.folder("cheats").write(fileName, content.utf8Bytes) }]) }
    }
}

private struct PnachPage: View {
    let tool: PnachTool

    var body: some View {
        ToolPage(tool, hasPanel: false) {
            CheatSource(tool: tool)
            CheatOptions(tool: tool)
        } side: {
            if !tool.converted.text.isEmpty { ConvertedCheats(tool: tool) }
            SaveCard(t("Save"), .save, enabled: !tool.isLocked) { tool.save() } content: {
                NameInput(tool.name, enabled: !tool.isLocked)
                CheatGame(tool: tool)
            }
            VStack(spacing: 0) { JobPanel(tool: tool) }.comesIntoView(on: tool.ends)
        }
        .cover(Binding { tool.editing } set: { if $0 == nil { tool.closeEditor() } }) { CheatEditor(tool: tool, document: $0.document) }
    }
}

/// The card with the text of the user.
private struct CheatSource: View {
    let tool: PnachTool
    @State private var hasFocus = false
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 12) {
                FlowRow {
                    SecondaryButton(t("Open file"), icon: .folderOpen) { tool.chooseFile() }
                    if tool.text.isEmpty {
                        SecondaryButton(t("Paste"), icon: .clipboardPaste) { tool.paste() }
                    } else {
                        SecondaryButton(t("Edit"), icon: .pencil) { tool.openEditor() }
                        SecondaryButton(t("Clear"), icon: .x) { tool.clear() }
                    }
                }
                if tool.isReading && !tool.readsGame { ReadingRow(t("Reading the file")) }
                FieldFrame(label: tool.sourceLabel, error: tool.error, isFocused: hasFocus) {
                    // A phone on its side has little room beside the keyboard.
                    let lines = heightClass == .compact ? 6 : 12
                    CheatArea(tool.sourceLabel, tool.text, lines: lines, placeholder: t("Open a file or paste the cheats here"), onFocus: { hasFocus = $0 }, onChange: tool.edit)
                        // The area has its own margins, so its scroll bar stands at the edge.
                        .padding(.horizontal, -14)
                }
            }
            .comesIntoView(on: tool.calls)
            ChipChoice(selected: Binding { tool.isToRaw } set: { tool.choose(isToRaw: $0) }, choices: [true, false]) { $0 ? t("PNACH to RAW") : t("RAW to PNACH") }
        }
    }
}

private struct CheatOptions: View {
    let tool: PnachTool

    var body: some View {
        ExpandCard(t("Options"), summary: summary) {
            ChipChoice(selected: tool.option(\.letters), choices: CodeLetters.allCases) { $0.label }
            SwitchRow(t("Skip blank lines"), isOn: tool.option(\.skipsBlankLines))
            if tool.isToRaw {
                SwitchRow(t("Skip the title"), isOn: tool.option(\.skipsTitle))
            } else {
                SwitchRow(
                    t("Names as switches for PCSX2"), isOn: tool.option(\.namesAsGroups),
                    help: t("A name between the codes becomes a group, so each cheat can be turned on in PCSX2 2.0 and newer.")
                )
                TextInput(t("Title of the game"), text: tool.option(\.title))
            }
        }
    }

    private var summary: String {
        let names = tool.isToRaw ? (tool.skipsTitle ? t("Skip the title") : nil) : tool.namesAsGroups ? t("Names as switches for PCSX2") : nil
        return Texts.listOf([tool.letters.label, tool.skipsBlankLines ? t("Skip blank lines") : nil, names, tool.isToRaw ? nil : tool.title.trim()])
    }
}

/// The card with the result.
private struct ConvertedCheats: View {
    let tool: PnachTool
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        let most = heightClass == .compact ? 9 : 20
        AppCard {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Heading(tool.resultLabel)
                    Hint(tool.converted.count)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                CopyAction { tool.converted.text }
                IconAction(.share2, t(mark("button", "Share"))) { tool.share() }
            }
            CheatArea(tool.resultLabel, tool.converted.text, lines: min(max(tool.converted.lines, 1), most)).background(palette.bgSunken, in: .rect(cornerRadius: 10))
        }
    }
}

/// Takes the name for the file from the disc image of the game.
private struct CheatGame: View {
    let tool: PnachTool

    var body: some View {
        let game = tool.game
        VStack(alignment: .leading, spacing: 8) {
            SecondaryButton(t("Get name from game"), icon: .disc3, enabled: !tool.isLocked) { tool.chooseGame() }
            if tool.isReading && tool.readsGame {
                ReadingRow(t("Reading the disc"))
            } else if let program = tool.program, let file = game.file {
                FactRow(.circleCheck, Texts.listOf([program.id, "CRC " + hex(program.crc, digits: 8)]), detail: file.name, color: palette.ok)
            } else if game.error != nil {
                ErrorText(game.error)
            } else if game.missing == nil {
                Hint(t("Reads the ID and the CRC from a disc image. PCSX2 and Open PS2 Loader find the cheats by this name."))
            }
            if let missing = game.missing {
                MissingFiles(missing: missing, file: game.file, hasFolder: game.folder != nil, enabled: !tool.isLocked) {
                    game.use($0)
                    tool.readGame()
                } onFiles: {
                    game.add($0)
                    tool.readGame()
                }
            }
        }
        .comesIntoView(on: game.calls)
    }
}

/// The text on the whole screen, for longer changes. The page takes it over at the end.
private struct CheatEditor: View {
    let tool: PnachTool
    let document: TextDocument

    var body: some View {
        NavigationStack {
            LongTextField(document, tool.sourceLabel)
                .background { palette.solid.overlay(palette.bgSunken).ignoresSafeArea() }
                .navigationTitle(tool.sourceLabel)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        BarAction(.undo2, t("Undo")) { document.undo() }.disabled(!document.canUndo)
                        BarAction(.redo2, t("Redo")) { document.redo() }.disabled(!document.canRedo)
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        BarAction(.search, t("Search")) { document.find() }
                        Button(t("Apply")) { tool.closeEditor() }.fontWeight(.semibold)
                    }
                }
        }
        .themed
        .onChange(of: document.version) { tool.keepDraftSoon() }
    }
}
