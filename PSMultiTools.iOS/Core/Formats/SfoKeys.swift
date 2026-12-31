import Foundation

/// How a value is shown and edited.
enum SfoDisplay: Sendable {
    case text
    case longText
    case number

    /// A version stored as digits of a hexadecimal number: 0x05050000 is 5.05.
    case version

    /// One of several known values.
    case choice

    /// A number whose bits are switches.
    case flags

    /// Bytes that are no text.
    case data
}

/// A known value of a parameter.
final class SfoChoice: Sendable {
    let value: String
    private let text: String

    init(value: String, text: String) {
        self.value = value
        self.text = text
    }

    var label: String { t(text) }
}

/// One switch inside of a number.
final class SfoFlag: Sendable {
    let mask: Int
    /// Belongs to other switches and is not worth a mention in a description.
    let isHelper: Bool
    /// Switches that have to be on together with this one.
    let needs: Int
    private let text: String

    init(mask: Int, text: String, isHelper: Bool = false, needs: Int = 0) {
        self.mask = mask
        self.text = text
        self.isHelper = isHelper
        self.needs = needs
    }

    var label: String { t(text) }
}

/// What is known about one parameter.
final class SfoKeyInfo: Sendable {
    let key: String
    let type: SfoType
    let maxLength: Int
    let display: SfoDisplay
    /// Known values of a ``SfoDisplay/choice``.
    let choices: [SfoChoice]
    /// Example of the expected form, for example "01.00".
    let example: String
    /// Only some files have it, so forms show it when the file contains it.
    let isRare: Bool
    private let text: String

    init(key: String, text: String, type: SfoType, maxLength: Int, display: SfoDisplay, choices: [SfoChoice] = [], example: String = "", isRare: Bool = false) {
        self.key = key
        self.text = text
        self.type = type
        self.maxLength = maxLength
        self.display = display
        self.choices = choices
        self.example = example
        self.isRare = isRare
    }

    var label: String { t(text) }
}

/// The known parameters of PARAM.SFO with names, sizes and the meaning of their values.
enum SfoKeys {
    /// The consoles that use PARAM.SFO.
    static let consoles: [ConsoleId] = [.ps3, .ps4, .psp, .vita]

    /// The known parameters of a console in the order of a form.
    static func of(_ console: ConsoleId) -> [SfoKeyInfo] {
        switch console {
        case .ps3: SfoTables.ps3
        case .ps4: SfoTables.ps4
        case .psp: SfoTables.psp
        case .vita: SfoTables.vita
        default: []
        }
    }

    /// The console the parameters belong to, or nil when nothing tells it.
    static func consoleOf(_ sfo: SfoFile) -> ConsoleId? {
        if sfo.find("PS3_SYSTEM_VER") != nil { return .ps3 }
        if sfo.find("PSP2_SYSTEM_VER") != nil || sfo.find("PSP2_DISP_VER") != nil { return .vita }
        if sfo.find("PSP_SYSTEM_VER") != nil || sfo.find("DISC_ID") != nil { return .psp }
        // Add-ons and themes of the PS4 have no SYSTEM_VER.
        if sfo.find("SYSTEM_VER") != nil || sfo.text("FORMAT") == "obs" { return .ps4 }

        let id = sfo.text("TITLE_ID")
        let category = sfo.text("CATEGORY")
        if id.hasPrefix("CUSA") { return .ps4 }
        if id.hasPrefix("PCS") { return .vita }
        if category != "MS" && SfoTables.ps3Categories.contains(where: { $0.value == category }) { return .ps3 }
        return SfoTables.pspCategories.contains { $0.value == category } ? .psp : nil
    }

    /// What is known about a key. Without a console the first one that knows the key counts.
    static func find(_ key: String, _ console: ConsoleId?) -> SfoKeyInfo? {
        if let language = languageOf(key) {
            if key.hasPrefix("STITLE") { return SfoTables.text(key, t("Short title, {0}", language), 52, isRare: true) }
            return SfoTables.text(key, t("Title, {0}", language), 128, isRare: true)
        }
        if let console { return of(console).first { $0.key == key } }
        for console in consoles { if let info = of(console).first(where: { $0.key == key }) { return info } }
        return nil
    }

    /// Usual field size of a text in bytes, or nil for unknown keys.
    static func usualLength(_ key: String, _ console: ConsoleId?) -> Int? {
        guard let info = find(key, console), info.type != .number else { return nil }
        return info.maxLength
    }

