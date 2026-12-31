import SwiftUI

struct RenamePage: View {
    let tool: RenameTool

    var body: some View {
        Group { if let list = tool.list { RenameListPage(tool: tool, list: list) } else { RenameStartPage(tool: tool) } }
            .onChange(of: AppHost.shared.dataFiles.countOf(.redump)) { tool.readTitlesAgain() }
    }
}

/// The page before a folder is read.
private struct RenameStartPage: View {
    @Bindable var tool: RenameTool

    var body: some View {
        let options = tool.options
        let kinds = [(options.folders, t("Folders")), (options.packages, t("Packages")), (options.discImages, t("Disc images")), (options.subFolders, t("Subfolders"))]
        ToolPage(tool) {
            AppCard {
                FolderInput(t("Folder with backups"), tool.folder, help: t("You see the new names before the app renames anything."), enabled: !tool.isBusy) { _ in tool.read() }
                PrimaryButton(t("Read the folder"), icon: .folderSearch, enabled: !tool.isBusy, isWide: true) { tool.read() }
            }
            ExpandCard(t("What the app looks for"), summary: Texts.listOf(kinds.filter(\.0).map(\.1))) {
                SwitchRow(t("Folders"), isOn: $tool.options.folders, help: t("Unpacked backups, for example PS3 folders with PS3_GAME"), enabled: !tool.isBusy)
                SwitchRow(t("Packages"), isOn: $tool.options.packages, help: t("PKG files of PS3, PS4, PS5, PSP and PS Vita"), enabled: !tool.isBusy)
                SwitchRow(t("Disc images"), isOn: $tool.options.discImages, help: t("ISO, CSO, ZSO, BIN and CUE"), enabled: !tool.isBusy)
                SwitchRow(t("Subfolders"), isOn: $tool.options.subFolders, enabled: !tool.isBusy)
            }
            if tool.undoCount > 0 { SecondaryButton(RenameHistory.buttonText(tool.undoCount), icon: .undo2, enabled: !tool.isBusy, isWide: true) { tool.undo() } }
        }
    }
}

/// The page with the new names.
private struct RenameListPage: View {
    let tool: RenameTool
    let list: RenameList

    var body: some View {
        PageFrame(tool.info.name) {
            RenameColumns(tool: tool, list: list).editorBar {
                PrimaryButton(list.buttonText, icon: .textCursorInput, enabled: !tool.isBusy && list.readyCount > 0, isWide: true) { tool.rename() }
                if tool.undoCount > 0 { IconAction(.undo2, RenameHistory.buttonText(tool.undoCount), enabled: !tool.isBusy) { tool.undo() } }
            }
        } actions: {
            Menu {
                EditorCommand(t("Select all or none"), .listChecks) { tool.chooseAllOrNone() }
                EditorCommand(t("Read the folder"), .refreshCw) { tool.read() }
                EditorCommand(t("Choose another folder"), .folderOpen) { tool.startAgain() }
            } label: {
                Image(icon: .ellipsisVertical)
            }
            .disabled(tool.isBusy)
            .accessibilityLabel(t("More options"))
        }
    }
}

/// Wide pages show the names beside the pattern, narrow ones below it.
private struct RenameColumns: View {
    private static let panel = "panel"
    let tool: RenameTool
    let list: RenameList
    @Environment(\.pageWidth) private var width

    var body: some View {
        ScrollViewReader { reader in
            HStack(alignment: .top, spacing: 0) {
                if width >= Metrics.widePage {
                    ScrollView { cards.padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: Metrics.gap / 2)) }
                    ScrollView { rows { EmptyView() } }.frame(width: width * 0.52)
                } else {
                    ScrollView { rows { cards.padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 0, trailing: Metrics.edge)) } }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: tool.job?.id) { if tool.job?.kind != .short { show(reader) } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { show(reader) } }
        }
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            RenamePatternCard(tool: tool, list: list)
            JobPanel(tool: tool).id(Self.panel)
        }
    }

    private func rows(@ViewBuilder _ top: () -> some View) -> some View {
        let shown = list.rowsOf(tool.filter)
        return LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            top()
            Section {
                ForEach(Array(shown.enumerated()), id: \.element.index) { i, row in
                    RenameRowView(tool: tool, row: row, isBusy: tool.isBusy).cardPart(isFirst: i == 0, isLast: i == shown.count - 1).padding(.horizontal, Metrics.edge)
                }
            } header: {
                ChipLine {
                    ForEach(RenameFilter.allCases, id: \.self) { filter in
                        Chip("\(filter.label) (\(list.count(filter)))", isSelected: filter == tool.filter) { tool.filter = filter }
                    }
                }
                .padding(.vertical, 8)
                .background(PinnedBackground())
            }
        }
        .padding(.bottom, 20)
    }

    private func show(_ reader: ScrollViewProxy) {
        Keyboard.close()
        // The panel gets its size with the next frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(Self.panel, anchor: .bottom) } }
    }
}

private struct RenamePatternCard: View {
    let tool: RenameTool
    let list: RenameList

