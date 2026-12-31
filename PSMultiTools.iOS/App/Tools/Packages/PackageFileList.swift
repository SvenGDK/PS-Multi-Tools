import SwiftUI

/// A file in a list that the user chooses from.
struct ListedFile {
    let path: String
    let size: Int
    var isEncrypted = false
    /// More about the file in its line, for example its place in the package.
    var detail = ""
}

/// One line of a list: a file, or a folder with all files of `range`.
struct PackageFileRow: Identifiable {
    let name: String
    let range: Range<Int>
    let isFolder: Bool

    /// Stays the same as long as the list exists.
    var id: Int { isFolder ? Self.idOf(folder: range.lowerBound) : range.lowerBound }

    /// The ID of a folder by the number of its first file.
    static func idOf(folder first: Int) -> Int { -1 - first }
}

/// The folder on the page and the line that the page has to show first.
struct ListPlace: Equatable {
    /// Tells two lists apart.
    var list: ObjectIdentifier?
    var folder = ""
    /// ID of the folder that the user has just left, nil for the first line.
    var row: Int?
}

/// How much of a folder is chosen.
enum ChosenAmount { case none, some, all }

/// The files of a package in the order of the list. Large games have more than 100,000 files, so sorting them belongs on a worker thread.
struct SortedFiles {
    let files: [ListedFile]
    /// The size of all files in front of each file, and the one of all files at the end.
    private let sums: [Int]
    /// The lines of the top folder.
    fileprivate let rows: [PackageFileRow]
    fileprivate let paths: SortedPaths

    init(_ files: [ListedFile]) {
        let paths = SortedPaths(files.map(\.path))
        let sorted = paths.order.map { files[$0] }
        self.files = sorted
        sums = sorted.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.size) }
        rows = paths.rows(in: "")
        self.paths = paths
    }

    /// Size of all files.
    var size: Int { sums[files.count] }

    fileprivate func sizeOf(_ range: Range<Int>) -> Int { sums[range.upperBound] - sums[range.lowerBound] }
}

/// The list of files on a page with folders, search and selection. A folder is a range of the sorted files, and the selection has one bit for each file.
@MainActor @Observable
final class PackageFileList {
    @ObservationIgnored private let sorted: SortedFiles
    @ObservationIgnored private var work: Task<Void, Never>?

    /// The open folder with a slash at the end, "" for the top.
    private(set) var folder = ""
    private(set) var search = ""
    /// The lines of the open folder, or what the search has found in it.
    private(set) var rows: [PackageFileRow]
    /// Changes together with the lines when the user opens or leaves a folder.
    private(set) var place = ListPlace()

    private var marks: FileMarks
    /// Number of chosen files.
    private(set) var count = 0
    private(set) var chosenSize = 0

    init(_ sorted: SortedFiles) {
        self.sorted = sorted
        rows = sorted.rows
        marks = FileMarks(count: sorted.files.count)
        place.list = ObjectIdentifier(self)
    }

    var files: [ListedFile] { sorted.files }

    /// Size of all files.
    var size: Int { sorted.size }

    func open(_ row: PackageFileRow) { show(folder + row.name + "/", "") }

    func openUpper() { show(String(folder.dropLast()).substringBeforeLast("/", "").nilIfEmpty.map { $0 + "/" } ?? "", search, from: folder) }

    /// Shows the files of the open folder with this text in their path.
    func find(_ text: String) { show(folder, text) }

    /// - Parameter old: The folder that the user leaves.
    private func show(_ folder: String, _ search: String, from old: String? = nil) {
        self.folder = folder
        self.search = search
        let paths = sorted.paths, text = search.trim()
        work?.cancel()
        work = Task {
            let found = await inBackground { text.isEmpty ? paths.rows(in: folder) : paths.find(text, in: folder) }
            if Task.isCancelled { return }
            rows = found
            if place.folder != folder { place = ListPlace(list: place.list, folder: folder, row: text.isEmpty ? old.map { PackageFileRow.idOf(folder: paths.start(of: $0)) } : nil) }
        }
    }

