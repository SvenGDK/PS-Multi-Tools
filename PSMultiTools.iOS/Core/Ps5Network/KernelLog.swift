import Foundation

/// A word of a filter. Capital letters do not matter.
private struct LogWord: Equatable {
    private let word: String
    /// The small letters of a word with only ASCII characters, nil for all others. They are compared without creating a new text for each line.
    private let letters: [UInt8]?

    init(_ word: String) {
        self.word = word
        letters = word.utf8.allSatisfy { $0 < 128 } ? Array(word.lowercased().utf8) : nil
    }

    func isIn(_ text: String) -> Bool {
        guard let letters else { return text.containsIgnoreCase(word) }
        var text = text
        return text.withUTF8 { signs in
            letters.withUnsafeBufferPointer { letters in
                var start = 0
                while start + letters.count <= signs.count {
                    var i = 0
                    while i < letters.count {
                        let sign = signs[start + i]
                        if (sign >= 65 && sign <= 90 ? sign | 32 : sign) != letters[i] { break }
                        i += 1
                    }
                    if i == letters.count { return true }
                    start += 1
                }
                return false
            }
        }
    }
}

/// What the page shows of the log. Only lines with one of the words in `showOnly` and without those in `hide` are visible. Several words are separated by commas.
struct LogFilter: Equatable {
    let showOnly: String
    let hide: String
    let hidesPriority: Bool
    private let wanted: [LogWord]
    private let unwanted: [LogWord]

    init(showOnly: String = "", hide: String = "", hidesPriority: Bool = true) {
        self.showOnly = showOnly
        self.hide = hide
        self.hidesPriority = hidesPriority
        wanted = Self.wordsOf(showOnly)
        unwanted = Self.wordsOf(hide)
    }

    /// The line as it is shown, or nil when it is hidden.
    func shown(_ line: String) -> String? {
        let text = hidesPriority ? KernelLogReader.withoutPriority(line) : line
        return (wanted.isEmpty || wanted.contains { $0.isIn(text) }) && !unwanted.contains { $0.isIn(text) } ? text : nil
    }

    /// Arabic, Persian, Chinese and Japanese keyboards have their own commas.
    private static func wordsOf(_ text: String) -> [LogWord] {
        text.unicodeScalars.split { [",", "\u{060C}", "\u{3001}", "\u{FF0C}"].contains($0) }.map { String($0).trim() }.filter { !$0.isEmpty }.map { LogWord($0) }
    }
}

/// Places for lines that several views share. New lines only fill places that no view knows yet, so nothing has to be copied for a new view.
private final class LogPlaces: @unchecked Sendable {
    let capacity: Int
    let lines: UnsafeMutablePointer<String>
    private(set) var count = 0

    init(capacity: Int, copyOf old: LogPlaces? = nil) {
        self.capacity = capacity
        lines = .allocate(capacity: capacity)
        guard let old else { return }
        count = old.count
        lines.initialize(from: old.lines, count: count)
    }

    deinit {
        lines.deinitialize(count: count)
        lines.deallocate()
    }

    func append(_ line: String) {
        (lines + count).initialize(to: line)
        count += 1
    }
}

/// The visible lines at one moment. Later changes of the log do not change it.
final class LogView: RandomAccessCollection, @unchecked Sendable {
    private let places: LogPlaces
    let size: Int
    /// Number of the first line since the last ``KernelLog/clear()`` or change of the filter. It grows when the oldest lines are dropped, so first + index stays the
    /// same for a line.
    let first: Int
    /// All lines, also the hidden ones.
    let total: Int

    fileprivate init(_ places: LogPlaces, first: Int, total: Int) {
        self.places = places
        size = places.count
        self.first = first
        self.total = total
    }

    var startIndex: Int { 0 }

    var endIndex: Int { size }

    subscript(index: Int) -> String {
        precondition(index >= 0 && index < size, "\(index) of \(size)")
        return places.lines[index]
    }

    var countText: String { size == total ? t(total, "{0} line", "{0} lines", total) : t(total, "{0} of {1} line", "{0} of {1} lines", size, total) }

    /// Fails when there is nothing to save.
    func requireLines() throws {
        if isEmpty { throw UserException(t("There are no lines to save.")) }
    }
}

