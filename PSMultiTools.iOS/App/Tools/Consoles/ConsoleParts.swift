import SwiftUI

/// What the tools for the files of a PS5 have in common.
class Ps5FilesTool: Tool {
    /// Shows why a job cannot start. The log of the job before it has nothing to do with that.
    func refuse(_ reason: String) {
        log.clear()
        result = ToolResult(reason, state: .bad)
    }

    /// Removes the message of a finished job when the user goes on with something else.
    func forgetResult() {
        if isBusy { return }
        log.clear()
        result = nil
    }

    /// The complete address of a console, or nil.
    /// - Parameter isHidden: True when the field stands in a closed card, so its error has to appear elsewhere, too.
    func addressOf(_ console: ConsoleState, isHidden: Bool) -> ConsoleAddress? {
        let address = console.require()
        if address == nil && isHidden { refuse([console.hostError, console.portError].compactMap { $0 }.joined(separator: " ")) }
        return address
    }

    /// Reads from the console. The page shows what has arrived, so there is no message at the end.
    /// - Parameter isPulled: The user has pulled a list down. Then iOS shows its wheel, and the page does not move to the progress.
    /// - Returns: False when it has failed or was cancelled.
    @discardableResult
    func read(_ title: String, isPulled: Bool, _ work: @escaping (Operation) throws -> Void) async -> Bool {
        // Only longer jobs ask for the local network themselves.
        if isPulled, await !NetworkPermission.isAllowed() {
            refuse(describe(LocalNetworkException()))
            return false
        }
        return await perform(title, kind: isPulled ? .short : .console) {
            try work($0)
            return nil
        } != nil
    }
}

/// The original files that a tool has saved before its changes, newest first.
@MainActor @Observable
final class ConsoleBackupList {
    @ObservationIgnored private let toolId: String
    private(set) var items: [ConsoleBackup] = []

    init(_ toolId: String) { self.toolId = toolId }

    /// Reads the list again: at every visit of the page, because the user can delete backups in the Files app, and after every change.
    func refresh() async {
        let store = AppHost.shared.backups, toolId = toolId
        items = await inBackground { store.list(toolId) }
    }

    /// Lets the user choose a backup. With a single one there is nothing to choose.
    func choose() async -> ConsoleBackup? {
        if items.count < 2 { return items.first }
        return await AppHost.shared.dialogs.choose(t("Restore a backup"), items.map { DialogChoice(value: $0, title: $0.title, text: $0.host) })
    }
}

/// Offers the backups of a tool. Before the first change there is nothing to show.
struct ConsoleBackupCard: View {
    let backups: ConsoleBackupList
    let enabled: Bool
    let onRestore: () -> Void

    var body: some View {
        if let newest = backups.items.first {
            ExpandCard(t("Backups"), summary: newest.title) {
                Hint(ConsoleBackups.helpFor(backups.items))
                VStack(alignment: .leading, spacing: 2) {
                    Text(Texts.inOrder(newest.title)).font(.body).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                    Hint(newest.host)
                }
                SecondaryButton(t("Restore a backup"), icon: .rotateCcw, enabled: enabled, action: onRestore)
            }
        }
    }
}

/// The numbered steps of a task that the user does on the console and on this device.
struct NumberedSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(String(index + 1))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accentText)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(palette.accentSoft, in: .circle)
                    Text(Texts.inOrder(step)).font(.subheadline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The input line for a title ID. The keyboard starts with capital letters.
struct TitleIdInput: View {
    private static let length = 9
    private static let titleId = Pattern("[A-Z]{4}[0-9]{5}")

    private let label: String
    @Binding private var text: String
    private let placeholder: String
    private let help: String
    private let error: String?
    private let enabled: Bool
    private let onSearch: (() -> Void)?
    @FocusState private var isFocused: Bool

    /// - Parameter onSearch: The keyboard gets a button that calls it.
    init(_ label: String, text: Binding<String>, placeholder: String = "", help: String = "", error: String? = nil, enabled: Bool = true, onSearch: (() -> Void)? = nil) {
        self.label = label
        _text = text
        self.placeholder = placeholder
        self.help = help
        self.error = error
        self.enabled = enabled
        self.onSearch = onSearch
    }

    var body: some View {
        FieldFrame(label: label, help: help, error: error, isFocused: isFocused) {
            TextField(label, text: $text, prompt: Text(placeholder).foregroundStyle(palette.fgMuted))
                .font(.callout.monospaced())
                .foregroundStyle(enabled ? palette.fg : palette.fgDisabled)
                .focused($isFocused)
                .keyboardType(.asciiCapable)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
                .submitLabel(onSearch == nil ? .done : .search)
                .onSubmit { onSearch?() }
                .environment(\.layoutDirection, .leftToRight)
                .disabled(!enabled)
                .accessibilityLabel(label)
        }
        .onChange(of: text) {
            let clean = Self.clean(text)
            if clean != text { text = clean }
        }
    }

    /// Capital letters without blanks. A longer text from the clipboard, for example a content ID, only leaves its title ID.
    private static func clean(_ text: String) -> String {
        let capital = Texts.withoutMarks(text).trim().uppercased()
        return capital.count <= length ? capital : titleId.find(capital)?.value ?? String(capital.prefix(length))
    }
}

/// Finds a file that the user has chosen once again after a restart of the app.
enum FileBookmarks {
    /// The address for the settings, nil when iOS gives none.
    static func save(_ file: StorageFile) -> String? {
        switch file {
        case let file as PickedFile: try? Bookmarks.save(file.url)
        case let file as DiskFile: try? Bookmarks.save(URL(fileURLWithPath: file.path))
        default: nil
        }
    }

    /// Nil when the file is gone. Looks at the drive, so it belongs on a worker thread.
    static func file(_ address: String) -> StorageFile? {
        var isOld = false
        guard let data = Data(base64Encoded: address), let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isOld) else { return nil }
        return (try? PickedFiles.file(url)).flatMap { $0.size > 0 ? $0 : nil }
    }
}

extension StateValue {
    /// Hands every change to the page. Several changes within a moment arrive as the last one.
    @MainActor
    func follow(_ take: @escaping @MainActor (T) -> Void) -> Closeable {
        observe { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { if let self { take(self.value) } } } }
    }
}