    var body: some View {
        let presets = NamePattern.presets
        let preset = presets.first { $0.pattern == tool.pattern }
        let selected = Binding { preset } set: { if let chosen = $0 { tool.choose(chosen) } }
        let error = list.patternError ?? NamePattern.check(tool.pattern)
        let withCompanions = Binding { tool.withCompanions } set: { tool.setCompanions($0) }
        AppCard {
            ChoiceInput(t("New name"), selected: selected, choices: (preset == nil ? [nil] : []) + presets.map(Optional.some), enabled: !tool.isBusy) {
                $0?.name ?? t("Custom pattern")
            }
            PatternInput(tool: tool, text: tool.pattern, error: error, enabled: !tool.isBusy)
            // Without another mistake only the table is missing.
            if error != nil && NamePattern.check(tool.pattern, hasTable: true) == nil { DataFileRow(kind: .redump) }
            FlowRow {
                ForEach(NamePattern.fields, id: \.name) { field in
                    Chip(field.name, isSelected: tool.pattern.contains(field.token), enabled: !tool.isBusy) { tool.toggle(field) }.accessibilityHint(field.description)
                }
            }
            SwitchRow(t("Rename covers and keys too"), isOn: withCompanions, help: t("Other files with the same name get the new name, too."), enabled: !tool.isBusy)
        }
    }
}

private struct RenameRowView: View {
    private static let packages: Set<FileKind> = [.ps3Package, .ps4Package, .ps5Package, .pspPackage, .vitaPackage]
    let tool: RenameTool
    let row: RenameRow
    let isBusy: Bool

    var body: some View {
        let isOn = row.isIncluded && row.canChoose
        Button { tool.choose(row, !isOn) } label: {
            HStack(spacing: 12) {
                Group {
                    if row.canChoose {
                        CheckMark(isOn: isOn, enabled: !isBusy)
                    } else {
                        IconView(icon, size: 20).foregroundStyle(row.state == .done ? palette.ok : palette.fgMuted)
                    }
                }
                .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 2) {
                    let isQuiet = row.state == .unchanged || row.state == .skipped || row.state == .excluded
                    Text(Texts.inOrder(row.headline)).font(.body).foregroundStyle(isQuiet ? palette.fgDim : palette.fg).lineLimit(3)
                    if !row.oldName.isEmpty { Hint(row.oldName, maxLines: 2) }
                    if !row.note.isEmpty { Text(Texts.inOrder(row.note)).font(.footnote).foregroundStyle(noteColor) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !row.console.isEmpty { Text(row.console).font(.caption.weight(.medium)).foregroundStyle(palette.fgMuted) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle())
        .disabled(!row.canChoose || isBusy)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var icon: AppIcon { row.state == .done ? .circleCheck : row.isFolder ? .folder : Self.packages.contains(row.kind) ? .package : .disc3 }

    private var noteColor: Color {
        switch row.state {
        case .conflict: palette.warn
        case .failed: palette.bad
        case .done: palette.ok
        default: palette.fgMuted
        }
    }
}

// The pattern

/// The input line for the pattern. The tool knows its cursor, so the buttons below can write a field there.
private struct PatternInput: View {
    let tool: RenameTool
    let text: String
    let error: String?
    let enabled: Bool
    @State private var hasFocus = false

    var body: some View {
        FieldFrame(label: t("Pattern"), help: t("The extension is always kept."), error: error, isFocused: hasFocus) {
            PatternLine(tool: tool, text: text, enabled: enabled, color: UIColor(enabled ? palette.fg : palette.fgDisabled), hasFocus: $hasFocus)
        }
    }
}

private struct PatternLine: UIViewRepresentable {
    let tool: RenameTool
    let text: String
    let enabled: Bool
    let color: UIColor
    @Binding var hasFocus: Bool

    func makeCoordinator() -> PatternObserver { PatternObserver(tool) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        PlainSigns.use(in: field)
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.inlinePredictionType = .no
        field.returnKeyType = .done
        field.font = UIFontMetrics(forTextStyle: .callout).scaledFont(for: .monospacedSystemFont(ofSize: 16, weight: .regular))
        field.adjustsFontForContentSizeCategory = true
        field.semanticContentAttribute = .forceLeftToRight
        field.textAlignment = .left
        field.accessibilityLabel = t("Pattern")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(PatternObserver.changed), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        let observer = context.coordinator
        observer.onFocus = { hasFocus = $0 }
        field.isEnabled = enabled
        field.textColor = color
        if field.text == text { return }
        // The cursor belongs behind the field that a button has added.
        let selection = tool.selection
        observer.isUpdating = true
        field.text = text
        observer.isUpdating = false
        if let start = field.position(from: field.beginningOfDocument, offset: selection.location), let end = field.position(from: start, offset: selection.length) {
            field.selectedTextRange = field.textRange(from: start, to: end)
        }
    }
}

private final class PatternObserver: NSObject, UITextFieldDelegate {
    private let tool: RenameTool
    var onFocus: (Bool) -> Void = { _ in }
    /// The page itself changes the text.
    var isUpdating = false

    init(_ tool: RenameTool) { self.tool = tool }

    @objc func changed(_ field: UITextField) { tool.type(field.text ?? "") }

    func textFieldDidChangeSelection(_ field: UITextField) {
        guard !isUpdating, let range = field.selectedTextRange else { return }
        let start = field.offset(from: field.beginningOfDocument, to: range.start)
        tool.selection = NSRange(location: start, length: field.offset(from: range.start, to: range.end))
    }

    func textFieldDidBeginEditing(_ field: UITextField) { onFocus(true) }

    func textFieldDidEndEditing(_ field: UITextField) { onFocus(false) }

    func textFieldShouldReturn(_ field: UITextField) -> Bool {
        field.resignFirstResponder()
        return true
    }
}
