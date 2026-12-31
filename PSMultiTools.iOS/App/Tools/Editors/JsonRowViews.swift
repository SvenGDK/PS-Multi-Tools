import SwiftUI

/// A piece of the list of values. Long lists of languages and countries have one piece for each entry, so only the visible ones are built.
struct JsonRowPart: Identifiable {
    enum Content {
        case missing(JsonRow)
        case text(JsonTextRow)
        case raw(JsonRawRow)
        case choice(JsonChoiceRow)
        case toggle(JsonSwitchRow)
        case list(JsonListRow)
        case intents(JsonIntentsRow)
        case languages(JsonLanguagesRow)
        case title(JsonLanguagesRow, JsonTitleEntry)
        case languageActions(JsonLanguagesRow)
        case ages(JsonAgesRow)
        case age(JsonAgesRow, JsonAgeEntry)
        case ageActions(JsonAgesRow)
        /// The end of the values without a field of their own.
        case others
    }

    let id: String
    let content: Content

    private init(_ id: String, _ content: Content) {
        self.id = id
        self.content = content
    }

    static func partsOf(_ group: JsonRowGroup) -> [JsonRowPart] { group.rows.flatMap(partsOf) + (group.isOthers ? [JsonRowPart("", .others)] : []) }

    private static func partsOf(_ row: JsonRow) -> [JsonRowPart] {
        if !row.isSet { return [JsonRowPart(row.id, .missing(row))] }
        switch row {
        case let row as JsonTextRow: return [JsonRowPart(row.id, .text(row))]
        case let row as JsonRawRow: return [JsonRowPart(row.id, .raw(row))]
        case let row as JsonChoiceRow: return [JsonRowPart(row.id, .choice(row))]
        case let row as JsonSwitchRow: return [JsonRowPart(row.id, .toggle(row))]
        case let row as JsonListRow: return [JsonRowPart(row.id, .list(row))]
        case let row as JsonIntentsRow: return [JsonRowPart(row.id, .intents(row))]
        case let row as JsonLanguagesRow:
            let titles = row.entries.map { JsonRowPart(entryId(row, $0.language), .title(row, $0)) }
            return [JsonRowPart(row.id, .languages(row))] + titles + [JsonRowPart(row.id + "\n", .languageActions(row))]
        case let row as JsonAgesRow:
            let ages = row.entries.map { JsonRowPart(entryId(row, $0.country), .age(row, $0)) }
            return [JsonRowPart(row.id, .ages(row))] + ages + [JsonRowPart(row.id + "\n", .ageActions(row))]
        default: return []
        }
    }

    static func entryId(_ row: JsonRow, _ region: JsonRegion) -> String { row.id + "\n" + region.code }
}

/// Draws a piece of the list. While the text of the file has an error, the values are locked.
struct JsonRowView: View {
    let part: JsonRowPart
    let tool: JsonEditorTool
    let canEdit: Bool

    var body: some View {
        switch part.content {
        case let .missing(row): MissingRow(row.label, t("Not set"), enabled: canEdit) { tool.add(row) }
        case let .text(row): JsonField(tool: tool, row: row, meaning: row.meaning, canEdit: canEdit, set: row.set)
        case let .raw(row): JsonField(tool: tool, row: row, lines: 8, canEdit: canEdit, set: row.set)
        case let .choice(row): JsonChoiceView(tool: tool, row: row, canEdit: canEdit)
        case let .toggle(row): JsonSwitchView(tool: tool, row: row, canEdit: canEdit)
        case let .list(row): JsonListView(tool: tool, row: row, canEdit: canEdit)
        case let .intents(row): JsonIntentsView(tool: tool, row: row, canEdit: canEdit)
        case let .languages(row): JsonLanguagesTop(tool: tool, row: row, canEdit: canEdit)
        case let .title(row, entry): JsonTitleField(tool: tool, row: row, entry: entry, canEdit: canEdit)
        case let .languageActions(row): JsonLanguagesBottom(tool: tool, row: row, canEdit: canEdit)
        case let .ages(row): JsonValueHead(tool: tool, row: row, canEdit: canEdit)
        case let .age(row, entry): JsonAgeView(tool: tool, row: row, entry: entry, canEdit: canEdit)
        case let .ageActions(row): JsonAgesBottom(tool: tool, row: row, canEdit: canEdit)
        case .others:
            VStack(alignment: .leading, spacing: 4) {
                Hint(t("Values without a field of their own. They are kept unchanged."))
                LinkButton(t("Add value"), icon: .plus, enabled: canEdit) { tool.startAdding() }
            }
        }
    }
}

/// Name, explanation and the button to remove a value that has more than one field.
private struct JsonValueHead: View {
    let tool: JsonEditorTool
    let row: JsonRow
    let canEdit: Bool

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Heading(row.label)
                if let help = row.help { Hint(help) }
                ErrorText(row.error)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            JsonRemoveButton(tool: tool, row: row, canEdit: canEdit)
        }
    }
}

