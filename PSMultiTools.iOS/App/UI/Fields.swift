import SwiftUI

/// The frame of all input lines: a label above, the line, and below it the error, else the warning, else the help.
struct FieldFrame<Content: View>: View {
    let label: String
    var help = ""
    var error: String?
    var warning: String?
    var isFocused = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !label.isEmpty { Text(label).font(.footnote.weight(.medium)).foregroundStyle(palette.fgDim).lineLimit(2).accessibilityHidden(true) }
            content
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .background(palette.bgSunken, in: .rect(cornerRadius: Metrics.controlCorner))
                .overlay { RoundedRectangle(cornerRadius: Metrics.controlCorner).strokeBorder(error?.isEmpty == false ? palette.bad : isFocused ? palette.accent : palette.lineStrong, lineWidth: isFocused ? 1.5 : 1) }
            if let error, !error.isEmpty { ErrorText(error) } else if let warning, !warning.isEmpty { Text(warning).font(.footnote).foregroundStyle(palette.warn) } else if !help.isEmpty { Hint(help) }
        }
    }
}

/// An input line.
struct TextInput<Trailing: View>: View {
    private let label: String
    @Binding private var text: String
    private let placeholder: String
    private let help: String
    private let error: String?
    private let warning: String?
    private let enabled: Bool
    private let isCode: Bool
    private let lines: Int
    private let keyboard: UIKeyboardType
    private let trailing: Trailing
    @FocusState private var isFocused: Bool

    /// - Parameters:
    ///   - isCode: Paths, addresses and IDs. They run from left to right in every language and are not corrected.
    ///   - lines: More than one for a longer text.
    init(_ label: String, text: Binding<String>, placeholder: String = "", help: String = "", error: String? = nil, warning: String? = nil, enabled: Bool = true, isCode: Bool = false, lines: Int = 1, keyboard: UIKeyboardType = .default, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.label = label
        _text = text
        self.placeholder = placeholder
        self.help = help
        self.error = error
        self.warning = warning
        self.enabled = enabled
        self.isCode = isCode
        self.lines = lines
        self.keyboard = keyboard
        self.trailing = trailing()
    }

    var body: some View {
        FieldFrame(label: label, help: help, error: error, warning: warning, isFocused: isFocused) {
            HStack(spacing: 4) {
                TextField(label, text: Binding { text } set: { let clean = Texts.withoutMarks($0); if clean != text { text = clean } }, prompt: Text(placeholder).foregroundStyle(palette.fgMuted), axis: lines > 1 ? .vertical : .horizontal)
                    .lineLimit(lines > 1 ? min(lines, 3)...lines : 1...1)
                    .font(isCode ? .callout.monospaced() : .body)
                    .foregroundStyle(enabled ? palette.fg : palette.fgDisabled)
                    .focused($isFocused)
                    .keyboardType(keyboard)
                    .autocorrectionDisabled(isCode || keyboard != .default)
                    .textInputAutocapitalization(isCode || keyboard != .default ? .never : .sentences)
                    .submitLabel(.done)
                    .environment(\.layoutDirection, isCode ? .leftToRight : Texts.current.isRightToLeft ? .rightToLeft : .leftToRight)
                    .padding(.vertical, lines > 1 ? 12 : 0)
                    .disabled(!enabled)
                    .accessibilityLabel(label)
                trailing
            }
        }
        .onChange(of: isFocused) { if isFocused && isCode { PlainSigns.use() } }
    }
}

