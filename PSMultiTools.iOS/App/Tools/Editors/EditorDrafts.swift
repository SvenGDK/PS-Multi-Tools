import Foundation

/// A file with changes that the user has not saved yet.
struct EditorDraft: Codable, Equatable {
    /// The file with the changes, as Base64.
    let content: String
    /// The file without them, nil for a new one.
    var original: String?
    var name = ""
    /// The bookmark of the file, nil for a new one.
    var address: String?
    /// Its place on the console, when it comes from there.
    var consolePath: String?
    /// The bookmark of the folder of the backup that gets the file.
    var backup: String?

    static func encode(_ data: [UInt8]) -> String { Data(data).base64EncodedString() }

    static func decode(_ text: String) -> [UInt8]? { Data(base64Encoded: text).map { [UInt8]($0) } }
}

/// Keeps the changes of an editor in the folder of the app, because iOS can end an app in the background at any time. Editors write when the user leaves the page or
/// stops typing.
@MainActor
final class DraftStore {
    /// Time after the last change until the draft is written.
    static let wait = Duration.milliseconds(1500)
    private nonisolated static let writer = DispatchQueue(label: "drafts")

    private let file: URL
    private var last: EditorDraft?

    init(_ tool: String) { file = AppFolders.support.appendingPathComponent("drafts/\(tool).json") }

    func read() -> EditorDraft? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        do {
            last = try JSONDecoder().decode(EditorDraft.self, from: data)
        } catch {
            AppLog.error("Drafts", "The draft is damaged", error)
        }
        return last
    }

    /// Replaces the draft. Nil removes it.
    func write(_ draft: EditorDraft?) {
        if draft == last { return }
        last = draft
        let file = file
        Self.writer.async {
            guard let draft else {
                try? FileManager.default.removeItem(at: file)
                return
            }
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(draft).write(to: file, options: .atomic)
            } catch {
                AppLog.error("Drafts", "The draft could not be saved", error)
            }
        }
    }
}
