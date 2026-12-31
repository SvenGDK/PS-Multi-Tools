import SwiftUI

/// The window with a parameter. Its object changes with every letter that the user types, so it only has a number.
private struct OpenEntry: Identifiable { let id: Int }

struct SfoEditorPage: View {
    private static let descriptions: [ConsoleId: String] = [
        .ps3: "https://www.psdevwiki.com/ps3/PARAM.SFO", .ps4: "https://www.psdevwiki.com/ps4/Param.sfo", .psp: "https://www.psdevwiki.com/psp/Param.sfo",
        .vita: "https://www.psdevwiki.com/vita/System_File_Object_(SFO)_(PSF)",
    ]

    let tool: SfoEditorTool

    var body: some View {
        let state = tool.state
        EditorPage(
            tool: tool, hasFile: state.hasFile, canUndo: state.canUndo, canRedo: state.canRedo, canSave: state.isChanged, undo: tool.undo, redo: tool.redo, save: { tool.save() }
        ) {
            if state.hasFile { SfoForms(tool: tool) } else { SfoStartPage(tool: tool) }
        } commands: {
            EditorCommand(t("Save as"), .fileOutput) { tool.save(asksForPlace: true) }
            EditorCommand(t("Open file"), .folderOpen) { tool.chooseFile() }
            EditorCommand(t("New file"), .filePlus) { tool.leave() }
            EditorCommand(t("Descriptions of all parameters on psdevwiki.com"), .globe) { if let address = Self.descriptions[state.console] { FileActions.browse(address) } }
        } extra: {
            if tool.isListShown { IconAction(.plus, t("Add parameter")) { tool.startNew() } }
        }
        .window(Binding { tool.state.editor == nil ? nil : OpenEntry(id: tool.entries) } set: { if $0 == nil { tool.closeEntry() } }) { _ in SfoEntrySheet(tool: tool) }
    }
}

/// Number of cards beside each other.
private func columnsOf(_ width: CGFloat) -> Int { width >= 1000 ? 3 : width >= Metrics.widePage ? 2 : 1 }

/// The page without a file.
private struct SfoStartPage: View {
    let tool: SfoEditorTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        ScrollContent(maxWidth: 1100) {
            Hint(tool.info.summary)
            CardSection(t("Open a PARAM.SFO"), help: t("Choose the file or the folder of a game.")) {
                FlowRow(spacing: 10) {
                    PrimaryButton(t("Open file"), icon: .file, enabled: !tool.isBusy) { tool.chooseFile() }
                    SecondaryButton(t("Open folder"), icon: .folderOpen, enabled: !tool.isBusy) { tool.chooseFolder() }
                }
            }
            JobPanel(tool: tool)
            GroupTitle(t("Create a new file"))
            TileGrid(SfoPresets.all, columns: columnsOf(width)) { preset in
                Button { tool.create(preset) } label: {
                    HStack(spacing: 14) {
                        ConsolePlate(console: ConsoleInfo.of(preset.console), size: 40)
                        Text(preset.name).font(.body).foregroundStyle(palette.fg).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 64)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(RowButtonStyle())
                .cardFrame()
            }
        }
    }
}

/// The page with a file.
private struct SfoForms: View {
    let tool: SfoEditorTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        let state = tool.state
        let columns = columnsOf(width)
        ScrollViewReader { reader in
            ScrollContent(maxWidth: tool.isListShown || columns == 1 ? Metrics.column : .infinity) {
                SfoHeader(tool: tool).id(SfoEditorTool.top)
                JobPanel(tool: tool)
                if tool.isListShown {
                    SfoParameterList(tool: tool)
                } else if columns == 1 {
                    ForEach(state.groups, id: \.name) { SfoGroupCard(tool: tool, group: $0) }
                    SfoLanguages(tool: tool)
                } else {
                    HStack(alignment: .top, spacing: Metrics.gap) {
                        // The first card is the longest, so it gets a column of its own.
                        VStack(spacing: Metrics.gap) { if let first = state.groups.first { SfoGroupCard(tool: tool, group: first) } }
                        ForEach(1..<columns, id: \.self) { column in
                            VStack(spacing: Metrics.gap) {
                                if column == 1 { SfoLanguages(tool: tool) }
                                ForEach(Array(state.groups.dropFirst().enumerated()).filter { $0.offset % (columns - 1) == column - 1 }, id: \.element.name) { _, group in
                                    SfoGroupCard(tool: tool, group: group)
                                }
                            }
                        }
                    }
                }
            }
            .onChange(of: tool.target, initial: true) {
                guard let target = tool.target else { return }
                tool.target = nil
                // The form can come back from the list of all parameters and appears with the next frame.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(target, anchor: target == SfoEditorTool.top ? .top : .center) } }
            }
        }
    }
}