    /// Language of a title such as TITLE_04, or nil for other keys.
    static func languageOf(_ key: String) -> String? {
        let number = key.hasPrefix("STITLE_") ? key.utf8.dropFirst(7) : key.hasPrefix("TITLE_") ? key.utf8.dropFirst(6) : ""[...].utf8
        guard (1...2).contains(number.count), number.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return SfoTables.languages.at(number.reduce(0) { $0 * 10 + Int($1) - 48 }).map { t($0) }
    }

    /// Key and name of every language. The PSP writes the numbers without a leading zero.
    static func titleLanguages(_ console: ConsoleId, prefix: String = "TITLE") -> [SfoChoice] {
        let isPsp = console == .psp
        return SfoTables.languages.prefix(isPsp ? 12 : SfoTables.languages.count).enumerated().map { i, name in
            SfoChoice(value: prefix + "_" + String(i).padStart(isPsp ? 1 : 2, "0"), text: name)
        }
    }

    /// The switches of a number. On the PS3 their meaning depends on the category.
    static func flagsOf(_ key: String, _ console: ConsoleId?, _ category: String) -> [SfoFlag] {
        switch (key, console) {
        case ("RESOLUTION", _): return SfoTables.resolutions
        case ("SOUND_FORMAT", _): return SfoTables.soundFormats
        case ("REGION_DENY", _): return SfoTables.deniedRegions
        case ("ATTRIBUTE", .ps3):
            switch category {
            case "SD": return SfoTables.ps3SaveAttributes
            case "TR", "VR", "DP", "XR", "AR": return SfoTables.ps3FolderAttributes
            case "GD": return SfoTables.ps3UpdateAttributes
            default: return SfoTables.ps3Attributes
            }
        case ("ATTRIBUTE", .ps4): return SfoTables.ps4Attributes
        case ("ATTRIBUTE2", .ps4): return SfoTables.ps4Attributes2
        case ("ATTRIBUTE", .vita): return SfoTables.vitaAttributes
        default: return []
        }
    }

    /// The value in words: "Disc game", "720p, 1080p", "5.05". Numbers without known meaning are shown as they are.
    static func describe(_ entry: SfoEntry, _ sfo: SfoFile) -> String {
        let console = sfo.console
        let info = find(entry.key, console)
        if entry.isNumber && info?.display == .version { return versionText(entry.number) }
        if info?.display == .choice, let choice = info?.choices.first(where: { $0.value == entry.text }) { return choice.label }
        if entry.isNumber {
            let flags = flagsOf(entry.key, console, sfo.text("CATEGORY"))
            if !flags.isEmpty { return describeFlags(entry.number, flags) }
        }
        return entry.isData ? t(entry.length, "{0} byte of data", "{0} bytes of data", entry.length) : entry.text
    }

    static func describeFlags(_ value: Int, _ flags: [SfoFlag]) -> String {
        if value == 0 { return t("None") }
        var rest = value
        var names: [String] = []
        for flag in flags where value & flag.mask != 0 {
            if !flag.isHelper { names.append(flag.label) }
            rest &= ~flag.mask
        }
        if rest != 0 { names.append("0x" + hex(rest)) }
        return Texts.listOf(names)
    }

    /// Name of a category such as "gd" or "HG", or the code itself when it is unknown.
    static func categoryName(_ category: String, _ console: ConsoleId?) -> String {
        if category.isEmpty { return "" }
        let list = console == .psp ? SfoTables.pspCategories + SfoTables.ps3Categories : SfoTables.ps3Categories + SfoTables.pspCategories + SfoTables.appCategories
        return list.first { $0.value == category }?.label ?? category
    }

    /// Lowest firmware as "4.60", or "" when the file names none.
    static func firmware(_ sfo: SfoFile) -> String {
        if let version = sfo.number("SYSTEM_VER") { return versionText(version) }
        if let version = sfo.number("PSP2_SYSTEM_VER"), version > 0 { return versionText(version) }
        for key in ["PS3_SYSTEM_VER", "PSP_SYSTEM_VER", "PSP2_DISP_VER"] { if let text = sfo.text(key).nilIfEmpty { return twoPlaces(text) } }
        return ""
    }

