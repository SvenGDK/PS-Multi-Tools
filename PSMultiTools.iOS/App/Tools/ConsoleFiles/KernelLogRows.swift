import Foundation

/// How the lines of the kernel log fill the page. One object belongs to one state of the log and never changes, so every thread can use it.
final class KernelLogRows: @unchecked Sendable {
    let lines: LogView
    /// Letters in a row. 0 when long lines go on beside the page.
    let columns: Int
    /// Letters of the longest line. Only for lines that go on beside the page.
    let longest: Int
    /// The number of the first row of each line and, at the end, the number of all rows. Empty when every line has one row.
    private let starts: [Int32]

    /// - Parameter before: An earlier state of the same log. Only the lines that are new since then need work.
    init(_ lines: LogView, columns: Int, before: KernelLogRows? = nil) {
        self.lines = lines
        self.columns = columns
        let same = before.map { Self.countSame($0, lines, columns) } ?? 0
        if columns == 0 {
            // The width only grows, so the text does not jump sideways while new lines arrive.
            var longest = same > 0 ? before!.longest : 0
            for i in same..<lines.size { longest = max(longest, KernelLogText.width(lines[i])) }
            self.longest = longest
            starts = []
            return
        }
        longest = 0
        var starts: [Int32] = same > 0 ? Array(before!.starts[...same]) : [0]
        starts.reserveCapacity(lines.size + 1)
        var row = starts[same]
        for i in same..<lines.size {
            KernelLogText.cut(lines[i], columns) { _, _ in row += 1 }
            starts.append(row)
        }
        self.starts = starts
    }

    /// The number of lines at the beginning that both have. The text of a line that did not change is at the same place in memory, so this is quick.
    private static func countSame(_ before: KernelLogRows, _ lines: LogView, _ columns: Int) -> Int {
        guard before.columns == columns, before.lines.first == lines.first else { return 0 }
        let most = min(before.lines.size, lines.size)
        for i in 0..<most where before.lines[i] != lines[i] { return i }
        return most
    }

    var count: Int { lines.size }

    /// The number of rows above a line. For ``count`` it is the number of all rows.
    func rowsAbove(_ line: Int) -> Int { starts.isEmpty ? line : Int(starts[line]) }

    func rowsOf(_ line: Int) -> Int { starts.isEmpty ? 1 : Int(starts[line + 1] - starts[line]) }
}

/// A line of the log as the page shows it, in a font whose letters all have the same width.
enum KernelLogText {
    private static let blank = UInt8(ascii: " ")

    /// The line without signs that have no picture. Nearly all lines stay as they are.
    static func shown(_ line: String) -> String {
        var line = line
        if line.withUTF8(isPlain) { return line }
        var clean = String.UnicodeScalarView()
        for sign in line.unicodeScalars {
            if sign == "\t" { clean.append(contentsOf: "    ".unicodeScalars) } else if sign.value >= 32 && sign.value != 127 { clean.append(sign) }
        }
        return String(clean)
    }

    /// Letters of a line in one row.
    static func width(_ line: String) -> Int {
        var line = line
        if line.withUTF8(isPlain) { return line.utf8.count }
        return shown(line).unicodeScalars.reduce(0) { $0 + widthOf($1) }
    }

    /// Cuts a line into rows, mostly between two words, and calls the block with the begin and end of each one in UTF-16 units. An empty line has one empty row.
    static func cut(_ line: String, _ columns: Int, _ onRow: (Int, Int) -> Void) {
        var line = line
        if line.withUTF8({ cutPlain($0, columns, onRow) }) { return }
        var clean = shown(line)
        if !clean.withUTF8({ cutPlain($0, columns, onRow) }) { cutWide(clean, columns, onRow) }
    }

    /// True for the letters, digits and signs of ASCII. One byte is one letter then.
    private static func isPlain(_ signs: UnsafeBufferPointer<UInt8>) -> Bool {
        var others: UInt8 = 0
        for sign in signs { others |= sign &- 32 > 94 ? 1 : 0 }
        return others == 0
    }

    private static func cutPlain(_ signs: UnsafeBufferPointer<UInt8>, _ columns: Int, _ onRow: (Int, Int) -> Void) -> Bool {
        if !isPlain(signs) { return false }
        var start = 0
        while signs.count - start > columns {
            let end = endOfRow(signs, start, columns)
            onRow(start, end)
            start = end
        }
        if start < signs.count || start == 0 { onRow(start, signs.count) }
        return true
    }