private struct JsonRemoveButton: View {
    let tool: JsonEditorTool
    let row: JsonRow
    let canEdit: Bool

    var body: some View { IconAction(.trash, t("Remove value"), enabled: canEdit) { tool.edit(row.remove) } }
}

/// A field with the name of the key while the user is in it. The button to remove the value is there then, too.
private struct JsonField: View {
    let tool: JsonEditorTool
    let row: JsonRow
    var meaning = ""
    var lines = 1
    let canEdit: Bool
    let set: (String) -> Void

    var body: some View {
        let text = Binding { tool.textOf(row) } set: { text in tool.edit { set(text) } }
        let help = [meaning, row.help ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        let name = row.hasOwnLabel ? row.keyName : ""
        EditorInput(row.label, text: text, help: help, typingHelp: name, error: row.isInvalid ? row.error : nil, warning: row.error, enabled: canEdit, lines: lines) { hasFocus in
            if hasFocus { JsonRemoveButton(tool: tool, row: row, canEdit: canEdit) }
        } takesFocus: { tool.takesFocus(row) } onFocus: { tool.current = row.id }
    }
}

private struct JsonWarning: View {
    let text: String?

    var body: some View { if let text { Text(text).font(.footnote).foregroundStyle(palette.warn).fixedSize(horizontal: false, vertical: true) } }
}

private struct JsonChoiceView: View {
    let tool: JsonEditorTool
    let row: JsonChoiceRow
    let canEdit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ChoiceInput(row.label, selected: selection, choices: [nil] + row.choices, help: row.help ?? "", enabled: canEdit, detail: detailOf) { $0?.label ?? t("Not set") }
            JsonWarning(text: row.error)
        }
    }

    /// The value itself, for the people who know it.
    private func detailOf(_ choice: JsonChoice?) -> String { choice.map { $0.text == $0.label ? "" : $0.text } ?? "" }

    private var selection: Binding<JsonChoice?> {
        Binding { row.selected } set: { choice in tool.edit { if let choice { row.choose(choice) } else { row.remove() } } }
    }
}

private struct JsonSwitchView: View {
    let tool: JsonEditorTool
    let row: JsonSwitchRow
    let canEdit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SwitchRow(row.label, isOn: Binding { row.isOn } set: { isOn in tool.edit { row.set(isOn) } }, help: row.help ?? "", enabled: canEdit)
                JsonRemoveButton(tool: tool, row: row, canEdit: canEdit)
            }
            JsonWarning(text: row.error)
        }
    }
}

private struct JsonListView: View {
    let tool: JsonEditorTool
    let row: JsonListRow
    let canEdit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            JsonValueHead(tool: tool, row: row, canEdit: canEdit)
            ForEach(row.entries, id: \.index) { entry in
                let text = Binding { tool.textOf(row, String(entry.index)) } set: { text in tool.edit { row.set(entry, text) } }
                EditorInput("\(row.label) \(entry.index + 1)", text: text, warning: entry.error, enabled: canEdit) { _ in
                    IconAction(.x, t("Remove entry"), enabled: canEdit) { tool.edit { row.removeEntry(entry) } }
                } onFocus: { tool.current = row.id }
            }
            LinkButton(t("Add entry"), icon: .plus, enabled: canEdit) { tool.edit(row.addEntry) }
        }
    }
}

private struct JsonIntentsView: View {
    let tool: JsonEditorTool
    let row: JsonIntentsRow
    let canEdit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            JsonValueHead(tool: tool, row: row, canEdit: canEdit)
            ForEach(row.entries, id: \.index) { entry in
                let selected = Binding { entry.selected } set: { choice in tool.edit { row.choose(entry, choice) } }
                HStack(alignment: .bottom, spacing: 6) {
                    ChoiceInput("\(row.label) \(entry.index + 1)", selected: selected, choices: entry.choices, enabled: canEdit) { $0.label }
                    IconAction(.x, t("Remove entry"), enabled: canEdit) { tool.edit { row.removeEntry(entry) } }.padding(.bottom, 2)
                }
            }
            LinkButton(t("Add entry"), icon: .plus, enabled: canEdit) { tool.edit(row.addEntry) }
        }
    }
}

/// Asks for one of the languages or countries that the file does not have.
@MainActor
private func choose(_ title: String, _ regions: [JsonRegion], _ add: @escaping (JsonRegion) -> Void) {
    Task { if let region = await AppHost.shared.dialogs.choose(title, regions.map { DialogChoice(value: $0, title: $0.description) }) { add(region) } }
}

// Titles