    /// "04.8000" becomes "4.80". Texts that are no number above zero become "".
    private static func twoPlaces(_ text: String) -> String {
        // The length keeps the number inside of what the type can hold.
        let isNumber = text.count <= 30 && text != "." && text.components(separatedBy: ".").count <= 2 && text.allSatisfy { $0.isAsciiDigit || $0 == "." }
        guard isNumber, var version = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), version > 0 else { return "" }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &version, 2, .plain)
        let result = "\(rounded)"
        return result.substringBefore(".") + "." + result.substringAfter(".", "").padEnd(2, "0")
    }

    /// 0x05050000 becomes "5.05", 0x09508000 becomes "9.50". 0 becomes "Any".
    static func versionText(_ value: Int) -> String { value == 0 ? t("Any") : hex(value >> 24) + "." + hex(value >> 16 & 0xFF, digits: 2) }

    /// Reads "5.05", "05050000" or "0x05050000". Nil when it is no version.
    static func parseVersion(_ text: String) -> Int? {
        var digits = text.trim()
        let parts = digits.components(separatedBy: ".")
        if digits.hasPrefixIgnoreCase("0x") {
            digits = String(digits.dropFirst(2))
        } else if parts.count == 2 && (1...2).contains(parts[0].count) && parts[1].count == 2 {
            digits = parts[0].padStart(2, "0") + parts[1] + "0000"
        }
        return (1...8).contains(digits.utf8.count) && digits.utf8.allSatisfy { hexDigit($0) != nil } ? Int(digits, radix: 16) : nil
    }
}

/// The tables behind ``SfoKeys``.
private enum SfoTables {
    static func text(_ key: String, _ label: String, _ size: Int, _ example: String = "", isRare: Bool = false) -> SfoKeyInfo {
        SfoKeyInfo(key: key, text: label, type: .text, maxLength: size, display: .text, example: example, isRare: isRare)
    }

    private static func long(_ key: String, _ label: String, _ size: Int) -> SfoKeyInfo {
        SfoKeyInfo(key: key, text: label, type: .text, maxLength: size, display: .longText, isRare: true)
    }

    private static func data(_ key: String, _ label: String, _ size: Int) -> SfoKeyInfo {
        SfoKeyInfo(key: key, text: label, type: .textUnterminated, maxLength: size, display: .data, isRare: true)
    }

    private static func number(_ key: String, _ label: String, isRare: Bool = true) -> SfoKeyInfo {
        SfoKeyInfo(key: key, text: label, type: .number, maxLength: 4, display: .number, isRare: isRare)
    }

    private static func version(_ key: String, _ label: String, _ example: String, isRare: Bool = false) -> SfoKeyInfo {
        SfoKeyInfo(key: key, text: label, type: .number, maxLength: 4, display: .version, example: example, isRare: isRare)
    }

    private static func flags(_ key: String, _ label: String, isRare: Bool = false) -> SfoKeyInfo {
        SfoKeyInfo(key: key, text: label, type: .number, maxLength: 4, display: .flags, isRare: isRare)
    }

    private static func choice(_ key: String, _ label: String, _ choices: [SfoChoice], type: SfoType = .number, isRare: Bool = false) -> SfoKeyInfo {
        SfoKeyInfo(key: key, text: label, type: type, maxLength: 4, display: .choice, choices: choices, isRare: isRare)
    }

    private static func value(_ value: String, _ text: String) -> SfoChoice { SfoChoice(value: value, text: text) }

    private static func flag(_ mask: Int, _ text: String, needs: Int = 0) -> SfoFlag { SfoFlag(mask: mask, text: text, needs: needs) }

    // Choices

    private static let levels: [SfoChoice] = [value("0", mark("0 (not set)"))] + (1...11).map { value(String($0), String($0)) }

    private static let noYes: [SfoChoice] = [value("0", mark("No")), value("1", mark("Yes"))]

    private static let bootable: [SfoChoice] = [value("0", mark("No")), value("1", mark("Yes (mode 1)")), value("2", mark("Yes (mode 2)"))]

    private static let buttonPatterns: [SfoChoice] = [
        value("0", mark("Not set")), value("1", mark("Pattern 1")), value("2", mark("Pattern 2")), value("3", mark("Pattern 3")), value("4", mark("Pattern 4")),
        value("5", mark("Pattern 5")), value("6", mark("Pattern 6")), value("7", mark("Pattern 7")), value("8", mark("Pattern 8")),
    ]

    private static let appTypes: [SfoChoice] = [
        value("0", mark("Not set")), value("1", mark("Paid app")), value("2", mark("App that can be upgraded")), value("3", mark("Demo")),
        value("4", mark("Freemium app")),
    ]

    private static let downloadSizes: [SfoChoice] = [
        value("0", mark("None")), value("64", mark("64 MB (SDK 4 and older)")), value("128", mark("128 MB (SDK 4 and older)")), value("256", mark("256 MB")),
        value("512", mark("512 MB")), value("1024", mark("1 GB")),
    ]