    /// Blanks at the end belong to the row, they are not visible there. A long word such as a path is only moved to the next row when this one is at least half full.
    private static func endOfRow(_ signs: UnsafeBufferPointer<UInt8>, _ start: Int, _ columns: Int) -> Int {
        var end = start + columns
        if signs[end] == blank {
            while end < signs.count && signs[end] == blank { end += 1 }
            return end
        }
        var word = end
        while word > start && signs[word - 1] != blank { word -= 1 }
        return word - start >= max(1, columns / 2) ? word : end
    }

    /// The same for lines with other letters.
    private static func cutWide(_ line: String, _ columns: Int, _ onRow: (Int, Int) -> Void) {
        var place = 0, width = 0
        var start = 0, startWidth = 0
        // Behind the last blank.
        var word = 0, wordWidth = 0
        for sign in line.unicodeScalars {
            let own = widthOf(sign)
            if width + own - startWidth > columns && sign != " " {
                let isWord = wordWidth - startWidth >= max(1, columns / 2)
                let end = isWord ? word : place
                if end > start {
                    onRow(start, end)
                    start = end
                    startWidth = isWord ? wordWidth : width
                }
            }
            place += UTF16.width(sign)
            width += own
            if sign == " " { (word, wordWidth) = (place, width) }
        }
        onRow(start, place)
    }

    /// Letters of Chinese, Japanese and Korean and most small pictures need the room of two others.
    private static func widthOf(_ sign: Unicode.Scalar) -> Int {
        switch sign.value {
        case 0..<0x300: 1
        case 0x300...0x36F, 0x200B...0x200F, 0xFE00...0xFE0F: 0
        case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1FAFF, 0x20000...0x3FFFD: 2
        default: 1
        }
    }
}

/// Follows a log and prepares it for the page. A fast log has hundreds of lines per second, so they are collected: the page gets at most ten new states per second.
@MainActor @Observable
final class KernelLogFeed {
    private nonisolated static let pause = 0.1

    /// What the page shows.
    private(set) var rows: KernelLogRows
    /// The log has no lines at all. The other parts of the page only follow these two values, so they are not drawn again with every new line.
    private(set) var isEmpty = true
    private(set) var hasVisibleLines = false

    @ObservationIgnored private nonisolated let log: KernelLog
    @ObservationIgnored private nonisolated let worker = DispatchQueue(label: "kernel-log")
    @ObservationIgnored private nonisolated let columns = Atomic(0)
    @ObservationIgnored private nonisolated let isWaiting = Atomic(false)
    /// The last result of the worker. Only the worker uses it.
    @ObservationIgnored private nonisolated let last: Atomic<KernelLogRows>
    @ObservationIgnored private var watcher: Closeable?

    init(_ log: KernelLog) {
        self.log = log
        let first = KernelLogRows(log.view.value, columns: 0)
        rows = first
        last = Atomic(first)
        watcher = log.view.observe { [weak self] _ in self?.collect() }
    }

    deinit { watcher?.close() }

    /// Called from the thread that reads the log.
    private nonisolated func collect() {
        let isFirst = isWaiting.run { isWaiting in
            defer { isWaiting = true }
            return !isWaiting
        }
        if !isFirst { return }
        worker.asyncAfter(deadline: .now() + Self.pause) { [weak self] in
            self?.isWaiting.value = false
            self?.prepare()
        }
    }

    /// Runs on the worker.
    private nonisolated func prepare() {
        let next = KernelLogRows(log.view.value, columns: columns.value, before: last.value)
        last.value = next
        DispatchQueue.main.async { MainActor.assumeIsolated { self.show(next) } }
    }

    private func show(_ next: KernelLogRows) {
        rows = next
        if isEmpty != (next.lines.total == 0) { isEmpty.toggle() }
        if hasVisibleLines == next.lines.isEmpty { hasVisibleLines.toggle() }
    }

    /// The page has another width or font size.
    /// - Parameter value: Letters in a row, 0 for lines that go on beside the page.
    func setColumns(_ value: Int) {
        if columns.value == value { return }
        columns.value = value
        worker.async { [weak self] in self?.prepare() }
    }
}
