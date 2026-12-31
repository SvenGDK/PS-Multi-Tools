import Foundation

/// A file of a CUE sheet as the renaming needs it. Files in other folders keep their names.
struct SheetEntry {
    let name: String
    let track: Int
    let isInFolder: Bool
}

/// A CUE sheet with the names of its files, in their order.
struct Sheet {
    let files: [SheetEntry]
    let trackCount: Int
    var hasData = true
}

/// Knows which files belong together and how their names are built.
enum RenameFiles {
    /// The names of a folder, prepared for a search. Comparing each file with all others takes too long in a folder with thousands of files.
    final class Index {
        private let names: [String]
        private var parts: [String: [String]] = [:]

        init(_ names: [String]) {
            self.names = names
            for name in names { if let stem = RenameFiles.stemOfPart(name) { parts[Self.key(stem, name), default: []].append(name) } }
        }

        /// Files next to a disc image by the name in front of their extension. The numbers are their places in the folder.
        private lazy var companions: [String: [Int]] = {
            var found: [String: [Int]] = [:]
            for (i, name) in names.enumerated() where companionExtensions.contains(FileNames.ending(name)) {
                found[FileNames.stem(name).lowercased(), default: []].append(i)
            }
            return found
        }()

        private static func key(_ stem: String, _ name: String) -> String { (isPackage(name) ? "pkg/" : "iso/") + stem.lowercased() }

        /// The files of a split package or image that a name is a part of. Empty when it stands alone: "Update_2.pkg" without "Update_0.pkg" is a normal file.
        func partsOf(_ name: String) -> [String] {
            guard let stem = stemOfPart(name), let found = parts[Self.key(stem, name)] else { return [] }
            if isPackage(name) && (found.count < 2 || !found.contains { $0.hasSuffixIgnoreCase("_0.pkg") }) { return [] }
            return found.sortedBy { $0.uppercased() }
        }

        /// Covers, keys and similar files with the same name: "Game.jpg" and "Game.iso.jpg".
        func companionsOf(_ name: String, _ stem: String) -> [String] {
            let own = name.lowercased()
            return Set([stem.lowercased(), own]).flatMap { companions[$0] ?? [] }.sorted().map { names[$0] }.filter { $0.lowercased() != own }
        }
    }

    /// Files next to a disc image that are found by its name.
    private static let companionExtensions: Set<String> = [
        ".jpg", ".jpeg", ".png", ".webp", ".key", ".dkey", ".ird", ".sbi", ".cu2", ".toc", ".lsd", ".sub", ".ccd", ".img", ".mds",
        ".md5", ".sha1", ".sfv", ".txt", ".nfo", ".xml",
    ]

    private static let fileLine = Pattern("(\\uFEFF?[ \\t]*FILE[ \\t]+)(\"[^\"\\r]*\"|[^\(blanks)]+)([ \\t]+[A-Za-z0-9_]+[ \\t]*\\r?)", ignoreCase: true)

    /// The name of a split file without its number, for example "Game" of "Game_0.pkg" and "Game.iso.0". Nil for other names.
    static func stemOfPart(_ name: String) -> String? {
        // Folders can have thousands of files, so this does not use a pattern.
        guard let last = name.utf8.last, (48...57).contains(last) || last == 71 || last == 103 else { return nil }
        let signs = Array(name.utf8)
        let isPackage = stands(".pkg", signs, before: signs.count)
        let end = isPackage ? signs.count - 4 : signs.count
        if isPackage && stands("_sc", signs, before: end) { return String(decoding: signs[..<(end - 3)], as: UTF8.self) }
        var start = end
        while start > 0, (48...57).contains(signs[start - 1]) { start -= 1 }
        let mark = isPackage ? "_" : ".iso."
        if !(1...3).contains(end - start) || !stands(mark, signs, before: start) { return nil }
        return String(decoding: signs[..<(start - mark.utf8.count)], as: UTF8.self)
    }

    /// True when a text in small letters stands in front of a place, also in capital letters.
    private static func stands(_ text: String, _ signs: [UInt8], before end: Int) -> Bool {
        let start = end - text.utf8.count
        if start < 0 { return false }
        for (i, sign) in text.utf8.enumerated() {
            let own = signs[start + i]
            if ((65...90).contains(own) ? own + 32 : own) != sign { return false }
        }
        return true
    }

