import Foundation

/// How a setting is edited.
enum EtaHenOptionKind: Hashable {
    case `switch`
    case number
    case choice
}

/// One entry of the etaHEN settings.
final class EtaHenOption {
    private let groupText: String
    /// Name in the file.
    let key: String
    private let labelText: String
    let kind: EtaHenOptionKind
    /// Value etaHEN uses when the key is missing.
    let fallback: String
    private let choiceTexts: [String]
    let minimum: Int
    let maximum: Int
    private let helpText: String

    init(
        groupText: String, key: String, labelText: String, kind: EtaHenOptionKind, fallback: String, choiceTexts: [String] = [], minimum: Int = 0, maximum: Int = 0,
        helpText: String = ""
    ) {
        self.groupText = groupText
        self.key = key
        self.labelText = labelText
        self.kind = kind
        self.fallback = fallback
        self.choiceTexts = choiceTexts
        self.minimum = minimum
        self.maximum = maximum
        self.helpText = helpText
    }

    /// Heading above this setting.
    var group: String { t(groupText) }

    var label: String { t(labelText) }

    /// Names of the values 0, 1, 2 ... of a choice.
    var choices: [String] { choiceTexts.map { t($0) } }

    /// Explanation, "" when none is needed.
    var help: String { t(helpText) }

    var choiceCount: Int { choiceTexts.count }
}

/// The file /data/etaHEN/config.ini. Only changed lines are written: unknown keys and sections, order, comments and line ends stay as they are.
/// The lines are kept as bytes, so a comment in another character set stays the same, too.
final class EtaHenConfig {
    static let remotePath = "/data/etaHEN/config.ini"
    private static let section: [UInt8] = Array("Settings".utf8)
    private static let equals = UInt8(ascii: "=")
    private static let openBracket = UInt8(ascii: "[")
    private static let closeBracket = UInt8(ascii: "]")
    private static let blank = UInt8(ascii: " ")

    private var lines: [[UInt8]]
    private let newLine: [UInt8]

    private init(_ lines: [[UInt8]], _ newLine: [UInt8]) {
        self.lines = lines
        self.newLine = newLine
    }

    /// The value of a key, or nil when the file does not contain it.
    subscript(_ key: String) -> String? {
        guard let index = indexOf(key), let equals = lines[index].firstIndex(of: Self.equals) else { return nil }
        return String(decoding: Self.clean(lines[index][(equals + 1)...]), as: UTF8.self)
    }

    /// Changes one line or adds the key to the section.
    func set(_ key: String, _ value: String) throws {
        let text = Array(value.utf8)
        if text.contains(13) || text.contains(10) { throw UserException(t("The value of {0} contains a line break.", key)) }
        if let index = indexOf(key), let equals = lines[index].firstIndex(of: Self.equals) {
            let line = lines[index]
            var start = equals + 1
            while start < line.count && line[start] == Self.blank { start += 1 }
            lines[index] = line[..<start] + text
            return
        }
        if !lines.contains(where: Self.isSection) { lines.append([Self.openBracket] + Self.section + [Self.closeBracket]) }
        let first = lines.firstIndex(where: Self.isSection)! + 1
        let end = lines[first...].firstIndex { Self.clean($0[...]).first == Self.openBracket } ?? lines.count
        let insert = lines[first..<end].lastIndex { !Self.clean($0[...]).isEmpty }.map { $0 + 1 } ?? first
        let separator = " = "
        let hasBlanks = lines[first..<insert].contains { $0.indexOf(Array(separator.utf8)) >= 0 }
        lines.insert(Array((key + (hasBlanks ? separator : "=")).utf8) + text, at: insert)
    }

    /// UTF-8 without byte order mark. Every line gets a line end, because etaHEN skips a last line without one.
    func toBytes() -> [UInt8] { lines.flatMap { $0 + newLine } }

