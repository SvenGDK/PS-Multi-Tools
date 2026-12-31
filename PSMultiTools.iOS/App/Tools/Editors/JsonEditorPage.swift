import SwiftUI

struct JsonEditorPage: View {
    @Bindable var tool: JsonEditorTool

    var body: some View {
        let state = tool.state
        EditorPage(
            tool: tool, hasFile: state.hasFile, canUndo: state.canUndo, canRedo: state.canRedo, canSave: state.hasUnsavedChanges || state.hasExtras || tool.original == nil,
            undo: tool.undo, redo: tool.redo, save: { tool.save() }
        ) {
            if !state.hasFile {
                JsonStartPage(tool: tool)
            } else if let document = tool.document {
                JsonTextPage(tool: tool, document: document)
            } else {
                JsonValuesPage(tool: tool)
            }
        } commands: {
            EditorCommand(t("Save as"), .fileOutput) { tool.save(asksForPlace: true) }
            EditorCommand(t("Open file"), .folderOpen) { tool.chooseFile() }
            EditorCommand(t("New file"), .filePlus) { tool.leave() }
            if let document = tool.document { EditorCommand(t("Search"), .search) { document.find() } }
            if tool.type === JsonFileType.param {
                EditorCommand(t("Description of the keys (psdevwiki.com)"), .globe) { FileActions.browse("https://www.psdevwiki.com/ps5/Param.json") }
            }
        } extra: {
            if !tool.isTextShown && state.canEditRows { IconAction(.plus, t("Add value")) { tool.startAdding() } }
        }
        .window(isPresented: $tool.isAdding) { JsonAddSheet(tool: tool) }
    }
}

/// The page without a file.
private struct JsonStartPage: View {
    @Bindable var tool: JsonEditorTool

    var body: some View {
        let help = tool.type === JsonFileType.param ? t("Choose the file, the folder of a backup or a PS5 package.") : t("Choose the file or the folder of an app.")
        // The path is long, so it has several lines, but it is only one.
        let path = Binding { tool.path } set: { tool.path = $0.replacingOccurrences(of: "\n", with: "") }
        ScrollContent {
            Hint(tool.info.summary)
            CardSection(t("Open {0}", tool.type.fileName), help: help) {
                FlowRow(spacing: 10) {
                    PrimaryButton(t("Open file"), icon: .file, enabled: !tool.isBusy) { tool.chooseFile() }
                    SecondaryButton(t("Open folder"), icon: .folderOpen, enabled: !tool.isBusy) { tool.chooseFolder() }
                }
            }
            ExpandCard(t("Open from the console"), summary: t("Reads and saves the file over FTP.")) {
                ConsoleField(state: tool.console, enabled: !tool.isBusy)
                EditorInput(t("Full path of the file on the console."), text: path, error: tool.pathError, enabled: !tool.isBusy, lines: 3)
                PrimaryButton(t("Open"), icon: .download, enabled: !tool.isBusy, isWide: true) { tool.openFromConsole() }
            }
            JobPanel(tool: tool)
            GroupTitle(t("Create a new file"))
            ForEach(Array(tool.type.templates.enumerated()), id: \.offset) { _, template in
                ListCard {
                    ListRow(template.name, text: template.description, maxTextLines: 4) {
                        IconPlate(.filePlus, palette.accentText, palette.accentSoft)
                    } action: {
                        tool.create(template)
                    }
                }
            }
        }
    }
}

// The values

/// Wide pages show the groups beside the values, narrow ones above them.
private struct JsonValuesPage: View {
    let tool: JsonEditorTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        if width >= Metrics.widePage {
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        JsonHeader(tool: tool)
                        JsonGroupList(tool: tool)
                    }
                    .padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: Metrics.gap / 2))
                }
                .frame(width: min(320, width * 0.42))
                JsonValueList(tool: tool, hasGroups: false)
            }
        } else {
            JsonValueList(tool: tool, hasGroups: true)
        }
    }
}

private struct JsonHeader: View {
    let tool: JsonEditorTool

    var body: some View {
        AppCard {
            EditorFileHeader(name: tool.state.title.nilIfEmpty ?? tool.type.fileName, place: tool.placeText, isChanged: tool.state.hasUnsavedChanges)
            JsonViewChoice(tool: tool)
        }
    }
}

private struct JsonViewChoice: View {
    let tool: JsonEditorTool

    var body: some View {
        ChipChoice(selected: Binding { tool.isTextShown } set: { if $0 { tool.showText() } else { tool.showValues() } }, choices: [false, true]) { $0 ? t("Text") : t("Values") }
    }
}

private struct JsonGroupList: View {
    let tool: JsonEditorTool