    private static let themeTypes: [SfoChoice] = [value("0", mark("None")), value("1", mark("SHAREfactory theme")), value("2", mark("System theme"))]

    private static let vitaMemory: [SfoChoice] = [
        value("0", mark("amount of memory", "Standard")), value("4", mark("29 MB more")), value("8", mark("77 MB more")), value("12", mark("109 MB more")),
    ]

    static let ps3Categories: [SfoChoice] = [
        value("HG", mark("HDD game")), value("DG", mark("Disc game")), value("GD", mark("Game data")), value("SD", mark("Save data")), value("1P", mark("PS1 classic")),
        value("2P", mark("PS2 classic")), value("2G", mark("PS2 game, installed")), value("2D", mark("PS2 data")), value("MN", mark("PSP mini")),
        value("PE", mark("PSP remaster")), value("PP", mark("PSP game")), value("MS", mark("PSP save data")), value("AP", mark("Photo app")),
        value("AM", mark("Music app")), value("AV", mark("Video app")), value("AT", mark("TV app")), value("AS", mark("App streaming")),
        value("BV", mark("Broadcast video")), value("WT", mark("Web TV")), value("HM", mark("PlayStation Home")), value("CB", mark("Network")),
        value("SF", mark("Storefront")), value("AR", mark("Autoinstall folder")), value("DP", mark("Disc packages")), value("IP", mark("Installation package")),
        value("TR", mark("Theme folder")), value("VR", mark("Video folder")), value("VI", mark("Video")), value("XR", mark("Extra folder")),
        value("DM", mark("Disc movie")),
    ]

    static let pspCategories: [SfoChoice] = [
        value("UG", mark("UMD game")), value("MG", mark("Memory Stick game")), value("EG", mark("PSP game for the internal storage")), value("ME", mark("PS1 classic")),
        value("PG", mark("Game update")), value("MA", mark("App")), value("MS", mark("Save data")), value("WG", mark("WLAN game")),
    ]

    /// PS4 and PS Vita share these codes.
    static let appCategories: [SfoChoice] = [
        value("gd", mark("Game or app")), value("gp", mark("Update")), value("ac", mark("Add-on")), value("sd", mark("Save data")), value("bd", mark("Blu-ray disc")),
        value("gc", mark("Game content")), value("gda", mark("System app")), value("gdb", mark("System app (gdb)")), value("gdc", mark("Large app")),
        value("gdd", mark("Background app")), value("gde", mark("Mini app or video service")), value("gdk", mark("Video service, web app")),
        value("gdl", mark("PS Cloud beta app")), value("gdO", mark("PS2 classic")), value("gpc", mark("Update of a large app")),
        value("gpd", mark("Update of a background app")), value("gpe", mark("Update of a mini app")), value("gpk", mark("Update of a web app")),
        value("gpl", mark("Update of a PS Cloud beta app")), value("la", mark("LiveArea")), value("wda", mark("System app (wda)")),
    ]

    static let languages: [String] = [
        mark("Japanese"), mark("English (US)"), mark("French"), mark("Spanish"), mark("German"), mark("Italian"), mark("Dutch"), mark("Portuguese"), mark("Russian"),
        mark("Korean"), mark("Chinese (traditional)"), mark("Chinese (simplified)"), mark("Finnish"), mark("Swedish"), mark("Danish"), mark("Norwegian"),
        mark("Polish"), mark("Portuguese (Brazil)"), mark("English (UK)"), mark("Turkish"), mark("Spanish (Latin America)"), mark("Arabic"), mark("French (Canada)"),
        mark("Czech"), mark("Hungarian"), mark("Greek"), mark("Romanian"), mark("Thai"), mark("Vietnamese"), mark("Indonesian"), mark("Ukrainian"),
    ]

    // Switches

    static let resolutions: [SfoFlag] = [flag(8, "1080p"), flag(4, "720p"), flag(32, "576p (16:9)"), flag(2, "576p"), flag(16, "480p (16:9)"), flag(1, "480p")]

    static let soundFormats: [SfoFlag] = [
        flag(0x10, "LPCM 7.1"), flag(0x4, "LPCM 5.1"), flag(0x1, "LPCM 2.0"), flag(0x200, "DTS", needs: 0x2), flag(0x100, mark("Dolby Digital"), needs: 0x2),
        SfoFlag(mask: 0x2, text: mark("Needed for Dolby Digital and DTS"), isHelper: true),
    ]

