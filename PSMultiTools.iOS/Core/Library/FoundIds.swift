import Foundation

/// Remembers title IDs that only the search in the complete image found. This search takes long and is needed once per file.
final class FoundIds: @unchecked Sendable {
    private static let fileName = "found-ids.txt"
    private static let maxSize = 16 << 20

    private let folder: StorageFolder
    /// The lines of the file, nil until somebody asks for an ID.
    private let lines = Atomic<[String]?>(nil)

    /// - Parameter folder: A folder of the app.
    init(folder: StorageFolder) { self.folder = folder }

    /// The ID of an unchanged file, or nil.
    func find(_ file: StorageFile) -> String? {
        let end = markOf(file)
        return lines.run { known in
            let all = known ?? read()
            known = all
            return all.first { $0.hasSuffix(end) }.map { String($0.dropLast(end.count)) }
        }
    }

    func add(_ file: StorageFile, _ id: String) throws {
        let place = "\t" + placeOf(file)
        let line = id + markOf(file)
        try lines.run { known in
            let all = (known ?? read()).filter { !$0.hasSuffix(place) } + [line]
            try folder.write(Self.fileName, all.map { $0 + "\n" }.joined().utf8Bytes)
            known = all
        }
    }

    /// The search can be repeated, so a file that cannot be read is no problem.
    private func read() -> [String] {
        guard let data = try? (folder.find(Self.fileName) as? StorageFile)?.readAll(maxSize: Self.maxSize) else { return [] }
        return data.text().components(separatedBy: "\n").filter { !$0.isEmpty }
    }

    private func markOf(_ file: StorageFile) -> String { "\t\(file.size)\t\(file.modified)\t" + placeOf(file) }

    private func placeOf(_ file: StorageFile) -> String { file.location.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ") }
}