private struct SfoHeader: View {
    private static let consoles: [ConsoleId] = [.ps3, .ps4, .psp, .vita]
    @Bindable var tool: SfoEditorTool

    var body: some View {
        AppCard {
            EditorFileHeader(name: tool.fileName, place: tool.file?.location ?? t("New file"), isChanged: tool.state.isChanged)
            HStack(spacing: 8) {
                ChipChoice(selected: $tool.isListShown, choices: [false, true]) { $0 ? t("All parameters") : t("Form") }
                Menu {
                    Picker(t("Console whose parameters the form shows"), selection: Binding { tool.state.console } set: { tool.showConsole($0) }) {
                        ForEach(Self.consoles, id: \.self) { Text(Self.parametersOf($0)).tag($0) }
                    }
                } label: {
                    IconView(.settings2, size: 21).foregroundStyle(palette.fgDim).frame(width: 44, height: 44).contentShape(.rect)
                }
                .accessibilityLabel(t("Console whose parameters the form shows"))
            }
        }
    }

    private static func parametersOf(_ console: ConsoleId) -> String {
        switch console {
        case .ps3: t("PS3 parameters")
        case .psp: t("PSP parameters")
        case .vita: t("PS Vita parameters")
        default: t("PS4 parameters")
        }
    }
}

// The form

private struct SfoGroupCard: View {
    let tool: SfoEditorTool
    let group: SfoRowGroup

    var body: some View {
        if let flags = group.rows.first as? SfoFlagsRow, group.rows.count == 1 {
            if tool.isOpen(flags) {
                ExpandCard(group.name, summary: summaryOf(flags), isOpenAtFirst: tool.isAdded(flags) || flags.error != nil) { SfoFlags(tool: tool, row: flags) }.id(flags.key)
            } else {
                AppCard(insets: EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)) { MissingRow(group.name, t("Not in the file")) { tool.add(flags) } }
            }
        } else {
            CardSection(group.name) { ForEach(group.rows, id: \.key) { SfoRowField(tool: tool, row: $0) } }
        }
    }

    private func summaryOf(_ row: SfoFlagsRow) -> String {
        let names = Texts.listOf(row.switches.filter(\.isOn).map(\.label))
        return names.isEmpty ? row.text : Texts.titled(row.text, names)
    }
}

private struct SfoLanguages: View {
    let tool: SfoEditorTool

    var body: some View {
        let state = tool.state
        CardSection(t("Titles in other languages"), help: state.languages.isEmpty ? t("The file has only one title.") : "") {
            ForEach(state.languages, id: \.key) { SfoRowField(tool: tool, row: $0) }
            if !state.missingLanguages.isEmpty { LinkButton(t("Add language"), icon: .plus) { tool.addLanguage() } }
        }
    }
}

private struct SfoRowField: View {
    let tool: SfoEditorTool
    let row: SfoRow

    var body: some View {
        Group {
            // A choice says itself that the file does not have it.
            if let row = row as? SfoChoiceRow {
                SfoChoiceField(tool: tool, row: row)
            } else if !tool.isOpen(row) {
                MissingRow(row.label, t("Not in the file")) { tool.add(row) }
            } else if let row = row as? SfoTextRow {
                SfoField(tool: tool, row: row, example: row.example, typingHelp: row.size, isText: Self.isText(row), lines: row.isMultiline ? 5 : 1, set: row.set)
            } else if let row = row as? SfoNumberRow {
                SfoField(tool: tool, row: row, set: row.set)
            } else if let row = row as? SfoVersionRow {
                SfoField(tool: tool, row: row, example: row.example, help: row.meaning, set: row.set)
            } else if let row = row as? SfoFlagsRow {
                VStack(alignment: .leading, spacing: 10) { SfoFlags(tool: tool, row: row) }
            }
        }
        .id(row.key)
    }

    /// Titles and descriptions are words, everything else is a code.
    private static func isText(_ row: SfoTextRow) -> Bool { row.isMultiline || (row.key.hasPrefix("TITLE") && row.key != "TITLE_ID") || row.key.hasPrefix("SUB_TITLE") }
}

/// A field with a button that removes the parameter while the user is in it.
private struct SfoField: View {
    let tool: SfoEditorTool
    let row: SfoRow
    var example = ""
    var help = ""
    var typingHelp = ""
    var isText = false
    var lines = 1
    let set: (String) -> Void

    var body: some View {
        let text = Binding { tool.textOf(row) } set: { text in tool.type(in: row) { set(text) } }
        EditorInput(
            row.label, text: text, placeholder: example, help: help, typingHelp: typingHelp, error: row.error, warning: row.hint, isCode: !isText, lines: lines
        ) { hasFocus in
            if hasFocus { IconAction(.trash, t("Remove from the file")) { tool.remove(row) } }
        } takesFocus: { tool.takesFocus(row) }
    }
}