    static let deniedRegions: [SfoFlag] = [
        flag(0x1, mark("Japan")), flag(0x2, mark("USA and Canada")), flag(0x4, mark("Europe, Middle East and Africa")), flag(0x8, mark("Korea")),
        flag(0x10, mark("United Kingdom and Ireland")), flag(0x20, mark("Mexico, Central and South America")), flag(0x40, mark("Australia and New Zealand")),
        flag(0x80, mark("Singapore and Malaysia")), flag(0x100, mark("Taiwan")), flag(0x200, mark("Russia, Ukraine, India and Central Asia")),
        flag(0x400, mark("China")), flag(0x800, mark("Hong Kong")),
    ]

    static let ps3SaveAttributes: [SfoFlag] = [flag(0x1, mark("Cannot be copied"))]

    static let ps3FolderAttributes: [SfoFlag] = [flag(0x1, mark("Folder is used"))]

    static let ps3Attributes: [SfoFlag] = [
        flag(0x1, mark("Remote Play on the PSP")), flag(0x4, mark("Remote Play on the PSP, version 2 (with version 1)"), needs: 0x1),
        flag(0x80, mark("Remote Play on the PS Vita")), flag(0x2, mark("Can be copied to the PSP")), flag(0x8, mark("XMB is always on in the game")),
        flag(0x10, mark("XMB is off in the game")), flag(0x20, mark("Your own background music in the game")), flag(0x40, mark("System voice chat")),
        flag(0x800000, mark("Supports the Move controller")), flag(0x100, mark("Warning: Move controller")),
        flag(0x200, mark("Warning: navigation controller (with Move)"), needs: 0x100), flag(0x400, mark("Warning: PlayStation Eye (with Move)"), needs: 0x100),
        flag(0x800, mark("Notice: Move calibration")), flag(0x1000, mark("Warning: stereoscopic 3D")), flag(0x2000, mark("Notice: PlayStation Now beta")),
        flag(0x10000, mark("Disc installs data")), flag(0x20000, mark("Disc has packages (PS3_EXTRA)")), flag(0x80000, mark("Game can be bought")),
        flag(0x100000, mark("License rule")), flag(0x400000, mark("No license logo")), flag(0x200000, mark("PC Engine emulator")),
        flag(0x4000000, mark("NEOGEO emulator (with PC Engine)"), needs: 0x200000),
    ]

    /// An update carries over these groups of values into the installed game.
    static let ps3UpdateAttributes: [SfoFlag] = [
        flag(0x40000, mark("Replaces resolutions, sound formats and Remote Play")), flag(0x100000, mark("Replaces the XMB settings")),
        flag(0x200000, mark("Replaces the Move warnings")), flag(0x400000, mark("Replaces the 3D warning")), flag(0x800000, mark("Replaces the Move support")),
    ]

    static let ps4Attributes: [SfoFlag] = [
        flag(0x1, mark("Supports logout of the first user")), flag(0x2, mark("Cross is the enter button in system dialogs")),
        flag(0x20, mark("The system chooses the enter button in dialogs")), flag(0x4, mark("PS Move warning in the options menu")),
        flag(0x8, mark("Supports stereoscopic 3D")), flag(0x10, mark("Is suspended by the PS button")),
        flag(0x100, mark("Is suspended by the PS button in special resolutions")), flag(0x40, mark("Changes the Share menu")), flag(0x80, mark("Automatic scaling")),
        flag(0x200, mark("HDCP is on")), flag(0x400, mark("HDCP is off (apps that are not games)")), flag(0x10000000, mark("Is not suspended when HDCP is lowered")),
        flag(0x40000000, mark("Expects HDCP 2.2 at startup")), flag(0x4000, mark("Supports PlayStation VR")), flag(0x4000000, mark("Needs PlayStation VR")),
        flag(0x1000000, mark("Supports large VR apps")), flag(0x800000, mark("Supports PS4 Pro (NEO mode)")), flag(0x20000000, mark("Supports HDR")),
        flag(0x8000, mark("CPU mode with 6 cores")), flag(0x10000, mark("CPU mode with 7 cores")), flag(0x800, mark("No limit for USB folders")),
        flag(0x1000, mark("Checks the sign-up")), flag(0x2000, mark("Update over 25 GB")), flag(0x40000, mark("Uses extra USB sound")),
        flag(0x80000, mark("Save data over 1 GB")), flag(0x100000, mark("Uses the HEVC decoder")), flag(0x200000, mark("Limits background downloads")),
        flag(0x400000, mark("Better NP signaling messages")), flag(0x2000000, mark("Text to speech")), flag(0x8000000, mark("Shrinks the download data")),
        flag(0x80000000, mark("Checks the license on the disc")),
    ]

