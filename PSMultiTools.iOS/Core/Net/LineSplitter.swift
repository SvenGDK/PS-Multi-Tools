/// Makes complete lines of text that arrives in blocks, so letters and words that are cut in two stay whole. A line never gets longer than `maxLength` bytes.
final class LineSplitter {
    private let maxLength: Int
    private var rest: [UInt8] = []

    init(maxLength: Int = 16 << 10) { self.maxLength = maxLength }

    /// True while the last line has no end yet.
    var hasRest: Bool { !rest.isEmpty }

    func add(_ data: [UInt8], _ count: Int) -> [String] {
        var lines: [String] = []
        var start = 0
        while start < count {
            let limit = min(count, start + maxLength - rest.count)
            let end = data[start..<limit].firstIndex(of: 10) ?? limit
            rest += data[start..<end]
            start = end
            if end < count && data[end] == 10 {
                lines.append(takeRest())
                start += 1
            } else if rest.count >= maxLength {
                lines.append(takeRest())
            }
        }
        return lines
    }

    /// The unfinished line.
    func takeRest() -> String {
        defer { rest.removeAll(keepingCapacity: true) }
        while rest.last == 13 { rest.removeLast() }
        return rest.filter { $0 != 0 }.text()
    }
}
