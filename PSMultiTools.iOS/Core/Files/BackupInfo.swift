import Foundation

/// What a backup or package tells about itself. Unknown values are "".
/// Region, type and group are English, because they become a part of file names. Show them with t(info.region).
struct BackupInfo: Hashable {
    var console: ConsoleId
    var title = ""
    /// Title ID as the console writes it, for example BLES01234, SLUS-20002 or CUSA00900.
    var id = ""
    var contentId = ""
    /// "Europe", "USA", "Japan", "Asia", "Korea", "China" or "International".
    var region = ""
    /// Version of the game, for example 01.05.
    var version = ""
    /// "Game", "Update", "Add-on", ...
    var type = ""
    /// Lowest firmware, for example 4.75.
    var firmware = ""
    /// Why the title is missing, or nil.
    var titleProblem: String?
    /// The value CATEGORY of its PARAM.SFO.
    var category = ""
    /// Where a library shows it: "Games", "Updates", "Add-ons", "Homebrew", ...
    var group = BackupGroups.games
    /// How many bytes are missing at the end of a package or of a PS3 disc, for example after an interrupted download.
    var missingBytes = 0
}

extension BackupInfo {
    /// Largest PARAM.SFO on a disc that is read.
    private static let maxParameters = 1 << 20
    private static let packageDisc = "Install Disc"

    /// Folders of discs with the parameters and pictures of films and music.
    static let umdFolders = ["UMD_VIDEO", "UMD_AUDIO"]

    /// Trademark signs, symbols of the consoles and characters without width.
    static let marks = Pattern("[™®©\\u2120\\uE000-\\uF8FF\\u200B-\\u200F\\u2060\\uFEFF]")
    private static let discNumber = Pattern("[\(blanks)]*[\\[(]Disc[\(blanks)]?([0-9]+)([\(blanks)]?of[\(blanks)]?[0-9]+)?[\\])]", ignoreCase: true)
    private static let gaps = Pattern("[\(blanks)\\p{Cc}]+")
    private static let longVersion = Pattern("^0?([0-9]+)\\.([0-9]{2})")

    /// A game folder or a disc of the PS3.
    /// - Parameter packages: The parameters in the folder PKGDIR. They are only needed for the discs that ``isPackageDisc(_:)`` finds.
    static func ofPs3(_ sfo: SfoFile, packages: SfoFile? = nil) -> BackupInfo {
        let id = sfo.text("TITLE_ID")
        let category = sfo.text("CATEGORY")
        let own = cleanTitle(sfo.text("TITLE"))
        return BackupInfo(
            console: .ps3, title: isPackageDisc(sfo) ? cleanTitle((packages?.text("TITLE")).orEmpty).nilIfEmpty ?? own : own, id: id, region: regionOf(id),
            version: sfo.text("APP_VER").nilIfEmpty ?? sfo.text("VERSION"), type: mark("Game"), firmware: shortVersion(sfo.text("PS3_SYSTEM_VER")),
            category: category, group: BackupGroups.ofPs3(category)
        )
    }

    /// Discs that only install packages are called "Install Disc" and name the game in the folder PKGDIR.
    static func isPackageDisc(_ sfo: SfoFile) -> Bool { cleanTitle(sfo.text("TITLE")).equalsIgnoreCase(packageDisc) }

    /// A game folder or a disc of the PSP.
    static func ofPsp(_ sfo: SfoFile) -> BackupInfo {
        let id = sfo.text("DISC_ID")
        let category = sfo.text("CATEGORY")
        return BackupInfo(
            console: .psp, title: cleanTitle(sfo.text("TITLE")), id: id, region: regionOf(id), version: sfo.text("DISC_VERSION"), type: mark("Game"),
            firmware: sfo.text("PSP_SYSTEM_VER"), category: category, group: BackupGroups.ofPsp(category)
        )
    }

    /// A PBP file: a PSP game from the store, a PS1 classic or homebrew.
    /// - Parameters:
    ///   - discId: Title ID of the disc inside.
    ///   - isPs1: True when the file contains PS1 discs.
    static func ofPbp(_ sfo: SfoFile?, _ discId: String, _ isPs1: Bool) -> BackupInfo {
        var info = sfo.map(ofPsp) ?? BackupInfo(console: .psp, type: mark("Game"), titleProblem: t("The package has no PARAM.SFO."))
        if info.id.isEmpty { info.id = discId }
        info.group = BackupGroups.ofPsp(info.category, isPs1: isPs1)
        // Homebrew often uses the ID of the examples in the development kit, which says nothing about the region.
        info.region = info.group == BackupGroups.homebrew ? "" : regionOf(info.id)
        return info
    }

    /// An extracted application of the PS Vita, or a package with its own values.
    static func ofVita(_ sfo: SfoFile, contentId: String = "", firmware: String = "", contentType: Int = 0) -> BackupInfo {
        let id = sfo.text("TITLE_ID")
        let content = contentId.nilIfEmpty ?? sfo.text("CONTENT_ID")
        let category = sfo.text("CATEGORY")
        return BackupInfo(
            console: .vita, title: cleanTitle(sfo.text("TITLE")), id: id, contentId: content, region: regionOf(id, contentId: content), version: sfo.text("APP_VER"),
            type: typeOf(category), firmware: shortVersion(firmware.nilIfEmpty ?? sfo.text("PSP2_DISP_VER")), category: category,
            group: BackupGroups.ofVita(category, contentType: contentType)
        )
    }

