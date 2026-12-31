import SwiftUI

/// The field for a file that may need others next to it. The user can choose all of them at once. When some are missing, the field asks for them.
struct DiscInput: View {
    private let label: String
    private let source: DiscSource
    private let help: String
    private let enabled: Bool
    private let onFiles: ([StorageFile]) -> Void
    private let onChange: () -> Void

    /// - Parameters:
    ///   - onFiles: The user has chosen another file, maybe with others.
    ///   - onChange: Something about the present file has changed, or the user has removed it.
    init(_ label: String, _ source: DiscSource, help: String, enabled: Bool, onFiles: @escaping ([StorageFile]) -> Void, onChange: @escaping () -> Void) {
        self.label = label
        self.source = source
        self.help = help
        self.enabled = enabled
        self.onFiles = onFiles
        self.onChange = onChange
    }

    var body: some View {
        let file = source.file
        VStack(alignment: .leading, spacing: 10) {
            PickedRow(
                label: label, icon: .disc3, name: file?.name, detail: file.map(placeOf) ?? "", empty: t("Choose file"), error: source.error, help: file == nil ? help : "",
                enabled: enabled,
                onClear: {
                    source.set(nil)
                    onChange()
                },
                action: choose
            )
            if let missing = source.missing {
                MissingFiles(missing: missing, file: file, hasFolder: source.folder != nil, enabled: enabled) { folder in
                    source.use(folder)
                    onChange()
                } onFiles: { files in
                    source.add(files)
                    onChange()
                }
            }
        }
        .comesIntoView(on: source.calls)
    }

    private func choose() {
        Task {
            let files = await AppHost.shared.pickers.files()
            if !files.isEmpty { onFiles(files) }
        }
    }

    /// Size and folder of a file, and how many files the user has chosen with it. The size is that of all of them, because a CUE sheet itself is tiny.
    private func placeOf(_ file: StorageFile) -> String {
        let others = source.others.filter { $0 !== file }
        let count = others.count + 1
        let size = ByteSize.format(others.reduce(file.size) { $0 + $1.size })
        return Texts.listOf([size, file.location.substringBeforeLast("/", ""), count == 1 ? nil : t(count, "{0} selected", "{0} selected", count)])
    }
}

/// Says which files are missing and lets the user open the folder with them, or choose them.
struct MissingFiles: View {
    let missing: MissingFilesException
    /// The file that needs them.
    let file: StorageFile?
    /// False when iOS only shows the app this file and not its folder.
    let hasFolder: Bool
    let enabled: Bool
    let onFolder: (StorageFolder) -> Void
    let onFiles: ([StorageFile]) -> Void

    var body: some View {
        Notice(text, .fileSearch, palette.warn, palette.warnSoft) {
            FlowRow {
                SecondaryButton(hasFolder ? t("Choose folder") : t("Open its folder"), icon: .folderOpen, enabled: enabled) {
                    Task { if let folder = await NearFolderPicker.folder(near: file) { onFolder(folder) } }
                }
                SecondaryButton(t("Add files"), icon: .filePlus, enabled: enabled) {
                    Task {
                        let files = await AppHost.shared.pickers.files()
                        if !files.isEmpty { onFiles(files) }
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    private var text: String {
        guard let file, !hasFolder else { return missing.message }
        return t("{0} needs {1}, but iOS only shows the app the files that you choose.", file.name, Texts.firstOf(missing.names))
    }
}

/// Opens the page of iOS for a folder. It starts at the place of a file, so the user mostly has to confirm only.
@MainActor
private final class NearFolderPicker: NSObject, UIDocumentPickerDelegate {
    private var next: CheckedContinuation<URL?, Never>?

    /// Nil when the user goes back.
    static func folder(near file: StorageFile?) async -> StorageFolder? {
        let place: URL? = switch file {
        case let file as PickedFile: file.url.deletingLastPathComponent()
        case let file as DiskFile: URL(fileURLWithPath: file.path).deletingLastPathComponent()
        default: nil
        }
        guard let url = await NearFolderPicker().choose(place) else { return nil }
        return await inBackground { try? PickedFiles.entry(url) as? StorageFolder }
    }

    private func choose(_ place: URL?) async -> URL? {
        #if DEBUG
        if let urls = TestHooks.takePicked() { return urls.first }
        #endif
        guard let top = Screens.top else { return nil }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.directoryURL = place
        picker.delegate = self
        return await withCheckedContinuation { next in
            self.next = next
            picker.show(on: top)
        }
    }

    private func end(_ url: URL?) {
        next?.resume(returning: url)
        next = nil
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { end(urls.first) }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { end(nil) }
}

/// Shows that the app reads details of a file.
struct ReadingRow: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).tint(palette.accentText)
            Hint(text)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What the app has found out about a file: a short text behind an icon.
struct FactRow: View {
    private let icon: AppIcon
    private let text: String
    private let detail: String
    private let color: Color?

    init(_ icon: AppIcon, _ text: String, detail: String = "", color: Color? = nil) {
        self.icon = icon
        self.text = text
        self.detail = detail
        self.color = color
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            IconView(icon, size: 18).foregroundStyle(color ?? palette.accentText).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(Texts.inOrder(text)).font(.subheadline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                if !detail.isEmpty { Hint(detail) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

struct NameInput: View {
    private let state: NameState
    private let help: String
    private let enabled: Bool

    init(_ state: NameState, help: String = "", enabled: Bool) {
        self.state = state
        self.help = help
        self.enabled = enabled
    }

    var body: some View { TextInput(t("File name"), text: Binding { state.text } set: { state.set($0) }, help: help, error: state.error, enabled: enabled, isCode: true) }
}

/// The last card of a page: where the results go, and the main button.
struct SaveCard<Content: View>: View {
    private let action: String
    private let icon: AppIcon
    private let enabled: Bool
    private let hasOutput: Bool
    private let onStart: () -> Void
    private let content: Content

    /// - Parameter hasOutput: False for a job that changes the chosen file itself.
    init(_ action: String, _ icon: AppIcon, enabled: Bool, hasOutput: Bool = true, onStart: @escaping () -> Void, @ViewBuilder content: () -> Content = { EmptyView() }) {
        self.action = action
        self.icon = icon
        self.enabled = enabled
        self.hasOutput = hasOutput
        self.onStart = onStart
        self.content = content()
    }

    var body: some View {
        AppCard {
            content
            if hasOutput { OutputRow(enabled: enabled) }
            PrimaryButton(action, icon: icon, enabled: enabled, isWide: true, action: onStart)
        }
    }
}

extension View {
    /// Scrolls the page until this view is visible, every time the number changes. It is for places where the user has to do something.
    func comesIntoView(on calls: Int) -> some View { background { ScrollPlace(calls: calls) } }
}

private struct ScrollPlace: UIViewRepresentable {
    final class Place: UIView { var calls = 0 }

    let calls: Int

    func makeUIView(context: Context) -> Place {
        let place = Place()
        place.calls = calls
        place.isUserInteractionEnabled = false
        return place
    }

    func updateUIView(_ place: Place, context: Context) {
        if place.calls == calls { return }
        place.calls = calls
        place.scrollIntoPage()
    }
}

extension UIView {
    /// Moves the page around this view until the view is visible.
    /// - Parameter delay: New parts of a page get their size within the next frames, and the keyboard needs some time to open.
    func scrollIntoPage(after delay: Double = 0.15) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, window != nil else { return }
            var parent = superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            guard let page = parent as? UIScrollView else { return }
            page.scrollRectToVisible(convert(bounds, to: page).insetBy(dx: 0, dy: -12), animated: true)
        }
    }
}