    /// See ``Index/partsOf(_:)``.
    static func partsOf(_ name: String, _ names: [String]) -> [String] { Index(names).partsOf(name) }

    /// See ``Index/companionsOf(_:_:)``.
    static func companionsOf(_ name: String, _ stem: String, _ names: [String]) -> [String] { Index(names).companionsOf(name, stem) }

    /// New name of a file that belongs to an entry: the stem is replaced, everything behind it stays.
    static func newNameFor(_ name: String, _ oldStem: String, _ newStem: String) -> String {
        newStem + (name.hasPrefixIgnoreCase(oldStem) ? String(name.dropFirst(oldStem.count)) : FileNames.split(name).ending)
    }

    /// New names of the track files of a sheet, as Redump names them. Nil for a file that keeps its name.
    static func trackNames(_ sheet: Sheet, _ newStem: String) -> [String?] {
        sheet.files.map { file in
            if !file.isInFolder { return nil }
            let number = sheet.files.count == 1 ? "" : " (Track " + String(file.track).padStart(sheet.trackCount > 9 ? 2 : 1, "0") + ")"
            return newStem + number + FileNames.split(file.name).ending
        }
    }

    /// Replaces the file names in a sheet. All other bytes stay as they are, also in old code pages.
    static func replaceNames(_ data: [UInt8], _ sheet: Sheet, _ names: [String?]) -> [UInt8] {
        let form = SheetForm(data)
        var lines = form.units.split(separator: 10, omittingEmptySubsequences: false).map(Array.init)
        let found = lines.enumerated().compactMap { i, line in fileLine.matchEntire(String(decoding: line, as: UTF16.self)).map { (line: i, match: $0) } }
        // A sheet can name the same file in several lines. Then the names tell which one is meant.
        let isInOrder = found.count == names.count
        for (i, place) in found.enumerated() {
            let old = place.match[2].trimStart("\"").trimEnd("\"").substringAfterLast("/").substringAfterLast("\\")
            guard let index = isInOrder ? i : sheet.files.firstIndex(where: { $0.name.equalsIgnoreCase(old) }), let new = names.at(index) ?? nil else { continue }
            let start = place.match[1].utf16.count
            lines[place.line].replaceSubrange(start..<(start + place.match[2].utf16.count), with: Array(("\"" + new + "\"").utf16))
        }
        return form.write(Array(lines.joined(separator: [10])))
    }

    static func isPackage(_ name: String) -> Bool { name.hasSuffixIgnoreCase(".pkg") }
}

/// The text of a CUE sheet as UTF-16 units, and how the file stores them. Units that no name replaces become the same bytes again.
private struct SheetForm {
    private enum Encoding {
        case utf8
        /// Every byte is one letter, so nothing gets lost in old code pages.
        case latin1
        case utf16(isBig: Bool)
    }

    private let encoding: Encoding
    /// Half a unit at the end of a damaged file.
    private var rest: [UInt8] = []
    let units: [UInt16]

    init(_ data: [UInt8]) {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            let isBig = data[0] == 0xFE
            encoding = .utf16(isBig: isBig)
            units = stride(from: 0, to: data.count - 1, by: 2).map { UInt16(isBig ? data.u16be($0) : data.u16le($0)) }
            rest = data.count % 2 == 0 ? [] : [data[data.count - 1]]
        } else if String(bytes: data, encoding: .utf8) != nil {
            encoding = .utf8
            // The initializer above only checks the bytes, because it leaves out a byte order mark.
            units = Array(String(decoding: data, as: UTF8.self).utf16)
        } else {
            encoding = .latin1
            units = data.map(UInt16.init)
        }
    }

    func write(_ units: [UInt16]) -> [UInt8] {
        switch encoding {
        case let .utf16(isBig): return units.flatMap { isBig ? [UInt8($0 >> 8), UInt8($0 & 0xFF)] : [UInt8($0 & 0xFF), UInt8($0 >> 8)] } + rest
        // New names may contain letters that the old code page of the sheet does not have.
        case .latin1 where units.allSatisfy { $0 < 256 }: return units.map(UInt8.init)
        default: return Array(String(decoding: units, as: UTF16.self).utf8)
        }
    }
}
