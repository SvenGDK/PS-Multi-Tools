import Foundation

/// A file or folder on a console.
struct FtpEntry: Hashable {
    let path: String
    let name: String
    let isFolder: Bool
    var isLink = false
    var size = 0
    /// In milliseconds since 1970, 0 when it is not known.
    var modified = 0
    /// An octal number such as 755, or nil.
    var mode: Int?
    var owner = ""
}

/// Reads the two kinds of folder lists that FTP servers send.
enum FtpList {
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// Type, rights, owner, size, month, day, time or year, and name. The servers write the fields with signs of ASCII, and a name can have any other one.
    private static let unixLine = Pattern(
        "^([-dlbcps])([-rwxsStTlL+.]{9,11})[ \\t]+(?:[0-9]+[ \\t]+)?([^ \\t]+)[ \\t]+[^ \\t]+[ \\t]+(?:[0-9]+,[ \\t]*)?([0-9]+)[ \\t]+([A-Za-z]{3})[ \\t]+([0-9]{1,2})[ \\t]+"
            + "([0-9]{4}|[0-9]{1,2}:[0-9]{2}(?::[0-9]{2})?(?:[ \\t]+[0-9]{4})?)[ \\t](.*)$",
        dotAll: true
    )

    private static let utc = calendar(TimeZone(identifier: "UTC")!)

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// "type=file;size=12;modify=20260101120000;UNIX.mode=0755; name"
    static func parseMlsd(_ folder: String, _ line: String) -> FtpEntry? {
        let signs = line.utf8
        guard let space = signs.firstIndex(of: 32) else { return nil }
        let name = String(Substring(signs[signs.index(after: space)...]))
        var facts: [String: String] = [:]
        for fact in signs[..<space].split(separator: 59) {
            guard let equals = fact.firstIndex(of: 61) else { continue }
            facts[Substring(fact[..<equals]).lowercased()] = String(Substring(fact[fact.index(after: equals)...]))
        }
        let type = (facts["type"] ?? "").lowercased()
        guard type != "cdir", type != "pdir", let path = pathOf(folder, name) else { return nil }
        return FtpEntry(
            path: path, name: name, isFolder: type == "dir", isLink: type.contains("link"), size: sizeOf(facts["size"] ?? ""), modified: parseTime(facts["modify"] ?? ""),
            mode: facts["unix.mode"].flatMap(modeOf), owner: facts["unix.owner"] ?? facts["unix.uid"] ?? ""
        )
    }

    /// "drwxr-xr-x 1 root wheel 0 Jan 01 12:00 name"
    /// - Parameter now: The time in milliseconds since 1970.
    static func parseUnix(_ folder: String, _ line: String, now: Int = currentTime) -> FtpEntry? {
        guard let match = unixLine.find(line) else { return nil }
        let isLink = match[1] == "l"
        let name = isLink ? match[8].substringBefore(" -> ") : match[8]
        guard let path = pathOf(folder, name) else { return nil }
        return FtpEntry(
            path: path, name: name, isFolder: match[1] == "d", isLink: isLink, size: sizeOf(match[4]), modified: timeOf(match[5], match[6].toInt() ?? 1, match[7], now),
            mode: rightsOf(Array(match[2].utf8)), owner: match[3]
        )
    }

    /// Nil for the folder itself and the one above it.
    private static func pathOf(_ folder: String, _ name: String) -> String? {
        if name.isEmpty || name == "." || name == ".." { return nil }
        let path = RemotePath.combine(folder, name)
        return path.utf8.count > RemotePath.clean(folder).utf8.count ? path : nil
    }

    /// Some servers have wrong numbers for devices and system files. No file on a console has more than 16 TB.
    private static func sizeOf(_ text: String) -> Int { Int(text).flatMap { (0...1 << 44).contains($0) ? $0 : nil } ?? 0 }

    private static func modeOf(_ text: String) -> Int? {
        let digits = text.drop { $0 == "0" }
        return digits.allSatisfy({ ("0"..."7").contains($0) }) ? Int(digits.suffix(3)) : nil
    }

    private static func rightsOf(_ text: [UInt8]) -> Int? {
        var mode = 0
        for group in 0..<3 {
            var value = 0
            if text[group * 3] == UInt8(ascii: "r") { value += 4 }
            if text[group * 3 + 1] == UInt8(ascii: "w") { value += 2 }
            if "xst".utf8.contains(text[group * 3 + 2]) { value += 1 }
            mode = mode * 10 + value
        }
        return mode > 0 ? mode : nil
    }

    private static func millisecondsOf(_ date: Date?, _ calendar: Calendar) -> Int {
        guard let date, calendar.component(.year, from: date) >= 1980 else { return 0 }
        return Int((date.timeIntervalSince1970 * 1000).rounded())
    }

    /// "20260131120000" in UTC.
    private static func parseTime(_ text: String) -> Int {
        let digits = Array(text.utf8.prefix(14))
        guard digits.count == 14, digits.allSatisfy({ (48...57).contains($0) }) else { return 0 }
        func number(_ start: Int, _ count: Int) -> Int { digits[start..<start + count].reduce(0) { $0 * 10 + Int($1) - 48 } }
        let parts = DateComponents(year: number(0, 4), month: number(4, 2), day: number(6, 2), hour: number(8, 2), minute: number(10, 2), second: number(12, 2))
        return millisecondsOf(utc.date(from: parts), utc)
    }

    /// The list has either the year or the time. Without a year the date is in the last twelve months.
    private static func timeOf(_ month: String, _ day: Int, _ time: String, _ now: Int) -> Int {
        guard let number = months.firstIndex(of: month.lowercased()) else { return 0 }
        let calendar = calendar(.current)
        let parts = time.split { ": \t".contains($0) }.map { Int($0) ?? 0 }
        var date = DateComponents(year: parts[0], month: number + 1, day: day)
        if !time.contains(":") { return millisecondsOf(calendar.date(from: date), calendar) }
        let hasYear = parts.last! > 1900
        date.year = hasYear ? parts.last! : calendar.component(.year, from: Date(timeIntervalSince1970: Double(now) / 1000))
        date.hour = parts[0]
        date.minute = parts[1]
        var result = calendar.date(from: date)
        if !hasYear, let found = result, Int(found.timeIntervalSince1970 * 1000) > now + 86_400_000 { result = calendar.date(byAdding: .year, value: -1, to: found) }
        return millisecondsOf(result, calendar)
    }
}
