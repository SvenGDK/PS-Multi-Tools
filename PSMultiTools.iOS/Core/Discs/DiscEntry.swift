import Foundation

/// A file or folder on a disc.
struct DiscEntry: CustomStringConvertible {
    /// Path with "/", for example "PSP_GAME/PARAM.SFO".
    let path: String
    let isFolder: Bool
    /// Size in bytes, 0 for folders.
    let size: Int
    /// First 2048-byte sector. -1 when the file system does not tell it (UDF).
    let firstSector: Int
    /// All parts of the file. Files over 4 GB have more than one.
    let parts: [DiscPart]

    var name: String { path.substringAfterLast("/") }

    /// The content as source. Closing it does not close the image.
    func openIn(_ data: RandomSource) -> RandomSource { PartsSource(source: data, parts: parts) }

    /// The first bytes of the file. Fails when they are not in the image, because the sizes in a damaged image can be wrong.
    func readFrom(_ data: RandomSource, _ count: Int) throws -> [UInt8] {
        var left = count
        for part in parts {
            let wanted = min(left, part.length)
            if part.offset + wanted > data.size { throw EOFException() }
            left -= wanted
        }
        if left > 0 { throw EOFException() }
        return try openIn(data).readAt(0, count)
    }

    var description: String { path }
}

/// A file system on a disc. It reads a folder when somebody asks for it, and remembers the content.
class DiscFileSystem {
    /// Longest path of a folder that is opened. A damaged image may contain folders that lead deeper and deeper.
    private static let maxPath = 4096

    let volumeLabel: String
    private let lock = Lock()
    /// The content of folders and the entries of all folders that are known, by their path in small letters.
    private var contents: [String: [DiscEntry]] = [:]
    private var folders: [String: DiscEntry]

    /// - Parameter root: Its path is empty.
    init(_ volumeLabel: String, _ root: DiscEntry) {
        self.volumeLabel = volumeLabel
        folders = ["": root]
    }

    /// Content of one folder, "" for the root. Nil when the folder does not exist. Upper and lower case do not matter.
    final func list(_ folder: String) throws -> [DiscEntry]? {
        try lock.run {
            let key = folder.lowercased()
            if folders[key] == nil {
                // The folders above name the ones that are in them.
                let parts = key.split(separator: "/")
                for depth in 0..<parts.count where try content(parts.prefix(depth).joined(separator: "/")) == nil { return nil }
            }
            return try content(key)
        }
    }

    private func content(_ key: String) throws -> [DiscEntry]? {
        if let content = contents[key] { return content }
        guard let folder = folders[key] else { return nil }
        let content = folder.path.utf16.count > Self.maxPath ? [] : try read(folder)
        contents[key] = content
        for entry in content where entry.isFolder {
            let path = entry.path.lowercased()
            if folders[path] == nil { folders[path] = entry }
        }
        return content
    }

    /// Reads the entries of a folder from the disc.
    func read(_ folder: DiscEntry) throws -> [DiscEntry] { [] }

    /// A text with one byte for each letter or, when it is wide, with two. Wrong letters become the replacement character.
    static func text(_ data: [UInt8], _ offset: Int, _ count: Int, isWide: Bool) -> String {
        isWide ? LegacyText.utf16(data, offset, count, isBigEndian: true) : data.text(offset, count, encoding: .isoLatin1)
    }
}