    static let ps4Attributes2: [SfoFlag] = [
        flag(0x1, mark("Initial data for the disc")), flag(0x2, mark("Supports video recording")), flag(0x4, mark("Supports content search")),
        flag(0x8, mark("Compatible content format")), flag(0x10, mark("PS VR: eye distance is off")), flag(0x20, mark("PS VR: eye distance can change")),
        flag(0x40, mark("Can resize the download data")), flag(0x2000, mark("Can resize the download data 1")), flag(0x400, mark("Download data version 2")),
        flag(0x80, mark("No system speech in the bitstream")), flag(0x100, mark("Separate broadcast mode")), flag(0x200, mark("No dummy load for PS Move tracking")),
        flag(0x800, mark("One-on-one matches with an old SDK")), flag(0x1000, mark("Team tournaments with an old SDK")),
        flag(0x40000, mark("Free-for-all tournaments")), flag(0x4000, mark("256 MB of additional flexible memory")), flag(0x8000, mark("2 MB pages (1)")),
        flag(0x10000, mark("2 MB pages (2)")), flag(0x20000, mark("Save data backup uses the disk budget of the app")), flag(0x400000, mark("Faster save data")),
        flag(0x100000, mark("Uses the scheduler of SDK 6.50")), flag(0x200000, mark("Uses the library HubAppUtil")),
    ]

    static let vitaAttributes: [SfoFlag] = [
        flag(0x2, mark("Uses the location")), flag(0x80, mark("Shows the information bar at startup")), flag(0x100, mark("White information bar")),
        flag(0x200, mark("Transparent information bar")), flag(0x400, mark("Trial that can be upgraded")), flag(0x200000, mark("Health warning in the manual")),
        flag(0x2000000, mark("Uses the Twitter dialog")), flag(0x8000, mark("No communication zone")), flag(0x10000, mark("No LiveArea screenshot")),
        flag(0x4000000, mark("Runs in the background")), flag(0x8000000, mark("Teleport")), flag(0x10000000, mark("No touch emulation")),
    ]

    // Parameters

    static let ps3: [SfoKeyInfo] = [
        text("TITLE", mark("Title"), 128),
        text("TITLE_ID", mark("Title ID"), 16, "NPEB00001"),
        text("CONTENT_ID", mark("Content ID"), 48, "EP0001-NPEB00001_00-0000000000000000"),
        choice("CATEGORY", mark("Category"), ps3Categories, type: .text),
        text("VERSION", mark("Version"), 8, "01.00"),
        text("APP_VER", mark("App version"), 8, "01.00"),
        text("PS3_SYSTEM_VER", mark("Required firmware"), 8, "04.8000"),
        choice("PARENTAL_LEVEL", mark("Parental level"), levels),
        choice("BOOTABLE", mark("Can be started"), bootable),
        text("NP_COMMUNICATION_ID", mark("NP communication ID"), 16, "NPWR00001_00"),
        flags("RESOLUTION", mark("Resolutions")),
        flags("SOUND_FORMAT", mark("Sound formats")),
        flags("ATTRIBUTE", mark("Attributes")),
        text("TARGET_APP_VER", mark("App version to update"), 8, "01.00", isRare: true),
        flags("REGION_DENY", mark("Blocked regions"), isRare: true),
        text("SUB_TITLE", mark("Subtitle"), 128, isRare: true),
        long("DETAIL", mark("Details"), 1024),
        long("LICENSE", mark("License text"), 512),
        text("GAMEDATA_ID", mark("Game data ID"), 32, isRare: true),
        text("PATCH_FILE", mark("Patch file"), 32, isRare: true),
        number("ITEM_PRIORITY", mark("Priority in the list")),
        number("LANG", mark("Language number")),
        number("XMB_APPS", mark("XMB apps")),
        text("SAVEDATA_DIRECTORY", mark("Save data folder"), 64, isRare: true),
        text("SAVEDATA_LIST_PARAM", mark("Save data list value"), 8, isRare: true),
        SfoKeyInfo(key: "ACCOUNT_ID", text: mark("Account ID"), type: .textUnterminated, maxLength: 16, display: .text, isRare: true),
        data("PARAMS", mark("Save data settings"), 1024),
        data("PARAMS2", mark("Save data settings 2"), 12),
        text("NPCOMMID", mark("NP communication ID"), 16, isRare: true),
        data("PADDING", mark("Filler"), 8),
        number("SOURCE", mark("Source")),
        choice("PARENTAL_LEVEL_A", mark("Parental level (America)"), levels, isRare: true),
        choice("PARENTAL_LEVEL_C", mark("Parental level (China)"), levels, isRare: true),
        choice("PARENTAL_LEVEL_E", mark("Parental level (Europe)"), levels, isRare: true),
        choice("PARENTAL_LEVEL_H", mark("Parental level (Hong Kong)"), levels, isRare: true),
        choice("PARENTAL_LEVEL_J", mark("Parental level (Japan)"), levels, isRare: true),
        choice("PARENTAL_LEVEL_K", mark("Parental level (Korea)"), levels, isRare: true),
    ]

