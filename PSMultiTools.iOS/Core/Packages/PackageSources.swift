import Foundation

extension Closeable {
    /// Closes the source when the block fails, so nobody has to know how far the opening of a file came.
    func closeOnError<R>(_ block: (Self) throws -> R) rethrows -> R {
        do {
            return try block(self)
        } catch {
            close()
            throw error
        }
    }
}

extension StorageFolder {
    /// Opens a file of the folder by its name, or gives nil when it does not exist.
    var neighbors: (String) throws -> RandomSource? { { try (self.find($0) as? StorageFile)?.open() } }
}

/// Finds the files of a package by their names. The exact name counts first, then the same one in upper or lower case. When a name exists twice, the
/// first file counts.
struct NameIndex<T> {
    private var exact: [String: T] = [:]
    private var simple: [String: T] = [:]

    init(_ items: [T] = [], _ name: (T) -> String) {
        for item in items {
            let name = name(item)
            if exact[name] == nil { exact[name] = item }
            let key = name.lowercased()
            if simple[key] == nil { simple[key] = item }
        }
    }

    subscript(_ name: String) -> T? { exact[name] ?? simple[name.lowercased()] }
}

extension String {
    /// Without the byte order mark and the zero bytes that text files of the consoles can have at their ends.
    func trimMarks() -> String { trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}\0")) }

    /// True when the text has signs that nobody can see, as names from damaged tables do.
    var hasControlSigns: Bool { unicodeScalars.contains(where: isControlSign) }

    /// For IDs from damaged packages. A replacement character stands for each sign that nobody can see, such as a zero byte.
    var withVisibleSigns: String { hasControlSigns ? String(String.UnicodeScalarView(unicodeScalars.map { isControlSign($0) ? "\u{FFFD}" : $0 })) : self }
}

private func isControlSign(_ sign: Unicode.Scalar) -> Bool { sign.value < 32 || (127...159).contains(sign.value) }

/// Dates in the headers and parameters of packages.
enum PackageDates {
    /// 20200131 becomes "2020-01-31". Nil when the digits are no date.
    static func of(_ digits: String) -> String? {
        let signs = Array(digits.utf8)
        guard signs.count == 8, signs.allSatisfy({ (48...57).contains($0) }), !digits.hasPrefix("0000") else { return nil }
        let parts = [digits.prefix(4), digits.dropFirst(4).prefix(2), digits.suffix(2)].map(String.init)
        // Some time zones have skipped a day, so the check needs one without such gaps.
        let calendar = Calendar(identifier: .gregorian)
        let date = DateComponents(calendar: calendar, timeZone: TimeZone(secondsFromGMT: 0), year: Int(parts[0]), month: Int(parts[1]), day: Int(parts[2]))
        return date.isValidDate ? parts.joined(separator: "-") : nil
    }
}