    /// When a key appears twice, etaHEN uses the first line.
    private func indexOf(_ key: String) -> Int? {
        let key = Array(key.utf8)
        var isInside = false
        for (i, line) in lines.enumerated() {
            if line.first == Self.openBracket {
                isInside = Self.isSection(line)
            } else if isInside, let equals = line.firstIndex(of: Self.equals), equals > 0 {
                var end = equals
                while end > 0 && line[end - 1] <= Self.blank { end -= 1 }
                if line[..<end].elementsEqual(key) { return i }
            }
        }
        return nil
    }

    static func parse(_ data: [UInt8]) -> EtaHenConfig {
        // Versions before 17 of the desktop program wrote a byte order mark, which etaHEN reads as part of the first line.
        let data = data.starts(with: [0xEF, 0xBB, 0xBF]) ? Array(data.dropFirst(3)) : data
        var lines = data.split(separator: 10, omittingEmptySubsequences: false).map { line -> [UInt8] in
            var end = line.endIndex
            while end > line.startIndex && line[end - 1] == 13 { end -= 1 }
            return Array(line[..<end])
        }
        if lines.last?.isEmpty == true { lines.removeLast() }
        return EtaHenConfig(lines, data.indexOf([13, 10]) >= 0 ? [13, 10] : [10])
    }

    /// Without blanks and control characters at both ends.
    private static func clean(_ text: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        var text = text
        while let first = text.first, first <= blank { text.removeFirst() }
        while let last = text.last, last <= blank { text.removeLast() }
        return text
    }

    private static func isSection(_ line: [UInt8]) -> Bool {
        let text = clean(line[...])
        return text.count > 1 && text.first == openBracket && text.last == closeBracket && clean(text.dropFirst().dropLast()).elementsEqual(section)
    }

    // MARK: Known settings

    /// Checks a value before it is written. Returns an error text or nil.
    static func check(_ option: EtaHenOption, _ value: String) -> String? {
        if option.kind != .number { return nil }
        if let number = numberOf(value), number >= option.minimum, number <= option.maximum { return nil }
        return t("{0}: enter a number from {1} to {2}.", option.label, option.minimum, option.maximum)
    }

    /// The number of a text that has only digits.
    static func numberOf(_ text: String) -> Int? { !text.isEmpty && text.utf8.allSatisfy { (48...57).contains($0) } ? Int32(text).map { Int($0) } : nil }

    private static func onOff(_ group: String, _ key: String, _ label: String, fallback: String = "0") -> EtaHenOption {
        EtaHenOption(groupText: group, key: key, labelText: label, kind: .switch, fallback: fallback)
    }

    private static func choice(_ group: String, _ key: String, _ label: String, _ choices: [String]) -> EtaHenOption {
        EtaHenOption(groupText: group, key: key, labelText: label, kind: .choice, fallback: "0", choiceTexts: choices)
    }

    /// Every shortcut can also use the Create button.
    private static func shortcut(_ key: String, _ label: String, _ choices: [String]) -> EtaHenOption {
        choice(mark("Controller shortcuts"), key, label, choices + [mark("Hold the Create button"), mark("Press the Create button once")])
    }

    private static func number(_ group: String, _ key: String, _ label: String, _ fallback: String, _ minimum: Int, _ maximum: Int, help: String = "") -> EtaHenOption {
        EtaHenOption(groupText: group, key: key, labelText: label, kind: .number, fallback: fallback, minimum: minimum, maximum: maximum, helpText: help)
    }