private struct JsonLanguagesTop: View {
    let tool: JsonEditorTool
    let row: JsonLanguagesRow
    let canEdit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            JsonValueHead(tool: tool, row: row, canEdit: canEdit)
            ChoiceInput(
                t("Default language"), selected: Binding { row.default } set: { language in tool.edit { if let language { row.setDefault(language) } } },
                choices: (row.default == nil ? [nil] : []) + row.languages, enabled: canEdit
            ) { $0?.description ?? "" }
        }
    }
}

private struct JsonTitleField: View {
    let tool: JsonEditorTool
    let row: JsonLanguagesRow
    let entry: JsonTitleEntry
    let canEdit: Bool

    var body: some View {
        let text = Binding { tool.textOf(row, entry.language.code) } set: { text in tool.edit { row.set(entry, text) } }
        EditorInput(entry.language.description, text: text, enabled: canEdit, isCode: false) { hasFocus in
            if hasFocus { IconAction(.trash, t("Remove language"), enabled: canEdit) { tool.edit { row.removeLanguage(entry) } } }
        } onFocus: { tool.current = JsonRowPart.entryId(row, entry.language) }
    }
}

private struct JsonLanguagesBottom: View {
    let tool: JsonEditorTool
    let row: JsonLanguagesRow
    let canEdit: Bool

    var body: some View {
        FlowRow(spacing: 20) {
            if !row.free.isEmpty {
                LinkButton(t("Add language"), icon: .plus, enabled: canEdit) { choose(t("Add language"), row.free) { language in tool.edit { row.addLanguage(language) } } }
                LinkButton(t("Add all"), enabled: canEdit) { tool.edit(row.addAll) }
            }
            if row.entries.count > 1 { LinkButton(t("One title for all"), icon: .languages, enabled: canEdit, action: askForAll) }
        }
    }

    private func askForAll() {
        Task {
            let title = await AppHost.shared.dialogs.prompt(t("One title for all"), t("Title"), value: row.mainTitle, action: t("Apply"), text: row.setAllText)
            if let title { tool.edit { row.setAll(title) } }
        }
    }
}

// Ages

private struct JsonAgeView: View {
    let tool: JsonEditorTool
    let row: JsonAgesRow
    let entry: JsonAgeEntry
    let canEdit: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.country.name).font(.body).foregroundStyle(palette.fg)
                if let error = entry.error { ErrorText(error) } else { Text(entry.country.code).font(.footnote.monospaced()).foregroundStyle(palette.fgMuted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let text = Binding { tool.textOf(row, entry.country.code) } set: { age in tool.edit { row.set(entry, age) } }
            JsonAgeInput(country: entry.country.name, text: text, isWrong: entry.error != nil, enabled: canEdit) { tool.current = JsonRowPart.entryId(row, entry.country) }
            IconAction(.x, t("Remove country"), enabled: canEdit) { tool.edit { row.removeCountry(entry) } }
        }
    }
}

/// A small field for an age. The country stands beside it, so it needs no label above.
private struct JsonAgeInput: View {
    let country: String
    @Binding var text: String
    let isWrong: Bool
    let enabled: Bool
    let onFocus: () -> Void
    @FocusState private var hasFocus: Bool

    var body: some View {
        TextField(t("Age"), text: Binding { text } set: { if $0 != text { text = $0 } })
            .font(.body)
            .foregroundStyle(enabled ? palette.fg : palette.fgDisabled)
            .multilineTextAlignment(.center)
            .keyboardType(.numberPad)
            .focused($hasFocus)
            .disabled(!enabled)
            .padding(.horizontal, 8)
            .frame(width: 72)
            .frame(minHeight: 44)
            .background(palette.bgSunken, in: .rect(cornerRadius: Metrics.controlCorner))
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.controlCorner)
                    .strokeBorder(isWrong ? palette.bad : hasFocus ? palette.accent : palette.lineStrong, lineWidth: hasFocus ? 1.5 : 1)
            }
            .accessibilityLabel(Texts.titled(country, t("Age")))
            .onChange(of: hasFocus) { if hasFocus { onFocus() } }
    }
}

private struct JsonAgesBottom: View {
    let tool: JsonEditorTool
    let row: JsonAgesRow
    let canEdit: Bool

    var body: some View {
        FlowRow(spacing: 20) {
            if !row.free.isEmpty {
                LinkButton(t("Add country"), icon: .plus, enabled: canEdit) { choose(t("Add country"), row.free) { country in tool.edit { row.addCountry(country) } } }
                LinkButton(t("Add all"), enabled: canEdit) { tool.edit(row.addAll) }
            }
            if row.entries.count > 1 { LinkButton(t("One age for all"), icon: .listChecks, enabled: canEdit, action: askForAll) }
        }
    }

    private func askForAll() {
        Task {
            let age = await AppHost.shared.dialogs.prompt(
                t("One age for all"), t("Age"), value: String(row.defaultAge), action: t("Apply"), text: row.setAllText, isCode: true, check: JsonRules.age
            )
            if let age { tool.edit { _ = row.setAll(age) } }
        }
    }
}