    /// A VPK file with homebrew for the PS Vita.
    static func ofVpk(_ sfo: SfoFile?) throws -> BackupInfo {
        guard let sfo else { throw FormatException(t("This VPK file has no sce_sys/param.sfo.")) }
        var info = ofVita(sfo)
        info.group = BackupGroups.homebrew
        return info
    }

    /// An extracted application of the PS4, or a package. A package gives its own IDs and the English name of its type.
    /// - Parameter sfo: Nil when the package has none, which is an error.
    static func ofPs4(_ sfo: SfoFile?, contentId: String? = nil, titleId: String = "", type: String? = nil, missingBytes: Int = 0) throws -> BackupInfo {
        guard let sfo else { throw FormatException(t("The package has no PARAM.SFO.")) }
        let content = contentId ?? sfo.text("CONTENT_ID")
        let system = sfo.number("SYSTEM_VER") ?? 0
        let firmware = system > 0 ? hex(system >> 24) + "." + hex(system >> 16 & 0xFF, digits: 2) : ""
        let category = sfo.text("CATEGORY")
        return BackupInfo(
            console: .ps4, title: cleanTitle(sfo.text("TITLE")), id: sfo.text("TITLE_ID").nilIfEmpty ?? titleId, contentId: content, region: regionOf("", contentId: content),
            version: sfo.text("APP_VER").nilIfEmpty ?? sfo.text("VERSION"), type: type ?? typeOf(category), firmware: firmware, category: category,
            group: BackupGroups.ofPs4(category), missingBytes: max(0, missingBytes)
        )
    }

    /// A package of the PS5 with the values that its reader found.
    static func ofPs5(_ title: String, _ id: String, _ contentId: String, _ version: String, _ type: String, _ firmware: String) -> BackupInfo {
        BackupInfo(
            console: .ps5, title: cleanTitle(title), id: id, contentId: contentId, region: regionOf(id, contentId: contentId), version: version, type: type,
            firmware: firmware, group: BackupGroups.ofPs5(type, contentId)
        )
    }

    /// The error for a package of the PS5 without readable details. `problem` says more about it.
    static func unreadablePs5(_ problem: String?) -> FormatException { FormatException(problem ?? t("The details of the package cannot be read.")) }

    /// An extracted application of the PS5, by its param.json.
    static func ofPs5(_ param: [UInt8]) throws -> BackupInfo {
        let root = try JsonFile.read(param, "param.json").root
        let contentId = root.text("contentId")
        let id = root.text("titleId").nilIfEmpty ?? Ps5ParamInfo.titleIdOf(contentId)
        let version = root.text("contentVersion").nilIfEmpty ?? root.text("masterVersion")
        var info = ofPs5(titleOf(root), id, contentId, version, categoryOf(root), JsonRules.firmwareText(root.text("requiredSystemSoftwareVersion")))
        info.group = BackupGroups.ofPs5(root, contentId, id)
        return info
    }

    /// A package of PS3, PSP or PS Vita.
    /// - Parameters:
    ///   - sfo: Nil when the package has none that can be read. The IDs of its header are known then.
    ///   - filesProblem: Why the files of the package cannot be read, or nil.
    ///   - contentType: The type in the header, for themes of the PS Vita.
    ///   - isPs1: True for a PSP package with a PS1 classic.
    static func ofNpPackage(
        _ console: ConsoleId, _ titleId: String, _ contentId: String, _ isUpdate: Bool, _ firmware: String, _ sfo: SfoFile?,
        filesProblem: String? = nil, missingBytes: Int = 0, contentType: Int = 0, isPs1: Bool = false
    ) -> BackupInfo {
        let missing = max(0, missingBytes)
        if let sfo, console == .vita {
            var info = ofVita(sfo, contentId: contentId, firmware: firmware, contentType: contentType)
            info.missingBytes = missing
            return info
        }
        let category = sfo?.text("CATEGORY") ?? ""
        let group = switch console {
        case .psp: BackupGroups.ofPsp(category, isPs1: isPs1, isPackage: true)
        case .vita: BackupGroups.ofVita(category, contentType: contentType)
        default: BackupGroups.ofPs3(category, isUpdate: isUpdate)
        }
        var info = BackupInfo(
            console: console, id: titleId, contentId: contentId, region: regionOf(titleId, contentId: contentId), type: isUpdate ? mark("Update") : mark("Game"),
            firmware: firmware, category: category, group: group, missingBytes: missing
        )
        guard let sfo else {
            info.titleProblem = filesProblem ?? t("The package has no PARAM.SFO.")
            return info
        }
        info.title = cleanTitle(sfo.text("TITLE"))
        info.id = sfo.text("TITLE_ID").nilIfEmpty ?? titleId
        info.version = sfo.text("APP_VER").nilIfEmpty ?? sfo.text("VERSION")
        if firmware.isEmpty { info.firmware = shortVersion(sfo.text("PS3_SYSTEM_VER")) }
        return info
    }