    static let ps4: [SfoKeyInfo] = [
        text("TITLE", mark("Title"), 128),
        text("TITLE_ID", mark("Title ID"), 12, "CUSA00001"),
        text("CONTENT_ID", mark("Content ID"), 48, "EP0001-CUSA00001_00-0000000000000000"),
        choice("CATEGORY", mark("Category"), appCategories, type: .text),
        text("VERSION", mark("Version"), 8, "01.00"),
        text("APP_VER", mark("App version"), 8, "01.00"),
        version("SYSTEM_VER", mark("Required firmware"), "05050000"),
        choice("PARENTAL_LEVEL", mark("Parental level"), levels),
        choice("APP_TYPE", mark("App type"), appTypes),
        choice("DOWNLOAD_DATA_SIZE", mark("Download data size"), downloadSizes),
        text("PUBTOOLINFO", mark("Tool information"), 512, "c_date=20200101"),
        version("PUBTOOLVER", mark("Tool version"), "03870000"),
        flags("ATTRIBUTE", mark("Attributes")),
        flags("ATTRIBUTE2", mark("Attributes 2")),
        version("PUBTOOLMINVER", mark("Lowest tool version"), "02990000", isRare: true),
        text("FORMAT", mark("Format"), 4, "obs", isRare: true),
        number("DOWNLOAD_DATA_SIZE_1", mark("Download data size 1 (MB)")),
        choice("REMOTE_PLAY_KEY_ASSIGN", mark("Remote Play buttons"), buttonPatterns, isRare: true),
        choice("IRO_TAG", mark("Theme type"), themeTypes, isRare: true),
        text("INSTALL_DIR_SAVEDATA", mark("Shares the save data of"), 12, "CUSA00001", isRare: true),
        text("SERVICE_ID_ADDCONT_ADD_1", mark("Uses the add-ons of (1)"), 20, "EP0001-CUSA00001_00", isRare: true),
        text("SERVICE_ID_ADDCONT_ADD_2", mark("Uses the add-ons of (2)"), 20, "EP0001-CUSA00001_00", isRare: true),
        text("SERVICE_ID_ADDCONT_ADD_3", mark("Uses the add-ons of (3)"), 20, "EP0001-CUSA00001_00", isRare: true),
        text("SERVICE_ID_ADDCONT_ADD_4", mark("Uses the add-ons of (4)"), 20, "EP0001-CUSA00001_00", isRare: true),
        text("SERVICE_ID_ADDCONT_ADD_5", mark("Uses the add-ons of (5)"), 20, "EP0001-CUSA00001_00", isRare: true),
        text("SERVICE_ID_ADDCONT_ADD_6", mark("Uses the add-ons of (6)"), 20, "EP0001-CUSA00001_00", isRare: true),
        text("SERVICE_ID_ADDCONT_ADD_7", mark("Uses the add-ons of (7)"), 20, "EP0001-CUSA00001_00", isRare: true),
        number("USER_DEFINED_PARAM_1", mark("Custom value 1")),
        number("USER_DEFINED_PARAM_2", mark("Custom value 2")),
        number("USER_DEFINED_PARAM_3", mark("Custom value 3")),
        number("USER_DEFINED_PARAM_4", mark("Custom value 4")),
        number("DEV_FLAG", mark("Development switch")),
        number("PT_PARAM", mark("PT value")),
        number("SELF_2MIB_PAGE_AMOUNT", mark("Memory in 2 MB pages")),
        text("TARGET_APP_VER", mark("App version to update"), 8, "01.00", isRare: true),
        text("MAINTITLE", mark("Save data title"), 128, isRare: true),
        text("SUBTITLE", mark("Subtitle"), 128, isRare: true),
        long("DETAIL", mark("Details"), 1024),
        text("SAVEDATA_DIRECTORY", mark("Save data folder"), 32, isRare: true),
        number("SAVEDATA_LIST_PARAM", mark("Save data list value")),
        data("SAVEDATA_BLOCKS", mark("Save data blocks"), 8),
        data("ACCOUNT_ID", mark("Account ID"), 8),
        data("PARAMS", mark("Save data settings"), 1024),
    ]