    var chosen: [ListedFile] { marks.positions.map { files[$0] } }

    func amountOf(_ row: PackageFileRow) -> ChosenAmount { marks.amount(row.range) }

    /// The amount of all lines on the page.
    var shownAmount: ChosenAmount {
        guard let first = rows.first.map(amountOf) else { return .none }
        return first == .some || rows.contains { amountOf($0) != first } ? .some : first
    }

    func toggle(_ row: PackageFileRow) { select([row], amountOf(row) != .all) }

    func clear() {
        marks = FileMarks(count: files.count)
        count = 0
        chosenSize = 0
    }

    func select(_ rows: [PackageFileRow], _ isOn: Bool) {
        var changed = marks
        rows.forEach { changed.set($0.range, isOn) }
        marks = changed
        let positions = changed.positions
        count = positions.count
        chosenSize = positions.reduce(0) { $0 + files[$1].size }
    }

    func sizeOf(_ row: PackageFileRow) -> Int { sorted.sizeOf(row.range) }

    /// The folder of a file below the open one, "" for a file that is directly in it.
    func placeOf(_ row: PackageFileRow) -> String {
        row.isFolder ? "" : String(files[row.range.lowerBound].path.dropFirst(folder.count).dropLast(row.name.count)).trimEnd("/")
    }
}

