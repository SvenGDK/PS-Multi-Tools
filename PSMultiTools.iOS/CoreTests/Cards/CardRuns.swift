import XCTest
@testable import Core

/// Repeats changes of memory cards that the desktop version made. Each line ends with the hash of the image after the change or with the error.
final class CardRuns {
    static let start: Date = utc.date(from: DateComponents(year: 2004, month: 2, day: 28, hour: 22))!

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static let timeFormat: DateFormatter = {
        let format = DateFormatter()
        format.calendar = utc
        format.timeZone = utc.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMddHHmmss"
        return format
    }()

    private static let escaped = Pattern("\\\\([0-9A-F]{4})")

    private let folder = MemoryTestFolder()
    private let changes = MemoryTestFolder("changes")
    private var number = ""
    private var name = ""
    private var time = start
    private(set) var steps = 0

    /// The steps with another result.
    private(set) var differences: [String] = []

    func run(_ lines: [String]) throws {
        for line in lines {
            let parts = line.components(separatedBy: "|").map { part in
                Self.escaped.replace(part) { String(Unicode.Scalar(UInt32($0[1], radix: 16)!)!) }
            }
            let expected = parts.last!
            let step = Array(parts.dropLast())
            let result = try result(step)
            steps += 1
            if result != expected { differences.append("\(number): \(line)\n    \(result)") }
        }
        XCTAssertTrue(changes.entries.isEmpty, "Something is left: \(changes.entries.map(\.name))")
    }

    private func file() throws -> MemoryTestFile { try folder.file(name) }

    private func card() throws -> ImageCard {
        let card = try ImageCard.open(file(), changes)
        card.now = { self.time }
        return card
    }

    private func result(_ step: [String]) throws -> String {
        let before = (try folder.find(name) as? MemoryTestFile)?.data
        do {
            switch step[0] {
            case "case":
                number = step[1]
                return ""
            case "create": return try create(Int(step[1])!, step[2] == "1", Int(step[3])!)
            case "add":
                return try change(Int(step[4])!) { card in
                    // The paths can contain names that no file can have.
                    let content = Self.content(Int(step[2])!, Int(step[3])!)
                    try card.add([MemoryTestFile(step[1].substringAfterLast("/"), content)], step[1].substringBeforeLast("/", ""), Operation())
                }
            case "folder": return try change(Int(step[2])!) { try $0.createFolder(step[1], Operation()) }
            case "delete": return try change(nil) { try $0.delete(CardEntry(path: step[1], isFolder: false, size: 0, modified: nil), Operation()) }
            case "format": return try change(Int(step[1])!) { try $0.format(Operation()) }
            case "read":
                return try Self.hash(card().extract(CardEntry(path: step[1], isFolder: false, size: 0, modified: nil), MemoryTestFolder(), "file", Operation()).content)
            case "list":
                return try card().list(step[1]).map { entry in
                    "\(entry.path):\(entry.size.map(String.init) ?? "-"):\(entry.modified.map(Self.timeFormat.string) ?? "")"
                }.joined(separator: ";")
            case "free": return try String(card().info().free)
            case "convert":
                name = try card().saveImage(folder, "converted." + (step[1] == "1" ? "ps2" : "bin"), Operation()).name
                return try Self.hash(file().data)
            case "patch", "damage":
                try file().data.put(Int(step[1])!, parseHex(step[2])!)
                if step[0] == "damage" { _ = try ImageCard.open(file(), changes) }
                return ""
            default:
                XCTFail("Unknown step \(step[0])")
                return ""
            }
        } catch let error as UserException {
            // After an error the image has to be as before.
            if let before, step[0] != "patch", step[0] != "damage", try file().data != before { differences.append("\(number): \(step) changed the image") }
            return "!" + error.message.replacingOccurrences(of: name, with: "card.tmp")
        }
    }

    private func create(_ megabytes: Int, _ withEcc: Bool, _ seconds: Int) throws -> String {
        time = Self.start.addingTimeInterval(Double(seconds))
        let card = NewCard(megabytes: megabytes, hasEcc: withEcc, time: time)
        let output = ByteArrayOutput(capacity: card.size)
        try card.writeTo(output, Operation())
        XCTAssertEqual(card.size, output.size)
        name = "card.ps2"
        folder.put(name, output.data)
        return Self.hash(output.data)
    }

    private func change(_ seconds: Int?, _ action: (ImageCard) throws -> Void) throws -> String {
        if let seconds { time = Self.start.addingTimeInterval(Double(seconds)) }
        try action(card())
        return try Self.hash(file().data)
    }

    static func hash(_ data: [UInt8]) -> String { sha256(data).toHex(0, 8) }

    /// The same content for the same start value in both programs.
    static func content(_ size: Int, _ start: Int) -> [UInt8] {
        var seed = Int32(truncatingIfNeeded: start)
        return (0..<size).map { _ in
            seed = seed &* 1_103_515_245 &+ 12345
            return UInt8(truncatingIfNeeded: seed >> 16)
        }
    }

    /// Everything that is stored on a card as text. Errors belong to it, too.
    static func state(_ data: [UInt8]) throws -> String {
        let card: ImageCard
        do {
            card = try ImageCard.open(MemoryTestFile("card", data), MemoryTestFolder())
        } catch let error as UserException {
            return error.message
        }
        var text = try attempt { try "\(card.info())" }

        func add(_ folder: String, _ depth: Int) throws {
            let entries: [CardEntry]
            do {
                entries = try card.list(folder)
            } catch let error as UserException {
                text += error.message
                return
            }
            for entry in entries {
                if text.utf8.count > 100_000 { return }
                text += "\n\(entry)"
                if entry.isFolder {
                    if depth < 5 { try add(entry.path, depth + 1) }
                } else if (entry.size ?? 0) < 4_000_000 {
                    text += try attempt { try hash(card.extract(entry, MemoryTestFolder(), "file", Operation()).content) }
                }
            }
        }

        try add("", 0)
        return text
    }

    private static func attempt(_ action: () throws -> String) throws -> String {
        do {
            return try action()
        } catch let error as UserException {
            return error.message
        }
    }
}
