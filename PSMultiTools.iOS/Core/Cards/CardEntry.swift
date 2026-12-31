import Foundation

/// A file or folder on a memory card.
struct CardEntry: Hashable {
    /// Path with "/", without one at the start.
    let path: String
    let isFolder: Bool
    /// Size in bytes, nil for folders.
    let size: Int?
    /// Time of the last change as stored on the card (UTC), nil when it is not valid.
    let modified: Date?

    var name: String { CardPath.split(path).name }
}

/// What is known about a memory card.
struct CardInfo: Hashable {
    /// Size in bytes without error correction data.
    let size: Int
    /// Free space in bytes.
    let free: Int
    let pageSize: Int
    /// Pages that are erased together.
    let pagesPerBlock: Int
    /// True when the file also stores the error correction data of the pages.
    let hasEcc: Bool
}

/// Paths on a memory card. All of them use "/", "" is the root folder.
enum CardPath {
    static let maxNameLength = 31

    static func parts(_ path: String) -> [String] { path.unicodeScalars.split { $0 == "/" || $0 == "\\" }.map { String($0) } }

    /// "/A//B/" becomes "A/B". Names can begin and end with a space, so spaces stay.
    static func clean(_ path: String) -> String { parts(path).joined(separator: "/") }

    static func join(_ folder: String, _ name: String) -> String { folder.isEmpty ? name : folder + "/" + name }

    /// The folder and the name.
    static func split(_ path: String) -> (folder: String, name: String) {
        let clean = clean(path)
        return (clean.substringBeforeLast("/", ""), clean.substringAfterLast("/"))
    }

    static func parent(_ path: String) -> String { split(path).folder }

    /// Error text for a name that a memory card cannot store, or nil.
    static func problem(_ name: String) -> String? {
        if name.isEmpty { return t("Enter a name.") }
        if name.utf16.count > maxNameLength { return t("Names on a memory card can have at most {0} characters.", maxNameLength) }
        if name == "." || name == ".." { return t("This name is reserved.") }
        if name.unicodeScalars.contains(where: { !(" "..."~").contains($0) || "/\\*?".unicodeScalars.contains($0) }) {
            return t("Only digits, simple symbols and letters without accents are allowed.")
        }
        return nil
    }

    static func checkName(_ name: String) throws {
        if let problem = problem(name) { throw UserException(t("\"{0}\" cannot be stored on a memory card. {1}", name, problem)) }
    }
}
