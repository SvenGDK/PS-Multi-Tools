import SwiftUI
import UniformTypeIdentifiers

/// Opens the file pages of iOS from code that waits for the choice. All functions return nil or an empty list when the user goes back.
@MainActor
final class Pickers {
    private var delegate: PickerDelegate?

    /// - Parameter endings: File name extensions that fit, for example ["pkg"]. Every other file stays gray. Without them the user can choose every file.
    func file(_ endings: [String] = []) async -> StorageFile? { await files(endings, isSingle: true).first }

    func files(_ endings: [String] = [], isSingle: Bool = false) async -> [StorageFile] {
        // Some types of consoles are unknown to iOS, so a list of endings also allows files without a known type.
        let types = endings.isEmpty ? [UTType.item] : endings.compactMap { UTType(filenameExtension: $0) }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types)
        picker.allowsMultipleSelection = !isSingle
        return await read(show(picker)) { try PickedFiles.file($0) }
    }

    func folder() async -> StorageFolder? { await folderUrl().flatMap { url in try? PickedFiles.entry(url) as? StorageFolder } }

    /// The address of a folder, for ``Bookmarks``.
    func folderUrl() async -> URL? { await show(UIDocumentPickerViewController(forOpeningContentTypes: [.folder])).first }

    /// Files and folders for the start page.
    func entries(isFolder: Bool) async -> [StorageEntry] {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: isFolder ? [.folder] : [.item])
        picker.allowsMultipleSelection = !isFolder
        return await read(show(picker)) { try PickedFiles.entry($0) }
    }

    /// Lets the user choose a place and a name for a finished file. Returns false when the user goes back.
    func export(_ file: DiskFile) async -> Bool { await !show(UIDocumentPickerViewController(forExporting: [URL(fileURLWithPath: file.path)], asCopy: true)).isEmpty }

    private func read<T>(_ urls: [URL], _ open: @escaping (URL) throws -> T) async -> [T] {
        if urls.isEmpty { return [] }
        let results = await inBackground { urls.map { url in Result { try open(url) } } }
        let problems = results.compactMap { if case let .failure(error) = $0 { describe(error) } else { nil } }
        if !problems.isEmpty { AppHost.shared.toast(problems.distinct().joined(separator: "\n")) }
        return results.compactMap { try? $0.get() }
    }

    private func show(_ picker: UIDocumentPickerViewController) async -> [URL] {
        #if DEBUG
        if let urls = TestHooks.takePicked() { return urls }
        #endif
        guard let top = await Screens.settledTop() else { return [] }
        let urls = await withCheckedContinuation { next in
            let delegate = PickerDelegate { next.resume(returning: $0) }
            self.delegate = delegate
            picker.delegate = delegate
            picker.show(on: top)
        }
        delegate = nil
        return urls
    }
}

extension UIDocumentPickerViewController {
    /// Another program of iOS fills the page. iOS 17 ends the app when the page is closed before that program is ready, so until then nobody can swipe it away.
    func show(on top: UIViewController) {
        if #unavailable(iOS 26) {
            isModalInPresentation = true
            Task { [weak self] in
                // The page has a loading indicator until the program is there. On an old device that can take a few seconds.
                var wasLoading = false, quiet = 0
                for _ in 0..<200 where quiet < (wasLoading ? 5 : 20) {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard let self else { return }
                    if Self.isLoading(view) {
                        wasLoading = true
                        quiet = 0
                    } else {
                        quiet += 1
                    }
                }
                self?.isModalInPresentation = false
            }
        }
        top.present(self, animated: true)
    }

    private static func isLoading(_ view: UIView) -> Bool { view is UIActivityIndicatorView || view.subviews.contains(where: isLoading) }
}

private final class PickerDelegate: NSObject, UIDocumentPickerDelegate {
    private var onEnd: (([URL]) -> Void)?

    init(_ onEnd: @escaping ([URL]) -> Void) { self.onEnd = onEnd }

    private func end(_ urls: [URL]) {
        onEnd?(urls)
        onEnd = nil
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { end(urls) }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { end([]) }
}

#if DEBUG
/// Lets the UI tests choose files without the page of iOS. Start arguments: -Pick "path1|path2;path3" gives one list of files after the other.
/// Paths without / at the start are below the folder of the app.
@MainActor
enum TestHooks {
    private static var picks: [[URL]] = []

    /// The last list of choices, so tests can choose a line by its title.
    static var openList: (titles: [String], close: (Int?) -> Void)?

    static func start() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-FreshStart") {
            try? FileManager.default.removeItem(at: AppFolders.support.appendingPathComponent("settings.json"))
        }
        if let at = arguments.firstIndex(of: "-Pick"), at + 1 < arguments.count {
            picks = arguments[at + 1].components(separatedBy: ";").map { list in
                list.components(separatedBy: "|").map { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : AppFolders.documents.appendingPathComponent($0) }
            }
        }
        if let at = arguments.firstIndex(of: "-Theme"), at + 1 < arguments.count, let theme = ThemeChoice(rawValue: arguments[at + 1]) { AppHost.shared.settings.update { $0.theme = theme } }
        if arguments.contains("-NoAnimations") { UIView.setAnimationsEnabled(false) }
    }

    static func takePicked() -> [URL]? { picks.isEmpty ? nil : picks.removeFirst() }
}
#endif