    /// All options with the names and value ranges of etaHEN 2.5. Groups of similar height are next to each other.
    static let options: [EtaHenOption] = [
        choice(mark("Startup"), "StartOption", mark("Open after startup"), [mark("Nothing"), mark("Home screen"), mark("Settings"), mark("etaHEN toolbox"), mark("Itemzflow")]),
        onOff(mark("Startup"), "toolbox_auto_start", mark("Start the toolbox automatically"), fallback: "1"),
        onOff(mark("Startup"), "launch_itemzflow", mark("Start Itemzflow automatically")),
        onOff(mark("Startup"), "auto_eject_disc", mark("Eject the disc after startup")),

        shortcut("Cheats_shortcut_opt", mark("Cheats menu"), [mark("Off"), mark("Hold R3 + L3"), mark("Hold L2 + Triangle"), mark("Hold Options")]),
        shortcut("Toolbox_shortcut_opt", mark("etaHEN toolbox"), [mark("Off"), mark("Hold L2 + R3")]),
        shortcut("Games_shortcut_opt", mark("Games menu"), [mark("Off"), mark("Hold R1 + L1"), mark("Hold L2 + Circle")]),
        shortcut("Kstuff_shortcut_opt", mark("Pause or resume kstuff"), [mark("Off"), mark("Hold R2 + L2"), mark("Hold L2 + Square")]),

        onOff(mark("Services"), "FTP", mark("FTP server (port 1337)"), fallback: "1"),
        onOff(mark("Services"), "ALLOW_FTP_DEV_ACCESS", mark("FTP access to /dev")),
        onOff(mark("Services"), "Klog", mark("Kernel log (port 9081)")),
        onOff(mark("Services"), "DPI", mark("PKG installer version 1 (port 9090)")),
        onOff(mark("Services"), "DPI_v2", mark("PKG installer version 2 (port 12800)")),
        onOff(mark("Services"), "discord_rpc", mark("Discord RPC server (port 8000)")),

        choice(mark("Overlay"), "Overlay_pos", mark("Position"), [mark("Top left"), mark("Top right"), mark("Bottom left"), mark("Bottom right")]),
        onOff(mark("Overlay"), "overlay_ram", mark("Memory"), fallback: "1"),
        onOff(mark("Overlay"), "overlay_cpu", mark("Processor"), fallback: "1"),
        onOff(mark("Overlay"), "overlay_gpu", mark("Graphics"), fallback: "1"),
        onOff(mark("Overlay"), "overlay_fps", mark("Frames per second")),
        onOff(mark("Overlay"), "overlay_ip", mark("IP address")),
        onOff(mark("Overlay"), "overlay_kstuff", mark("Warning while kstuff is paused")),
        onOff(mark("Overlay"), "Display_tids", mark("Title IDs on the home screen")),

        onOff(mark("For developers"), "PS5Debug", mark("Load PS5Debug automatically")),
        onOff(mark("For developers"), "testkit", mark("Testkit mode")),
        onOff(mark("For developers"), "Allow_data_in_sandbox", mark("Allow /data in the sandbox of apps"), fallback: "1"),
        onOff(mark("For developers"), "APP_JB_Debug_Msg", mark("Show a message when an app is jailbroken")),

        number(mark("Rest mode"), "Rest_Mode_Delay_Seconds", mark("Seconds to wait after rest mode"), "0", 0, 3600, help: mark("Before the toolbox is loaded again.")),
        onOff(mark("Rest mode"), "Util_rest_kill", mark("Stop the etaHEN services in rest mode")),
        onOff(mark("Rest mode"), "Game_rest_kill", mark("Close the game in rest mode")),
        onOff(mark("Rest mode"), "disable_toolbox_auto_start_for_rest_mode", mark("Do not start the toolbox after rest mode")),

        onOff("kstuff", "pause_kstuff_on_open", mark("Pause kstuff when a game starts")),
        number("kstuff", "pause_kstuff_on_open_secs", mark("Seconds until kstuff pauses"), "10", 0, 999),
        onOff("kstuff", "enable_kstuff_on_close", mark("Resume kstuff when a game closes")),

        onOff(mark("Fan and games"), "enable_fan_speed", mark("Set the fan threshold")),
        number(mark("Fan and games"), "fan_threshold", mark("Fan threshold in °C"), "77", 10, 99, help: mark("The fan speeds up above this temperature.")),
        onOff(mark("Fan and games"), "etaHEN_Game_Options", mark("etaHEN entries in the options menu of games"), fallback: "1"),
    ]
}
