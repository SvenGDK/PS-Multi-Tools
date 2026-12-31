import Foundation

/// A newer version of the app.
struct NewVersion: Hashable {
    /// For example 17.1.0.
    let name: String
    /// What is new, "" when the list has no notes.
    let notes: String
    /// Address of the file for iPhone and iPad.
    let file: String
}

/// Looks for new versions of the app. The user installs them, the app only tells about them.
enum UpdateCheck {
    static let releases = "https://github.com/SvenGDK/PS-Multi-Tools/releases"
    private static let list = "https://raw.githubusercontent.com/SvenGDK/PS-Multi-Tools/main/LatestBuild.json"

    /// The newer version, or nil when this one is up to date. A version without a file for iOS is no update for the app.
    /// - Parameters:
    ///   - own: Version of this app, for example 17.0.0.
    ///   - read: Reads a page, nil when it does not exist.
    static func find(
        _ own: String, operation: Operation? = nil, read: (_ url: String, _ operation: Operation?) throws -> String? = { try Web.text($0, operation: $1) }
    ) throws -> NewVersion? {
        guard let text = try read(list, operation) else { throw UserException(t("The version information is not available.")) }
        let list = JsonText.objectOf(text)
        let name = list?.text("version").trim() ?? ""
        guard let list, numbersOf(name) != nil else { throw UserException(t("The version information is damaged.")) }
        if !isNewer(name, own) { return nil }
        guard let file = list.obj("packages")?.obj("ios")?.text("url"), file.hasPrefix("https://"), Web.isAddress(file) else { return nil }
        return NewVersion(name: name, notes: list.text("notes").trim(), file: file)
    }

    /// Compares versions by their numbers. 17.1 and 17.1.0 are the same. A text that is no version is never newer.
    static func isNewer(_ version: String, _ than: String) -> Bool {
        guard let a = numbersOf(version) else { return false }
        // Versions for tests can have a word behind the number, for example 17.0.0-test.
        guard let b = numbersOf(than) ?? numbersOf(String(than.trim().prefix { $0.isAsciiDigit || $0 == "." }).trimStart(".").trimEnd(".")) else { return true }
        for place in 0..<max(a.count, b.count) {
            let (first, second) = (a.at(place) ?? 0, b.at(place) ?? 0)
            if first != second { return first > second }
        }
        return false
    }

    /// The 1 to 4 numbers of a version, nil for other texts.
    private static func numbersOf(_ version: String) -> [Int]? {
        let parts = version.trim().split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { $0.allSatisfy(\.isAsciiDigit) ? Int32($0).map { Int($0) } : nil }
        return parts.count <= 4 && numbers.count == parts.count ? numbers : nil
    }
}