/// The paths of many files in one block of memory. The files of a folder stand together, and the functions of the system find a text in 100,000 paths within a few milliseconds.
fileprivate struct SortedPaths: Sendable {
    /// Takes the place of the slash, because no other sign may come before it.
    private static let slash: CChar = 1

    /// The paths, each one with a zero at its end.
    private let block: [CChar]
    /// Where the paths begin, in the new order.
    private let starts: [Int]
    /// The numbers that the files had before.
    let order: [Int]

    init(_ paths: [String]) {
        var block: [CChar] = []
        block.reserveCapacity(paths.reduce(0) { $0 + $1.utf8.count + 1 })
        var starts: [Int] = []
        starts.reserveCapacity(paths.count)
        for path in paths {
            starts.append(block.count)
            block.append(contentsOf: Self.form(path))
            block.append(0)
        }
        let order = block.withUnsafeBufferPointer { block in starts.indices.sorted { strcmp(block.baseAddress! + starts[$0], block.baseAddress! + starts[$1]) < 0 } }
        self.block = block
        self.starts = order.map { starts[$0] }
        self.order = order
    }

    private static func form(_ text: String) -> [CChar] { text.utf8.map { $0 == 47 ? slash : CChar(bitPattern: $0) } }

    /// The folders and files that are directly in a folder, each group in the order of the language.
    func rows(in folder: String) -> [PackageFileRow] {
        var folders: [PackageFileRow] = []
        var files: [PackageFileRow] = []
        visit(folder) { base, all, prefix in
            var at = all.lowerBound
            while at < all.upperBound {
                let path = base + starts[at]
                guard let end = strchr(path + prefix, Int32(Self.slash)) else {
                    files.append(PackageFileRow(name: String(cString: path + prefix), range: at..<at + 1, isFolder: false))
                    at += 1
                    continue
                }
                let length = UnsafePointer(end) - path
                let next = first(at..<all.upperBound) { strncmp(base + starts[$0], path, length + 1) > 0 }
                let name = UnsafeRawBufferPointer(start: path + prefix, count: length - prefix)
                folders.append(PackageFileRow(name: String(decoding: name, as: UTF8.self), range: at..<next, isFolder: true))
                at = next
            }
        }
        return sorted(folders) + sorted(files)
    }

    private func sorted(_ rows: [PackageFileRow]) -> [PackageFileRow] {
        let locale = Texts.current.locale
        return rows.sorted { $0.name.compare($1.name, locale: locale) == .orderedAscending }
    }

    /// The number of the first file in a folder.
    func start(of folder: String) -> Int {
        var start = 0
        visit(folder) { _, all, _ in start = all.lowerBound }
        return start
    }

    /// All files below a folder that have the text in their path behind the folder.
    func find(_ text: String, in folder: String) -> [PackageFileRow] {
        let filter = TextFilter(text.replacingOccurrences(of: "/", with: "\u{1}"))
        var found: [PackageFileRow] = []
        visit(folder) { base, all, prefix in
            for at in all {
                let path = base + starts[at] + prefix
                if !filter.fits(path) { continue }
                let name = strrchr(path, Int32(Self.slash)).map { UnsafePointer($0) + 1 } ?? path
                found.append(PackageFileRow(name: String(cString: name), range: at..<at + 1, isFolder: false))
            }
        }
        return found
    }

    /// Runs a block with the memory, the range of the files in a folder and the length of the folder's own path.
    private func visit(_ folder: String, _ block: (UnsafePointer<CChar>, Range<Int>, Int) -> Void) {
        let prefix = Self.form(folder)
        self.block.withUnsafeBufferPointer { memory in
            guard let base = memory.baseAddress else { return }
            let from = first(starts.indices) { strncmp(base + starts[$0], prefix, prefix.count) >= 0 }
            let end = first(from..<starts.count) { strncmp(base + starts[$0], prefix, prefix.count) > 0 }
            block(base, from..<end, prefix.count)
        }
    }

    /// The first position for which the condition is true. From there on it has to stay true.
    private func first(_ range: Range<Int>, _ isReached: (Int) -> Bool) -> Int {
        var low = range.lowerBound, high = range.upperBound
        while low < high {
            let middle = (low + high) / 2
            if isReached(middle) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}

/// Looks for a text without paying attention to capital letters.
struct TextFilter: Sendable {
    private let text: String
    private let signs: [CChar]
    private let isAscii: Bool

    init(_ text: String) {
        self.text = text
        signs = Array(text.utf8CString)
        isAscii = text.utf8.allSatisfy { $0 < 128 }
    }

    /// The function of the system is many times faster, but it only knows the letters from A to Z.
    func fits(_ other: UnsafePointer<CChar>) -> Bool { isAscii ? strcasestr(other, signs) != nil : String(cString: other).range(of: text, options: .caseInsensitive) != nil }

    func fits(_ other: String) -> Bool { other.withCString { fits($0) } }
}

/// One bit for each file.
private struct FileMarks {
    private var words: [UInt64]

    init(count: Int) { words = [UInt64](repeating: 0, count: (count + 63) / 64) }

    /// Runs a block with each word that has bits of the range, and with a mask for them. The block returns false to stop.
    private static func visit(_ range: Range<Int>, _ block: (Int, UInt64) -> Bool) {
        var at = range.lowerBound
        while at < range.upperBound {
            let end = min(range.upperBound, (at / 64 + 1) * 64)
            let mask = (end - at == 64 ? UInt64.max : (1 << UInt64(end - at)) - 1) << UInt64(at % 64)
            if !block(at / 64, mask) { return }
            at = end
        }
    }

    func amount(_ range: Range<Int>) -> ChosenAmount {
        var hasOn = false, hasOff = false
        Self.visit(range) { word, mask in
            hasOn = hasOn || words[word] & mask != 0
            hasOff = hasOff || words[word] & mask != mask
            return !(hasOn && hasOff)
        }
        return !hasOn ? .none : hasOff ? .some : .all
    }

    mutating func set(_ range: Range<Int>, _ isOn: Bool) {
        Self.visit(range) { word, mask in
            if isOn { words[word] |= mask } else { words[word] &= ~mask }
            return true
        }
    }

    /// The numbers of all chosen files.
    var positions: [Int] {
        var found: [Int] = []
        for (i, word) in words.enumerated() {
            var left = word
            while left != 0 {
                found.append(i * 64 + left.trailingZeroBitCount)
                left &= left - 1
            }
        }
        return found
    }
}