private struct SfoChoiceField: View {
    let tool: SfoEditorTool
    let row: SfoChoiceRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ChoiceInput(row.label, selected: selection, choices: [nil] + row.choices) { $0?.label ?? t("Not in the file") }
            if let problem = row.error ?? row.hint {
                Text(problem).font(.footnote).foregroundStyle(row.error == nil ? palette.warn : palette.bad).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var selection: Binding<SfoOption?> {
        Binding { row.selected } set: { option in if let option { tool.edit { row.choose(option) } } else { tool.remove(row) } }
    }
}

private struct SfoFlags: View {
    let tool: SfoEditorTool
    let row: SfoFlagsRow

    var body: some View {
        VStack(spacing: 4) {
            ForEach(Array(row.switches.enumerated()), id: \.offset) { _, item in
                SwitchRow(item.label, isOn: Binding { item.isOn } set: { isOn in tool.edit { row.set(item, isOn) } })
            }
        }
        EditorInput(t("Whole value"), text: Binding { tool.textOf(row) } set: { text in tool.type(in: row) { row.set(text) } }, error: row.error, warning: row.hint)
        LinkButton(t("Remove from the file"), icon: .trash) { tool.remove(row) }
    }
}

// All parameters

private struct SfoParameterList: View {
    let tool: SfoEditorTool

    var body: some View {
        let rows = tool.state.table
        if !rows.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.key) { i, row in
                    Button { tool.select(row.key) } label: { SfoParameterRow(row: row) }.buttonStyle(RowButtonStyle()).cardPart(isFirst: i == 0, isLast: i == rows.count - 1)
                }
            }
        }
        SecondaryButton(t("Add parameter"), icon: .plus) { tool.startNew() }
    }
}

private struct SfoParameterRow: View {
    let row: SfoTableRow

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                Text(row.key).font(.subheadline.monospaced()).foregroundStyle(palette.accentText).frame(maxWidth: .infinity, alignment: .leading)
                Hint(row.kind + "  " + row.size)
            }
            Text(row.value.isEmpty ? t("Empty") : Texts.inOrder(row.value)).font(.body).foregroundStyle(row.value.isEmpty ? palette.fgMuted : palette.fg).lineLimit(3)
            if !row.label.isEmpty { Hint(row.label) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(.rect)
    }
}

/// Name, type, value and field size of one parameter.
private struct SfoEntrySheet: View {
    let tool: SfoEditorTool

    var body: some View {
        if let editor = tool.entry {
            let key = Binding { tool.entry?.key ?? "" } set: { key in tool.editEntry { $0.setKey(key) } }
            let kind = Binding { editor.kind } set: { kind in tool.editEntry { $0.setKind(kind) } }
            let value = Binding { tool.entry?.value ?? "" } set: { value in tool.editEntry { $0.setValue(value) } }
            let size = Binding { editor.size } set: { size in tool.editEntry { $0.setSize(size) } }
            EditorSheet(editor.heading) {
                EditorInput(t("Name"), text: key, placeholder: "ATTRIBUTE", help: editor.description, takesFocus: { editor.isNew })
                if editor.isNew { SfoKnownNames(tool: tool, editor: editor) }
                ChoiceInput(t("Type"), selected: kind, choices: SfoKind.allCases) { $0.label }
                EditorInput(
                    editor.valueLabel, text: value, help: editor.meaning, error: editor.error, isCode: editor.kind != .text, lines: editor.kind == .number ? 1 : 6
                )
                if editor.hasSize { NumberInput(t("Field size in bytes"), value: size, help: editor.size == nil ? t("Automatic") : "") }
                HStack(spacing: 10) {
                    if !editor.isNew { SecondaryButton(t("Remove"), icon: .trash, isDangerous: true) { tool.editEntry { $0.remove() } } }
                    PrimaryButton(editor.applyLabel, icon: .check, isWide: true) { tool.applyEntry() }
                }
                .padding(.top, 4)
            }
            // A swipe must not take away what the user has entered.
            .interactiveDismissDisabled(editor.isDirty)
        }
    }
}

/// Names of parameters that fit to what the user has typed.
private struct SfoKnownNames: View {
    let tool: SfoEditorTool
    let editor: SfoEntryEditor

    var body: some View {
        let typed = editor.key.trim()
        let names = editor.knownKeys.filter { $0.containsIgnoreCase(typed) && $0 != editor.key }
        if !names.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) { ForEach(names, id: \.self) { name in Chip(name, isSelected: false) { tool.editEntry { $0.setKey(name) } } } }.frame(height: 40)
            }
            .scrollClipDisabled()
        }
    }
}