    /// A disc of PS3, PSP, PS2 or PS1.
    /// - Parameter titleOf: Looks for the title of a PS1 or PS2 disc, because it is not on the disc.
    static func ofDisc(_ disc: DiscReader, _ titleOf: (ConsoleId, String) -> String?) throws -> BackupInfo {
        if let parameters = try disc.readFile("PS3_GAME/PARAM.SFO", maxParameters) {
            let sfo = try SfoFile.parse(parameters)
            let packages = isPackageDisc(sfo) ? try disc.readFile("PS3_GAME/PKGDIR/PARAM.SFO", maxParameters) : nil
            var info = ofPs3(sfo, packages: packages.flatMap(SfoFile.tryParse))
            info.missingBytes = try disc.missingBytes
            return info
        }
        if let parameters = try disc.readFile("PSP_GAME/PARAM.SFO", maxParameters) { return ofPsp(try SfoFile.parse(parameters)) }
        guard let id = try disc.titleId else { throw FormatException(t("The disc has no title ID that the program knows.")) }
        return ofClassic(try disc.isPs2 ? .ps2 : .ps1, id, titleOf)
    }

    /// A film or an album on UMD, nil for all other discs. They have the files of a game in another folder.
    static func ofUmd(_ disc: DiscReader) throws -> BackupInfo? {
        for folder in umdFolders { if let parameters = try disc.readFile(folder + "/PARAM.SFO", maxParameters) { return ofPsp(try SfoFile.parse(parameters)) } }
        return nil
    }

    /// A PS1 or PS2 game of which only the ID is known.
    static func ofClassic(_ console: ConsoleId, _ id: String, _ titleOf: (ConsoleId, String) -> String?) -> BackupInfo {
        let title = titleOf(console, id)
        let problem = title == nil ? t("The lists of titles do not contain {0}.", id) : nil
        return BackupInfo(console: console, title: cleanTitle(title.orEmpty), id: id, region: regionOf(id), type: mark("Game"), titleProblem: problem)
    }

    /// Region of a title ID. PS4 and PS5 IDs do not tell it, there the content ID counts.
    static func regionOf(_ id: String, contentId: String = "") -> String {
        let disc = TitleIds.regionOf(id)
        if !disc.isEmpty { return disc == "US" ? "USA" : disc }
        let letters = Array(id.uppercased())
        if letters.count > 3 && letters.starts(with: "PCS") {
            switch letters[3] {
            case "A", "E": return "USA"
            case "B", "F": return mark("Europe")
            case "C", "G": return mark("Japan")
            case "D", "H": return mark("Asia")
            case "I": return mark("International")
            default: return ""
            }
        }
        // Discs and downloads of PS3 and PSP: the third letter is the region.
        if letters.count > 3 && ["BL", "BC", "NP", "UL", "UC"].contains(String(letters[0..<2])) {
            switch letters[2] {
            case "E": return mark("Europe")
            case "U": return "USA"
            case "J": return mark("Japan")
            case "A", "H": return mark("Asia")
            case "K": return mark("Korea")
            case "I": return mark("International")
            default: return ""
            }
        }
        switch contentId.prefix(1).uppercased() {
        case "E": return mark("Europe")
        case "U": return "USA"
        case "J": return mark("Japan")
        case "H": return mark("Asia")
        case "K": return mark("Korea")
        case "C": return mark("China")
        case "I": return mark("International")
        default: return ""
        }
    }

    /// One line without trademark signs and console symbols. "Game [Disc1of2]" becomes "Game (Disc 1)" as in the Redump database.
    static func cleanTitle(_ title: String) -> String { gaps.replace(discNumber.replace(marks.replace(title, with: "")) { " (Disc " + $0[1] + ")" }, with: " ").trim() }

    /// The title in the default language, else in English, else in any language.
    static func titleOf(_ param: JsonGroup) -> String {
        guard let languages = param["localizedParameters"] as? JsonGroup else { return "" }
        for language in [languages.text(JsonRegions.defaultLanguage), "en-US", "en-GB", "ja-JP", "ko-KR", "zh-Hant", "zh-Hans", "ar-AE"] + languages.names {
            if let title = (languages[language] as? JsonGroup)?.text(JsonRegions.titleName).trim().nilIfEmpty { return title }
        }
        return ""
    }

    /// The kind of an application of the PS5, "" when it does not tell one.
    private static func categoryOf(_ param: JsonGroup) -> String { param.number("applicationCategoryType").map(Ps5ParamInfo.describeCategory) ?? "" }

    private static func typeOf(_ category: String) -> String {
        switch category {
        case "gp": mark("Update")
        case "ac": mark("Add-on")
        default: mark("Game")
        }
    }

    /// "03.4100" becomes "3.41".
    private static func shortVersion(_ text: String) -> String { longVersion.find(text).map { $0[1] + "." + $0[2] } ?? "" }
}
