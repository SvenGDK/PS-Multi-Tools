import Foundation

/// The values of a PS5 param.json that are shown to the user.
struct Ps5ParamInfo {
    /// Everything in the file, also unknown keys.
    let root: JsonObject

    var contentId: String { root.text("contentId") }
    var titleId: String { root.text("titleId").nilIfEmpty ?? Self.titleIdOf(contentId) }
    var conceptId: String { root.text("conceptId") }
    var contentVersion: String { root.text("contentVersion") }
    var masterVersion: String { root.text("masterVersion") }
    var sdkVersion: String { root.text("sdkVersion") }
    var requiredSystemVersion: String { root.text("requiredSystemSoftwareVersion") }
    var drmType: String { root.text("applicationDrmType") }
    var deeplinkUri: String { root.text("deeplinkUri") }

    /// applicationCategoryType, nil when missing.
    var category: Int? {
        guard case let .word(word)? = root["applicationCategoryType"] else { return nil }
        return Int(word)
    }

    /// "Game", "Media app", ... or "" when there is no category. English and good for t(variable).
    var categoryText: String { category.map(Self.describeCategory) ?? "" }

    /// Required firmware as "09.00", "" when any version is fine.
    var requiredFirmware: String { Self.firmwareText(requiredSystemVersion) }

    /// The title in the default language, else in English, else in any language.
    var title: String {
        guard let languages = root.obj("localizedParameters") else { return "" }
        let order = [languages.text("defaultLanguage"), "en-US", "en-GB", "ja-JP", "ko-KR", "zh-Hant", "zh-Hans", "ar-AE"] + languages.names
        for language in order {
            if let title = languages.obj(language)?.text("titleName").trim(), !title.isEmpty { return title }
        }
        return ""
    }

    /// The complete param.json with all unknown keys, in the form the publishing tools write it.
    func toJson() -> String { ExactJson.write(.object(root), indent: "  ") }

    /// Reads the text of a param.json. Fails with a clear message when it is no JSON object.
    static func parse(_ json: String) throws -> Ps5ParamInfo {
        let value = try JsonText.parse(json) { FormatException(Texts.sentences(t("param.json is damaged."), t("Check line {0}.", $0))) }
        guard let root = value.object else { throw FormatException(t("param.json has no content.")) }
        return Ps5ParamInfo(root: root)
    }

    /// "0x0451000000000000" becomes "04.51", "0x0200000900000000" becomes "02.00.00.09". Zero and unreadable values become "".
    static func firmwareText(_ version: String) -> String {
        let digits = version.hasPrefixIgnoreCase("0x") ? String(version.dropFirst(2)) : version
        let signs = Array(digits.utf8)
        if !(1...16).contains(signs.count) || signs.contains(where: { hexDigit($0) == nil }) || signs.allSatisfy({ $0 == 48 }) { return "" }
        // Short values such as 0x09000000 hold the same digits without the second half.
        let full = signs.count <= 8 ? digits.padStart(8, "0") : String(digits.padStart(16, "0").prefix(8))
        let parts = full.hasSuffix("0000") ? 2 : full.hasSuffix("00") ? 3 : 4
        return full.chunked(2).prefix(parts).joined(separator: ".")
    }

    /// English and good for t(variable).
    static func describeCategory(_ category: Int) -> String {
        switch category {
        case 0: mark("Game")
        case 65536: mark("Media app")
        case 65792: mark("RNPS media app")
        case 131_328: mark("System built-in app")
        case 131_584: mark("Big daemon")
        case 16_777_216: "ShellUI"
        case 33_554_432: mark("Daemon")
        case 67_108_864: "ShellApp"
        default: t("Unknown ({0})", category)
        }
    }

    /// "UP9000-PPSA01234_00-SAMPLEPACKAGE001" becomes "PPSA01234".
    static func titleIdOf(_ contentId: String) -> String {
        let signs = Array(contentId.unicodeScalars)
        return signs.count >= 16 && signs[6] == "-" ? String(String.UnicodeScalarView(signs[7..<16])) : ""
    }

    /// Region of the store a content ID belongs to, "" when unknown. English and good for t(variable).
    static func regionOf(_ contentId: String) -> String {
        switch contentId.first {
        case "U": mark("America")
        case "E": mark("Europe")
        case "J": mark("Japan")
        case "H": mark("Asia")
        case "K": mark("Korea")
        case "C": mark("China")
        case "I": mark("International")
        default: ""
        }
    }
}

extension JsonText {
    private static let blanks = CharacterSet(charactersIn: "\u{FEFF}\0 \r\n\t")

    /// Reads JSON. The block makes the error for damaged JSON and gets the line with the mistake.
    static func parse(_ text: String, _ damaged: (Int) -> UserException) throws -> Json {
        // Line breaks at the start stay, because they count.
        let signs = text.trimMarks().unicodeScalars
        let last = signs.lastIndex { !blanks.contains($0) }
        var parser = JsonParser(last.map { String(signs[...$0]) } ?? "", isStrict: false)
        do {
            return try parser.read()
        } catch is JsonException {
            throw damaged(parser.line)
        }
    }
}