/// State of the connection to the log.
enum LogConnection {
    case none, connecting, connected
}

/// The lines of the kernel log with their filter. All functions can be called from every thread.
final class KernelLog: @unchecked Sendable {
    private static let smallest = 1024
    private let maxLines: Int
    private let lock = Lock()
    private var all: [String] = []
    private var shown = LogPlaces(capacity: smallest)
    private var first = 0
    private var currentFilter = LogFilter()

    /// The visible lines.
    let view: StateValue<LogView>
    /// The state of the connection in words.
    let stateText = StateValue(t("Not connected"))
    let connection = StateValue(LogConnection.none)

    init(maxLines: Int = 100_000) {
        self.maxLines = maxLines
        view = StateValue(LogView(shown, first: 0, total: 0))
    }

    var filter: LogFilter {
        get { lock.run { currentFilter } }
        set {
            lock.run {
                if currentFilter == newValue { return }
                currentFilter = newValue
                rebuild()
                publish()
            }
        }
    }

    /// Shows the log of a console until the operation is cancelled or the console closes the connection.
    func run(_ host: String, _ port: Int, _ operation: Operation) throws {
        connection.value = .connecting
        stateText.value = t("Connecting to {0}:{1}", host, port)
        var end = t("Not connected")
        defer {
            stateText.value = end
            connection.value = .none
        }
        do {
            try KernelLogReader.read(host, port, operation, onConnected: {
                connection.value = .connected
                stateText.value = t("Connected to {0}:{1}", host, port)
            }, add)
            end = t("The console closed the connection")
        } catch let error as CancellationException {
            end = t("Disconnected")
            throw error
        }
    }

    func add(_ lines: [String]) {
        lock.run {
            all += lines
            if all.count > maxLines {
                all.removeFirst(all.count - maxLines / 2)
                let before = first + shown.count
                rebuild()
                // The numbers go on, so the page keeps its place.
                first = before + lines.lazy.filter { self.currentFilter.shown($0) != nil }.count - shown.count
            } else {
                lines.forEach(append)
            }
            publish()
        }
    }

    func clear() {
        lock.run {
            all = []
            rebuild()
            publish()
        }
    }

    /// Writes the visible lines as text.
    func save(_ output: ByteOutput) throws {
        var text = [UInt8]()
        for line in view.value {
            text += line.utf8
            text.append(10)
            if text.count < 1 << 16 { continue }
            try output.write(text)
            text.removeAll(keepingCapacity: true)
        }
        try output.write(text)
        try output.flush()
    }

    /// All visible lines as one text, for the clipboard. It ends when `maxLength` is reached, because other apps get slow with larger ones.
    func text(maxLength: Int = 400_000) -> String {
        let lines = view.value
        // The newest lines are the important ones.
        var start = lines.size
        var length = 0
        while start > 0 && length + lines[start - 1].utf16.count + 1 <= maxLength {
            start -= 1
            length += lines[start].utf16.count + 1
        }
        return lines[start...].reduce(into: "") {
            $0 += $1
            $0 += "\n"
        }
    }

    private func rebuild() {
        shown = LogPlaces(capacity: Self.smallest)
        first = 0
        all.forEach(append)
    }

    private func append(_ line: String) {
        guard let text = currentFilter.shown(line) else { return }
        // Views that are in use keep the old places.
        if shown.count == shown.capacity { shown = LogPlaces(capacity: shown.capacity * 2, copyOf: shown) }
        shown.append(text)
    }

    private func publish() { view.value = LogView(shown, first: first, total: all.count) }

