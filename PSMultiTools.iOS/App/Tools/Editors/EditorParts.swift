import SwiftUI

/// The page of an editor: undo and redo in the bar at the top, a menu for the rest, and the button to save at the lower edge.
struct EditorPage<Content: View, Commands: View, Extra: View>: View {
    let tool: Tool
    let hasFile: Bool
    let canUndo: Bool
    let canRedo: Bool
    /// False while nothing has changed.
    let canSave: Bool
    let undo: () -> Void
    let redo: () -> Void
    let save: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let commands: Commands
    /// More buttons beside the one to save.
    @ViewBuilder let extra: Extra

    var body: some View {
        let isReady = canSave && !tool.isBusy
        PageFrame(tool.info.name) {
            content.editorBar(isShown: hasFile) {
                PrimaryButton(t("Save"), icon: .save, enabled: isReady, isWide: true, action: save).keyboardShortcut("s")
                extra
            }
        } actions: {
            if hasFile {
                BarAction(.undo2, t("Undo"), action: undo).disabled(!canUndo).keyboardShortcut("z")
                BarAction(.redo2, t("Redo"), action: redo).disabled(!canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
                Menu {
                    // The button at the lower edge is hidden while the user types.
                    EditorCommand(t("Save"), .save, action: save).disabled(!isReady)
                    commands
                } label: {
                    Image(icon: .ellipsisVertical)
                }
                .accessibilityLabel(t("More options"))
            }
        }
    }
}

/// An entry of a menu.
struct EditorCommand: View {
    private let text: String
    private let icon: AppIcon
    private let action: () -> Void

    init(_ text: String, _ icon: AppIcon, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.action = action
    }

    var body: some View { Button(action: action) { Label { Text(text) } icon: { Image(icon: icon) } } }
}

extension View {
    /// The main action of a page with a long content. It stays at the lower edge. While the user types, the room above the keyboard belongs to the fields.
    func editorBar(isShown: Bool = true, @ViewBuilder _ bar: () -> some View) -> some View { modifier(EditorBar(isShown: isShown, bar: bar())) }

    /// Draws one card behind several parts of a long form, so only the visible parts are built.
    func formPart(isFirst: Bool, isLast: Bool) -> some View {
        padding(EdgeInsets(top: isFirst ? 16 : 7, leading: 16, bottom: isLast ? 16 : 7, trailing: 16))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // The corners of the other parts lie outside of the visible area.
                RoundedRectangle(cornerRadius: Metrics.corner).fill(palette.bgCard).strokeBorder(palette.line)
                    .padding(EdgeInsets(top: isFirst ? 0 : -2 * Metrics.corner, leading: 0, bottom: isLast ? 0 : -2 * Metrics.corner, trailing: 0))
            }
            .clipped()
    }
}

private struct EditorBar<Bar: View>: ViewModifier {
    let isShown: Bool
    let bar: Bar
    @State private var hasKeyboard = false

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isShown && !hasKeyboard {
                    HStack(spacing: 6) { bar }
                        .frame(maxWidth: Metrics.column)
                        .padding(.horizontal, Metrics.edge)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background { palette.solid.overlay(palette.bgCard).ignoresSafeArea(edges: .bottom) }
                        .overlay(alignment: .top) { RowDivider() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { hasKeyboard = Self.isLarge($0) }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in hasKeyboard = false }
    }

    /// With a real keyboard, iOS only shows a low bar with a few buttons.
    private static func isLarge(_ message: Notification) -> Bool { (message.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect).map { $0.height > 140 } ?? false }
}