    static let psp: [SfoKeyInfo] = [
        text("TITLE", mark("Title"), 128),
        text("DISC_ID", mark("Disc ID"), 16, "ULES00001"),
        choice("CATEGORY", mark("Category"), pspCategories, type: .text),
        text("DISC_VERSION", mark("Version"), 8, "1.00"),
        text("PSP_SYSTEM_VER", mark("Required firmware"), 8, "6.60"),
        choice("PARENTAL_LEVEL", mark("Parental level"), levels),
        choice("BOOTABLE", mark("Can be started"), bootable),
        number("DISC_NUMBER", mark("Disc number"), isRare: false),
        number("DISC_TOTAL", mark("Number of discs"), isRare: false),
        choice("REGION", mark("Region"), [value("32768", mark("All regions"))]),
        choice("MEMSIZE", mark("More memory (PSP-2000 and later)"), noYes),
        choice("USE_USB", mark("Uses USB accessories"), noYes),
        text("APP_VER", mark("App version"), 8, "01.00", isRare: true),
        number("ATTRIBUTE", mark("Attributes")),
        number("HRKGMP_VER", mark("Library version (HRKGMP)")),
        text("TARGET_APP_VER", mark("App version to update"), 8, "01.00", isRare: true),
        text("GAMEDATA_ID", mark("Game data ID"), 32, isRare: true),
        text("PBOOT_TITLE", mark("Title of the update"), 128, isRare: true),
        text("UPDATER_VER", mark("Firmware of the updater"), 8, "6.60", isRare: true),
        text("DRIVER_PATH", mark("Driver path"), 64, isRare: true),
        text("SAVEDATA_TITLE", mark("Save data title"), 128, isRare: true),
        long("SAVEDATA_DETAIL", mark("Save data details"), 1024),
        text("SAVEDATA_DIRECTORY", mark("Save data folder"), 64, isRare: true),
        data("SAVEDATA_FILE_LIST", mark("Save data files"), 3168),
        data("SAVEDATA_PARAMS", mark("Save data settings"), 128),
    ]

    static let vita: [SfoKeyInfo] = [
        text("TITLE", mark("Title"), 128),
        text("STITLE", mark("Short title"), 52),
        text("TITLE_ID", mark("Title ID"), 12, "PCSB00001"),
        text("CONTENT_ID", mark("Content ID"), 48, "EP0001-PCSB00001_00-0000000000000000"),
        choice("CATEGORY", mark("Category"), appCategories, type: .text),
        text("VERSION", mark("Version"), 8, "01.00"),
        text("APP_VER", mark("App version"), 8, "01.00"),
        text("PSP2_DISP_VER", mark("Displayed firmware"), 8, "03.600"),
        version("PSP2_SYSTEM_VER", mark("Required firmware"), "03600000"),
        choice("PARENTAL_LEVEL", mark("Parental level"), levels),
        number("SAVEDATA_MAX_SIZE", mark("Maximum save data size (KB)"), isRare: false),
        text("INSTALL_DIR_ADDCONT", mark("Shares the add-ons of"), 12, "PCSB00001"),
        text("INSTALL_DIR_SAVEDATA", mark("Shares the save data of"), 12, "PCSB00001"),
        text("NP_COMMUNICATION_ID", mark("NP communication ID"), 16, "NPWR00001_00"),
        text("PUBTOOLINFO", mark("Tool information"), 512, "c_date=20140101"),
        flags("ATTRIBUTE", mark("Attributes")),
        choice("ATTRIBUTE2", mark("Memory"), vitaMemory),
        number("ATTRIBUTE_MINOR", mark("More attributes")),
        flags("REGION_DENY", mark("Blocked regions"), isRare: true),
        number("GC_RO_SIZE", mark("Game card: size of the read-only part")),
        number("GC_RW_SIZE", mark("Game card: size of the writable part")),
        text("PARENT_DIRECTORY", mark("Folder"), 64, isRare: true),
        text("SUB_TITLE", mark("Subtitle"), 128, isRare: true),
        long("DETAIL", mark("Details"), 1024),
        data("ACCOUNT_ID", mark("Account ID"), 8),
        data("PARAMS", mark("Save data settings"), 1024),
    ]
}