    /// Words of the log that are worth a color.
    static let knownWords: [String] = [
        "[Amm]", "[AppMgr]", "[AppMgr Trace]", "[AutoMounterWrapper]", "[AvControl]", "[AppDb]", "[BAPM]", "[CRSUI]",
        "[DRIVEAUTH]", "[ERROR]", "[INF]", "[Info]", "[KERNEL]", "[libSceSaveData]", "[MediaEventListener]", "[NoticeScreenSkip]",
        "[NotificationDb]", "[NotifyGameDiscInserted]", "[NpPush]", "[PFAuthClient]", "[PFS]", "[PGraphics]", "[PlayGoCore]", "[PSM]",
        "[PSM/N video_csharp]", "[PPR PFS]", "[ProfileCacheManager]", "[PsvrUpdater]", "[PUBSUB]", "[ResArbitrator]", "[SceCdlgApp]", "[SceHidConfigService]",
        "[SceLncService]", "[SceLncUtil]", "[ScePatchChecker]", "[sceProcessStarter]", "[ScePs4AppCategory]", "[ScePsmUtil]", "[SceRnpsAppMgr]", "[SceShellCore]",
        "[SceShellUI]", "[SceSystemStateMgr]", "[SceWorkaroundCtl]", "[Syscore App]", "[Syscore Umd]", "[TTS Arbitrator]",
    ]

    static let fontSizes: [Int] = [6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 20]

    /// Name of the file for a saved log.
    static func fileName(time: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.dateFormat = "yyyy-MM-dd HH-mm"
        return "PS5 log \(format.string(from: time)).txt"
    }
}

/// A word that is drawn in an own color. The color has the form 0xAARRGGBB.
struct LogRule: Hashable {
    let word: String
    let color: Int
}

/// Part of a line that has a color. The positions count UTF-16 units, as `NSRange` does.
struct LogColor: Hashable {
    let start: Int
    let end: Int
    let color: Int
}

/// The words with own colors. Every change makes a new list.
struct LogRules: Hashable {
    private static let opaque = 0xFF00_0000
    static let palette: [Int] = [0xF07672, 0xE3A740, 0x45BF87, 0x5FD3C0, 0x7AB0FF, 0xB69CFF, 0xF08BA6, 0xD4D04A].map { $0 | opaque }

    var rules: [LogRule] = []

    /// The color that a new word gets when the user does not choose one.
    var nextColor: Int { Self.palette[rules.count % Self.palette.count] }

    /// Adds a word or changes its color.
    func plus(_ word: String, _ color: Int) -> LogRules {
        let name = word.trim()
        if name.isEmpty { return self }
        let rule = LogRule(word: name, color: color)
        return LogRules(rules: rules.contains { $0.word == name } ? rules.map { $0.word == name ? rule : $0 } : rules + [rule])
    }

    func minus(_ word: String) -> LogRules { LogRules(rules: rules.filter { $0.word != word }) }

    /// The colored parts of a line. When two of them overlap, the later one is drawn over the earlier one.
    func colorsIn(_ line: String) -> [LogColor] {
        if rules.isEmpty { return [] }
        let text = line as NSString
        var parts: [LogColor] = []
        for rule in rules where !rule.word.isEmpty {
            var at = 0
            while true {
                let found = text.range(of: rule.word, options: .literal, range: NSRange(location: at, length: text.length - at))
                if found.location == NSNotFound { break }
                at = found.location + found.length
                parts.append(LogColor(start: found.location, end: at, color: rule.color))
            }
        }
        return parts
    }

    /// Text for the settings, in the form of the desktop program.
    func toJson() -> String {
        Json.list(rules.map { .object(["Word": .text($0.word), "Color": .text("#" + hex($0.color & 0xFFFF_FFFF, digits: 8).lowercased())]) }).written
    }

    /// Reads the text of the settings. Entries that cannot be read are left out.
    static func parse(_ json: String?) -> LogRules {
        guard let json, let list = (try? JsonText.parse(json))?.list else { return LogRules() }
        return LogRules(rules: list.compactMap(\.object).compactMap { rule in
            guard let word = rule.text("Word").nilIfEmpty, let color = colorOf(rule.text("Color")) else { return nil }
            return LogRule(word: word, color: color)
        })
    }

    /// Reads "#F07672" and "#FFF07672".
    static func colorOf(_ text: String) -> Int? {
        let digits = text.utf8.dropFirst()
        guard text.hasPrefix("#"), digits.count == 6 || digits.count == 8, digits.allSatisfy({ hexDigit($0) != nil }) else { return nil }
        let number = digits.reduce(0) { $0 << 4 | hexDigit($1)! }
        return digits.count == 6 ? number | opaque : number
    }
}