/// The background of the page behind a part that stays at its place while the content scrolls below it.
struct PinnedBackground: View {
    var body: some View {
        GeometryReader { area in
            let place = area.frame(in: .global)
            let screen = Screens.window?.bounds.size ?? place.size
            palette.background.frame(width: screen.width, height: screen.height).offset(x: -place.minX, y: -place.minY)
        }
        .clipped()
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Name and place of the open file.
struct EditorFileHeader: View {
    let name: String
    let place: String
    let isChanged: Bool

    var body: some View {
        HStack(spacing: 12) {
            IconPlate(.fileText, palette.accentText, palette.accentSoft, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(Texts.inOrder(name)).font(.headline).foregroundStyle(palette.fg).lineLimit(2)
                Hint(place, maxLines: 2)
                if isChanged { Text(t("Unsaved changes")).font(.footnote).foregroundStyle(palette.warn) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A value that the file does not have. A tap adds it.
struct MissingRow: View {
    private let label: String
    private let text: String
    private let enabled: Bool
    private let action: () -> Void

    init(_ label: String, _ text: String, enabled: Bool = true, action: @escaping () -> Void) {
        self.label = label
        self.text = text
        self.enabled = enabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Texts.inOrder(label)).font(.body).foregroundStyle(enabled ? palette.fgDim : palette.fgDisabled)
                    Text(text).font(.footnote).foregroundStyle(enabled ? palette.fgMuted : palette.fgDisabled)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                IconView(.plus, size: 20).foregroundStyle(enabled ? palette.accentText : palette.fgDisabled)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityHint(t("Add"))
    }
}

/// An input line that knows whether the user is in it, so a button or a longer explanation only appears while it is needed. Otherwise it is a ``TextInput``.
struct EditorInput<Trailing: View>: View {
    private let label: String
    @Binding private var text: String
    private let placeholder: String
    private let help: String
    private let typingHelp: String
    private let error: String?
    private let warning: String?
    private let enabled: Bool
    private let isCode: Bool
    private let lines: Int
    private let keyboard: UIKeyboardType
    private let takesFocus: () -> Bool
    private let onFocus: () -> Void
    private let trailing: (Bool) -> Trailing
    @FocusState private var hasFocus: Bool

    /// - Parameters:
    ///   - typingHelp: Stands in front of the help while the user is in the field.
    ///   - isCode: Values that no dictionary knows. iOS neither corrects them nor changes their quotes and hyphens.
    ///   - trailing: Gets true while the user is in the field.
    ///   - takesFocus: Asked once. True opens the keyboard for the field.
    init(
        _ label: String, text: Binding<String>, placeholder: String = "", help: String = "", typingHelp: String = "", error: String? = nil, warning: String? = nil,
        enabled: Bool = true, isCode: Bool = true, lines: Int = 1, keyboard: UIKeyboardType = .default,
        @ViewBuilder trailing: @escaping (Bool) -> Trailing = { _ in EmptyView() }, takesFocus: @escaping () -> Bool = { false }, onFocus: @escaping () -> Void = {}
    ) {
        self.label = label
        _text = text
        self.placeholder = placeholder
        self.help = help
        self.typingHelp = typingHelp
        self.error = error
        self.warning = warning
        self.enabled = enabled
        self.isCode = isCode
        self.lines = lines
        self.keyboard = keyboard
        self.takesFocus = takesFocus
        self.onFocus = onFocus
        self.trailing = trailing
    }

    var body: some View {
        let isLong = lines > 1
        let shownHelp = [hasFocus ? typingHelp : "", help].filter { !$0.isEmpty }.joined(separator: "\n")
        FieldFrame(label: label, help: shownHelp, error: error, warning: warning, isFocused: hasFocus) {
            HStack(spacing: 4) {
                TextField(label, text: plainText, prompt: Text(placeholder).foregroundStyle(palette.fgMuted), axis: isLong ? .vertical : .horizontal)
                    .lineLimit(isLong ? min(lines, 3)...lines : 1...1)
                    .font(isCode ? .callout.monospaced() : .body)
                    .foregroundStyle(enabled ? palette.fg : palette.fgDisabled)
                    .focused($hasFocus)
                    .keyboardType(keyboard)
                    .autocorrectionDisabled(isCode)
                    .textInputAutocapitalization(isCode ? .never : .sentences)
                    .submitLabel(isLong ? .return : .done)
                    .environment(\.layoutDirection, isCode || !Texts.current.isRightToLeft ? .leftToRight : .rightToLeft)
                    .padding(.vertical, isLong ? 12 : 0)
                    .disabled(!enabled)
                    .accessibilityLabel(label)
                trailing(hasFocus)
            }
        }
        .onChange(of: hasFocus) {
            if !hasFocus { return }
            if isCode { PlainSigns.use() }
            onFocus()
        }
        .task {
            guard takesFocus() else { return }
            // The field has to be on the screen first.
            try? await Task.sleep(for: .milliseconds(150))
            hasFocus = true
        }
    }

    /// Texts from the clipboard can have hidden marks of the app.
    private var plainText: Binding<String> {
        Binding { text } set: {
            let clean = Texts.withoutMarks($0)
            if clean != text { text = clean }
        }
    }
}

/// A window that slides up from below, with a title and a button to close it.
struct EditorSheet<Content: View>: View {
    private let title: String
    private let content: Content
    @Environment(\.dismiss) private var dismiss

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.gap) { content }
                    .padding(EdgeInsets(top: 8, leading: Metrics.edge, bottom: 20, trailing: Metrics.edge))
                    .frame(maxWidth: Metrics.column)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.solid)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("Close")) { dismiss() } } }
        }
        // The short messages of the app would be hidden behind this window.
        .overlay(alignment: .bottom) { ToastView() }
        .themed
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// Saves a new file at a place that the user chooses. iOS moves it there and lets the app go on with it, so the next time it is saved without a question.
@MainActor
final class NewFilePicker: NSObject, UIDocumentPickerDelegate {
    /// Keeps the picker until the user has decided.
    private static var current: NewFilePicker?
    private var onEnd: (([URL]) -> Void)?

    /// Nil when the user goes back.
    static func save(_ name: String, _ data: [UInt8]) async throws -> StorageFile? {
        let folder = TemporaryFiles.folder
        let source = try await inBackgroundThrowing { try folder.folder(UUID().uuidString).write(name, data) }
        guard let file = source as? DiskFile, let place = try await ask(URL(fileURLWithPath: file.path)) else {
            quietly { try source.delete() }
            return nil
        }
        return try await inBackgroundThrowing { try PickedFiles.file(place) }
    }

    private static func ask(_ file: URL) async throws -> URL? {
        #if DEBUG
        if let place = TestHooks.takePicked()?.first {
            try? FileManager.default.removeItem(at: place)
            try FileManager.default.moveItem(at: file, to: place)
            return place
        }
        #endif
        guard let top = Screens.top else { return nil }
        let urls = await withCheckedContinuation { (next: CheckedContinuation<[URL], Never>) in
            let delegate = NewFilePicker()
            delegate.onEnd = { next.resume(returning: $0) }
            current = delegate
            let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: false)
            picker.delegate = delegate
            picker.show(on: top)
        }
        current = nil
        return urls.first
    }

    private func end(_ urls: [URL]) {
        onEnd?(urls)
        onEnd = nil
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { end(urls) }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { end([]) }
}