/// iOS changes " and -- into typographic signs while the user types. In code and in values for a console they would be wrong.
@MainActor
enum PlainSigns {
    /// Switches this off for the field that the user is in.
    static func use() { UIApplication.shared.sendAction(#selector(UIResponder.usePlainSigns), to: nil, from: nil, for: nil) }

    static func use(in field: UITextView) {
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.spellCheckingType = .no
    }

    static func use(in field: UITextField) {
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.spellCheckingType = .no
    }
}

private extension UIResponder {
    /// The user is in this field already, so the keyboard has to read its settings again.
    @objc func usePlainSigns() {
        if let field = self as? UITextField, field.smartQuotesType != .no {
            PlainSigns.use(in: field)
            field.reloadInputViews()
        } else if let field = self as? UITextView, field.smartQuotesType != .no {
            PlainSigns.use(in: field)
            field.reloadInputViews()
        }
    }
}

/// The input line of a search or filter.
struct SearchInput: View {
    @Binding var text: String
    let placeholder: String
    var takesFocus = false
    @FocusState private var isFocused: Bool

    var body: some View {
        FieldFrame(label: "", isFocused: isFocused) {
            HStack(spacing: 10) {
                IconView(.search, size: 20).foregroundStyle(palette.fgMuted)
                TextField(placeholder, text: Binding { text } set: { text = Texts.withoutMarks($0) }, prompt: Text(placeholder).foregroundStyle(palette.fgMuted))
                    .foregroundStyle(palette.fg)
                    .focused($isFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                if !text.isEmpty { IconAction(.x, t("Clear")) { text = "" } }
            }
        }
        .onAppear { if takesFocus { isFocused = true } }
        .onChange(of: isFocused) { if isFocused { PlainSigns.use() } }
    }
}

/// An input line that hides its text.
struct PasswordInput: View {
    private let label: String
    @Binding private var text: String
    private let help: String
    private let error: String?
    private let enabled: Bool
    @FocusState private var isFocused: Bool

    init(_ label: String, text: Binding<String>, help: String = "", error: String? = nil, enabled: Bool = true) {
        self.label = label
        _text = text
        self.help = help
        self.error = error
        self.enabled = enabled
    }

    var body: some View {
        FieldFrame(label: label, help: help, error: error, isFocused: isFocused) {
            // Without a content type of its own, iOS would offer to save a password for the app.
            SecureField(label, text: $text, prompt: Text("")).foregroundStyle(palette.fg).focused($isFocused).textContentType(.init(rawValue: "")).disabled(!enabled)
        }
    }
}

/// An input line for whole numbers. Nil stands for an empty line.
struct NumberInput: View {
    private let label: String
    @Binding private var value: Int?
    private let help: String
    private let error: String?
    private let enabled: Bool

    init(_ label: String, value: Binding<Int?>, help: String = "", error: String? = nil, enabled: Bool = true) {
        self.label = label
        _value = value
        self.help = help
        self.error = error
        self.enabled = enabled
    }

    var body: some View {
        let text = Binding { value.map(String.init) ?? "" } set: { (new: String) in value = Int(new.compactMap { $0.wholeNumberValue }.prefix(9).map(String.init).joined()) }
        TextInput(label, text: text, help: help, error: error, enabled: enabled, keyboard: .numberPad)
    }
}

/// A list that opens at the line.
struct ChoiceInput<T: Hashable>: View {
    private let label: String
    @Binding private var selected: T
    private let choices: [T]
    private let help: String
    private let enabled: Bool
    private let detail: (T) -> String
    private let text: (T) -> String

    init(_ label: String, selected: Binding<T>, choices: [T], help: String = "", enabled: Bool = true, detail: @escaping (T) -> String = { _ in "" }, text: @escaping (T) -> String) {
        self.label = label
        _selected = selected
        self.choices = choices
        self.help = help
        self.enabled = enabled
        self.detail = detail
        self.text = text
    }

    var body: some View {
        FieldFrame(label: label, help: help) {
            Menu {
                Picker(label, selection: $selected) {
                    ForEach(choices, id: \.self) { choice in
                        let more = detail(choice)
                        if more.isEmpty { Text(text(choice)).tag(choice) } else { Text(text(choice) + "\n" + more).tag(choice) }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(text(selected)).font(.body).foregroundStyle(enabled ? palette.fg : palette.fgDisabled).multilineTextAlignment(.leading).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                    IconView(.chevronDown, size: 18).foregroundStyle(palette.fgDim)
                }
                .padding(.vertical, 10)
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .disabled(!enabled)
            .accessibilityLabel(label)
            .accessibilityValue(text(selected))
        }
    }
}

/// Two to five short choices side by side.
struct ChipChoice<T: Hashable>: View {
    @Binding private var selected: T
    private let choices: [T]
    private let enabled: Bool
    private let icon: ((T) -> AppIcon)?
    private let text: (T) -> String

    init(selected: Binding<T>, choices: [T], enabled: Bool = true, icon: ((T) -> AppIcon)? = nil, text: @escaping (T) -> String) {
        _selected = selected
        self.choices = choices
        self.enabled = enabled
        self.icon = icon
        self.text = text
    }

    var body: some View { FlowRow { ForEach(choices, id: \.self) { choice in Chip(text(choice), isSelected: choice == selected, enabled: enabled, icon: icon?(choice)) { selected = choice } } } }
}

struct Chip: View {
    private let text: String
    private let isSelected: Bool
    private let enabled: Bool
    private let icon: AppIcon?
    private let action: () -> Void

    init(_ text: String, isSelected: Bool, enabled: Bool = true, icon: AppIcon? = nil, action: @escaping () -> Void) {
        self.text = text
        self.isSelected = isSelected
        self.enabled = enabled
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { IconView(icon, size: 17) }
                Text(text).font(.subheadline.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(!enabled ? palette.fgDisabled : isSelected ? palette.accentText : palette.fgDim)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(isSelected ? palette.accentSoft : palette.bgControl, in: .rect(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(isSelected ? palette.accentSelection : palette.line) }
            .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A line of chips that scrolls to the side.
struct ChipLine<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { content }.padding(.horizontal, Metrics.edge) }.scrollClipDisabled()
    }
}

/// A switch with its name and an explanation.
struct SwitchRow: View {
    private let label: String
    @Binding private var isOn: Bool
    private let help: String
    private let enabled: Bool

    init(_ label: String, isOn: Binding<Bool>, help: String = "", enabled: Bool = true) {
        self.label = label
        _isOn = isOn
        self.help = help
        self.enabled = enabled
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.body).foregroundStyle(enabled ? palette.fg : palette.fgDisabled)
                if !help.isEmpty { Hint(help) }
            }
        }
        .tint(palette.accent)
        .frame(minHeight: 44)
        .disabled(!enabled)
    }
}

/// A chosen file with the error of the last check.
@MainActor @Observable
final class FileState {
    private(set) var file: StorageFile?
    var error: String?

    func set(_ value: StorageFile?) {
        file = value
        error = nil
    }

    /// The file, or nil with an error at the field when none is chosen.
    func require() -> StorageFile? {
        if file == nil { error = t("Choose a file.") }
        return file
    }
}

/// A chosen folder. With a key the app remembers it for the next start.
@MainActor @Observable
final class FolderState {
    @ObservationIgnored private let key: String?
    private(set) var folder: StorageFolder?
    /// The bookmark of the folder, "" without one. See ``Bookmarks``.
    private(set) var address = ""
    var error: String?
    /// The user has chosen another folder or none, so a late answer about the old one does not count.
    @ObservationIgnored private var isChanged = false
    /// Called when the remembered folder appears after a while, because its drive is slow.
    @ObservationIgnored var onLate: () -> Void = {}

    init(_ key: String? = nil) {
        self.key = key
        guard let key, let saved = AppHost.shared.settings.value(key) else { return }
        let found = RememberedFolder.open(saved) { [weak self] found in
            guard let self, !isChanged else { return }
            show(found, saved)
            if folder != nil { onLate() }
        }
        if let found { show(found, saved) }
    }

    /// The folder can be gone, for example with its USB drive. Then the field stays empty.
    private func show(_ found: Result<DiskFolder, Error>, _ saved: String) {
        guard case let .success(found) = found else { return }
        folder = found
        address = saved
        error = nil
    }

    func set(_ value: StorageFolder?) {
        isChanged = true
        folder = value
        address = ""
        error = nil
        if let folder = value as? DiskFolder { address = (try? Bookmarks.save(URL(fileURLWithPath: folder.path, isDirectory: true))) ?? "" }
        if let key { AppHost.shared.settings.setValue(key, address.isEmpty ? nil : address) }
    }

    func clear() { set(nil) }

    func require() -> StorageFolder? {
        if folder == nil { error = t("Choose a folder.") }
        return folder
    }
}

/// Several chosen files in their order.
@MainActor @Observable
final class FilesState {
    private(set) var files: [StorageFile] = []
    var error: String?

    func set(_ value: [StorageFile]) {
        files = value
        error = nil
    }

    func add(_ value: [StorageFile]) {
        files += value.filter { new in !files.contains { $0.identity == new.identity } }
        error = nil
    }

    func remove(_ file: StorageFile) { files.removeAll { $0 === file } }

    func require() -> [StorageFile]? {
        if files.isEmpty { error = t("Add at least one file.") }
        return files.isEmpty ? nil : files
    }
}

/// The line that shows a chosen file or folder and opens the picker of the system.
struct PickedRow: View {
    let label: String
    let icon: AppIcon
    let name: String?
    var detail = ""
    /// What the line says before the choice.
    let empty: String
    var error: String?
    var help = ""
    var enabled = true
    /// Takes the choice back. Nil for a line without this button.
    var onClear: (() -> Void)?
    let action: () -> Void

    var body: some View {
        FieldFrame(label: label, help: help, error: error) {
            HStack(spacing: 4) {
                Button(action: action) {
                    HStack(spacing: 12) {
                        IconView(icon, size: 22).foregroundStyle(name == nil ? palette.fgMuted : palette.accentText)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(name.map(Texts.inOrder) ?? empty).font(.body).foregroundStyle(name == nil ? palette.fgMuted : palette.fg).lineLimit(2)
                            if name != nil && !detail.isEmpty && detail != name { Hint(detail, maxLines: 2) }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 10)
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .accessibilityLabel(label.isEmpty ? empty : label)
                .accessibilityValue(name ?? empty)
                if name != nil, let onClear { IconAction(.x, t("Remove"), enabled: enabled, action: onClear) }
            }
        }
    }
}

struct FileInput: View {
    private let label: String
    private let state: FileState
    private let help: String
    private let enabled: Bool
    private let canClear: Bool
    private let endings: [String]
    private let onChange: (StorageFile?) -> Void

    /// - Parameter endings: File name extensions that fit. Without them the user can choose every file.
    init(_ label: String, _ state: FileState, help: String = "", enabled: Bool = true, canClear: Bool = false, endings: [String] = [], onChange: @escaping (StorageFile?) -> Void = { _ in }) {
        self.label = label
        self.state = state
        self.help = help
        self.enabled = enabled
        self.canClear = canClear
        self.endings = endings
        self.onChange = onChange
    }

    var body: some View {
        let file = state.file
        let place = file.map { $0.location.contains("/") ? $0.location.substringBeforeLast("/") : "" }
        PickedRow(
            label: label, icon: .file, name: file?.name, detail: file.map { Texts.listOf([ByteSize.format($0.size), place]) } ?? "", empty: t("Choose file"), error: state.error, help: help, enabled: enabled,
            onClear: canClear ? { state.set(nil); onChange(nil) } : nil
        ) {
            Task {
                guard let file = await AppHost.shared.pickers.file(endings) else { return }
                state.set(file)
                onChange(file)
            }
        }
    }
}

struct FolderInput: View {
    private let label: String
    private let state: FolderState
    private let help: String
    private let enabled: Bool
    private let canClear: Bool
    private let onChange: (StorageFolder?) -> Void

    init(_ label: String, _ state: FolderState, help: String = "", enabled: Bool = true, canClear: Bool = false, onChange: @escaping (StorageFolder?) -> Void = { _ in }) {
        self.label = label
        self.state = state
        self.help = help
        self.enabled = enabled
        self.canClear = canClear
        self.onChange = onChange
    }

    var body: some View {
        PickedRow(label: label, icon: .folder, name: state.folder?.name, detail: state.folder?.location ?? "", empty: t("Choose folder"), error: state.error, help: help, enabled: enabled, onClear: canClear ? { state.clear(); onChange(nil) } : nil) {
            Task {
                guard let folder = await AppHost.shared.pickers.folder() else { return }
                state.set(folder)
                onChange(folder)
            }
        }
    }
}

/// A list of files with buttons to add and remove.
struct FilesInput: View {
    private let label: String
    private let state: FilesState
    private let help: String
    private let enabled: Bool
    private let endings: [String]
    private let onChange: () -> Void

    init(_ label: String, _ state: FilesState, help: String = "", enabled: Bool = true, endings: [String] = [], onChange: @escaping () -> Void = {}) {
        self.label = label
        self.state = state
        self.help = help
        self.enabled = enabled
        self.endings = endings
        self.onChange = onChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(palette.fgDim)
            if !help.isEmpty { Hint(help) }
            if !state.files.isEmpty {
                VStack(spacing: 0) {
                    ForEach(state.files, id: \.identity) { file in
                        HStack(spacing: 4) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Texts.inOrder(file.name)).font(.subheadline).foregroundStyle(palette.fg).lineLimit(2)
                                Hint(ByteSize.format(file.size))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                            IconAction(.x, t("Remove"), enabled: enabled) {
                                state.remove(file)
                                onChange()
                            }
                        }
                        .padding(.leading, 14)
                    }
                }
                .background(palette.bgSunken, in: .rect(cornerRadius: Metrics.controlCorner))
                .overlay { RoundedRectangle(cornerRadius: Metrics.controlCorner).strokeBorder(palette.lineStrong) }
            }
            SecondaryButton(t("Add files"), icon: .plus, enabled: enabled) {
                Task {
                    let files = await AppHost.shared.pickers.files(endings)
                    if files.isEmpty { return }
                    state.add(files)
                    onChange()
                }
            }
            ErrorText(state.error)
        }
    }
}

/// Shows where results are saved and lets the user choose another folder for all tools.
struct OutputRow: View {
    var enabled = true

    var body: some View {
        let output = AppHost.shared.output
        PickedRow(label: t("Save to"), icon: .folderOutput, name: output.label, empty: t("Choose folder"), enabled: enabled, onClear: output.isUsual ? nil : { try? output.choose(nil) }) {
            Task {
                guard let url = await AppHost.shared.pickers.folderUrl() else { return }
                do { try output.choose(url) } catch { AppHost.shared.toast(describe(error)) }
            }
        }
    }
}

extension [StorageEntry] {
    /// Only the files of a shared or opened selection.
    var onlyFiles: [StorageFile] { compactMap { $0 as? StorageFile } }
}