    var body: some View {
        ListCard {
            ForEach(Array(tool.state.groups.enumerated()), id: \.offset) { i, group in
                let isChosen = i == tool.group
                if i > 0 { RowDivider() }
                Button { tool.group = i } label: {
                    HStack(spacing: 10) {
                        Text(group.name).font(.body).foregroundStyle(isChosen ? palette.accentText : palette.fg).frame(maxWidth: .infinity, alignment: .leading)
                        if group.count > 0 { Hint(String(group.count)) }
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(minHeight: 48)
                    .background(isChosen ? palette.accentSoft : .clear)
                    .contentShape(.rect)
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }
}

private struct JsonGroupChips: View {
    let tool: JsonEditorTool

    var body: some View {
        ScrollViewReader { reader in
            ChipLine {
                ForEach(Array(tool.state.groups.enumerated()), id: \.offset) { i, group in
                    Chip(group.count > 0 ? "\(group.name) (\(group.count))" : group.name, isSelected: i == tool.group) { tool.group = i }.id(i)
                }
            }
            .onChange(of: tool.group) { withAnimation(.snappy) { reader.scrollTo(tool.group, anchor: .center) } }
            .onAppear { reader.scrollTo(tool.group, anchor: .center) }
        }
        .padding(.vertical, 8)
        .background(PinnedBackground())
    }
}

/// All values of one group.
private struct JsonValueList: View {
    private static let start = "groups"
    let tool: JsonEditorTool
    /// The names of the groups stand above the values and stay there while the values scroll.
    let hasGroups: Bool
    /// The user has scrolled further than the beginning of the values.
    @State private var isBelowStart = false

    var body: some View {
        let state = tool.state
        let parts = state.groups.at(tool.group).map(JsonRowPart.partsOf) ?? []
        let hasNotices = tool.hasPanel || state.problem != nil || state.hasExtras || !state.issues.isEmpty
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: hasGroups ? .sectionHeaders : []) {
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        if hasGroups { JsonHeader(tool: tool) }
                        JobPanel(tool: tool)
                        JsonNotices(tool: tool)
                    }
                    .padding(.horizontal, Metrics.edge)
                    .padding(.bottom, !hasGroups && hasNotices ? Metrics.gap : 0)
                    .id(JsonEditorTool.top)
                    Color.clear.frame(height: hasGroups ? 4 : 0).id(Self.start)
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -1 } action: { isBelowStart = $0 }
                    Section {
                        ForEach(Array(parts.enumerated()), id: \.element.id) { i, part in
                            JsonRowView(part: part, tool: tool, canEdit: state.canEditRows)
                                .formPart(isFirst: i == 0, isLast: i == parts.count - 1)
                                .padding(.horizontal, Metrics.edge)
                        }
                    } header: {
                        if hasGroups { JsonGroupChips(tool: tool) }
                    }
                }
                .padding(EdgeInsets(top: 6, leading: 0, bottom: 24, trailing: 0))
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: tool.target, initial: true) { showTarget(reader) }
            // The notice tells why the values are locked.
            .onChange(of: state.problem != nil) { if state.problem != nil { scroll(reader, to: JsonEditorTool.top, .top) } }
            // Another group starts with its first value. What stands above the names of the groups stays where it is.
            .onChange(of: tool.group) { if isBelowStart && tool.target == nil { reader.scrollTo(Self.start, anchor: .top) } }
            .onAppear { if let current = tool.current, tool.target == nil { scroll(reader, to: current, .center) } }
        }
    }

    private func showTarget(_ reader: ScrollViewProxy) {
        guard let target = tool.target else { return }
        tool.target = nil
        scroll(reader, to: target, target == JsonEditorTool.top ? .top : .center)
    }

    /// The rows of another group appear with the next frame.
    private func scroll(_ reader: ScrollViewProxy, to id: String, _ anchor: UnitPoint) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(id, anchor: anchor) } }
    }
}

private struct JsonNotices: View {
    let tool: JsonEditorTool

    var body: some View {
        let state = tool.state
        if let problem = state.problem { JsonProblemNotice(tool: tool, problem: problem) }
        if state.hasExtras {
            WarningNotice(t("The file has comments or a comma after the last value. The console may refuse it. Saving removes both."))
        }
        if !state.issues.isEmpty {
            WarningNotice(t("These values look wrong. The console may ignore the file.")) {
                ForEach(Array(state.issues.enumerated()), id: \.offset) { _, issue in
                    Button { tool.showRow(issue.path) } label: {
                        Text(Texts.inOrder(issue.text)).font(.subheadline).foregroundStyle(palette.accentText).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}

/// One line, because the keyboard leaves little room for the text.
private struct JsonProblemNotice: View {
    let tool: JsonEditorTool
    let problem: JsonProblem

    var body: some View {
        HStack(spacing: 10) {
            IconView(.triangleExclamationPoint, size: 20).foregroundStyle(palette.bad)
            Text(Texts.inOrder(problem.description)).font(.subheadline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            LinkButton(t("Show")) { tool.show(problem) }
        }
        .padding(.horizontal, 14)
        .background(palette.badSoft, in: .rect(cornerRadius: Metrics.controlCorner))
    }
}

// The text

private struct JsonTextPage: View {
    let tool: JsonEditorTool
    let document: TextDocument

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    JsonViewChoice(tool: tool)
                    Hint(tool.source?.name ?? tool.type.fileName, maxLines: 1).multilineTextAlignment(.trailing)
                }
                JobPanel(tool: tool)
            }
            .padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 8, trailing: Metrics.edge))
            LongTextField(document, t("Text")).background(palette.bgSunken)
            // Above the text, the notice would move the lines while the user types.
            if let problem = tool.state.problem { JsonProblemNotice(tool: tool, problem: problem).padding(.horizontal, Metrics.edge).padding(.vertical, 8) }
        }
        .onChange(of: document.version) { tool.typed() }
    }
}

/// Adds a value that has no row of its own, for example of a newer firmware.
private struct JsonAddSheet: View {
    @Bindable var tool: JsonEditorTool

    var body: some View {
        EditorSheet(t("Add value")) {
            EditorInput(
                t("Key"), text: $tool.newName, placeholder: "newKey", help: t("A dot separates groups: pubtools.toolVersion."), error: tool.newError, takesFocus: { true }
            )
            EditorInput(t("Value"), text: $tool.newValue, placeholder: t("12, true or text"), help: t("Lists and groups are written as JSON: [1, 2] or { \"a\": 1 }."), lines: 5)
            PrimaryButton(t("Add"), icon: .plus, enabled: tool.newName.isNotBlank, isWide: true) { tool.addValue() }
        }
    }
}
