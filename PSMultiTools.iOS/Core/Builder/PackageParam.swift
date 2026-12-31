// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// The values of param.json that other parts of a package repeat.
struct PackageParam {
    /// The value for a version that is zero or missing: 2.00. The console refuses packages without these versions.
    private static let lowestVersion = "0x0200000000000000"

    // Values of applicationDrmType: an application without a license, and the full version of a game.
    private static let free = "free"
    private static let standard = "standard"

    private static let drmKey = "applicationDrmType"
    private static let sdkKey = "sdkVersion"
    private static let systemKey = "requiredSystemSoftwareVersion"

    /// param.json as it is stored in the package.
    let data: [UInt8]

    /// Empty when param.json has none.
    let contentId: String
    let contentVersion: String
    let masterVersion: String
    let requiredSystemVersion: String
    let drmType: String

    /// Empty when param.json has none.
    let sdkVersion: String

    /// True when the application only opens an address and needs no program for it.
    let hasLink: Bool

    /// The title in the default language, or the first one that is there.
    let titleName: String

    /// The content version with two digits for the first part and three for each of the others: "01.002.003" is 0x01002003.
    let packedContentVersion: Int

    private init(_ data: [UInt8], _ root: JsonObject) {
        self.data = data
        contentId = Self.textOf(root, "contentId") ?? ""
        contentVersion = Self.textOf(root, "contentVersion") ?? "01.000.000"
        masterVersion = Self.textOf(root, "masterVersion") ?? "01.00"
        requiredSystemVersion = Self.textOf(root, Self.systemKey) ?? "0x0000000000000000"
        drmType = Self.textOf(root, Self.drmKey) ?? Self.free
        sdkVersion = Self.textOf(root, Self.sdkKey) ?? ""
        hasLink = Self.textOf(root, "deeplinkUri")?.nilIfEmpty != nil
        titleName = Self.titleOf(root)
        packedContentVersion = Self.packVersion(contentVersion)
    }

    /// False for a free application. All others need a license.
    var needsLicense: Bool { drmType != Self.free }

    /// The version of the SDK as a number, or 0.
    var sdkVersionNumber: Int {
        guard sdkVersion.hasPrefixIgnoreCase("0x") else { return 0 }
        let digits = sdkVersion.dropFirst(2)
        return Self.isHex(digits) ? UInt(digits, radix: 16).map { Int(bitPattern: $0) } ?? 0 : 0
    }

    /// The minimum system version the way the description of a package shows it: "0x0451000000000000" is "04.510.000.00000000".
    var displaySystemVersion: String {
        var digits = requiredSystemVersion.trim()
        if digits.hasPrefixIgnoreCase("0x") { digits = String(digits.dropFirst(2)) }
        digits = digits.padStart(16, "0")
        if digits.utf16.count != 16 || !Self.isHex(digits) { return "00.000.000.00000000" }
        let signs = Array(digits)
        return [signs[0..<2], signs[2..<5], signs[5..<8], signs[8...]].map { String($0) }.joined(separator: ".")
    }

    /// Reads param.json and prepares it for a fake-signed package. Versions that are missing are added, and versions that are zero are raised.
    /// - Parameter hasProgram: True for an application with a program. It always has a license for the full version, so its applicationDrmType becomes
    ///   "standard". With "upgradable" kstuff would start the trial. Demos stay demos.
    static func read(_ file: [UInt8], _ isApplication: Bool, _ hasProgram: Bool) throws -> PackageParam {
        var text = file.text()
        if isApplication && hasProgram {
            text = Pattern("(\"\(drmKey)\"\\s*:\\s*\")(?!demo\")(?:[^\"\\\\]|\\\\.)*\"").replace(text) { $0[1] + standard + "\"" }
        }
        var needed = [(systemKey, lowestVersion)]
        if isApplication { needed.append((sdkKey, lowestVersion)) }
        if isApplication && hasProgram { needed.append((drmKey, standard)) }
        let root = try parse(text)
        for (key, value) in needed where root[key] == nil {
            if let start = text.range(of: "{", options: .literal) { text.replaceSubrange(start, with: "{\"" + key + "\": \"" + value + "\",") }
        }
        for key in [sdkKey, systemKey] { text = Pattern("(\"\(key)\"\\s*:\\s*\")0x0+\"").replace(text) { $0[1] + lowestVersion + "\"" } }
        return PackageParam(text.utf8Bytes, try parse(text))
    }

    /// Reads the text, which has to be valid JSON.
    private static func parse(_ text: String) throws -> JsonObject {
        let reader = JsonReader(text: text.removePrefix("\u{FEFF}"), tolerance: .none)
        let root: Json
        do {
            _ = try reader.next()
            root = try readValue(reader)
            _ = try reader.next()
        } catch let error as JsonException {
            throw FormatException(t(mark("LibProsperoPkg", "sce_sys/param.json cannot be read. {0}"), error.problem), cause: error)
        }
        guard let values = root.object, !values.isEmpty else { throw FormatException(t(mark("LibProsperoPkg", "sce_sys/param.json has no values."))) }
        return values
    }

    /// Only groups and texts keep their content.
    private static func readValue(_ reader: JsonReader) throws -> Json {
        switch reader.token {
        case .groupStart:
            var values = JsonObject()
            while try reader.next(), reader.token != .groupEnd {
                let name = reader.name()
                // Nobody knows which one of two values with the same name counts for the console.
                if values[name] != nil { throw FormatException(t("param.json is damaged.")) }
                _ = try reader.next()
                values[name] = try readValue(reader)
            }
            return .object(values)
        case .listStart:
            while try reader.next(), reader.token != .listEnd { _ = try readValue(reader) }
            return .null
        case .text: return .text(reader.text())
        default: return .null
        }
    }

    /// The value when it is a text, and nil for all others.
    private static func textOf(_ group: JsonObject, _ name: String) -> String? { if case let .text(text)? = group[name] { text } else { nil } }

    private static func titleOf(_ root: JsonObject) -> String {
        guard let languages = root.obj("localizedParameters") else { return "" }
        let preferred = languages.obj(textOf(languages, "defaultLanguage") ?? "en-US")
        for language in [preferred] + languages.names.map({ languages.obj($0) }) {
            if let title = language.flatMap({ textOf($0, "titleName") })?.nilIfEmpty { return title }
        }
        return ""
    }

    private static func packVersion(_ version: String) -> Int {
        let parts = version.components(separatedBy: ".")
        var packed = 0
        for i in 0..<3 {
            let digits = i == 0 ? 2 : 3
            let part = parts.at(i)?.trim() ?? ""
            let isValid = (1...digits).contains(part.utf8.count) && part.allSatisfy(\.isAsciiDigit)
            packed = packed << (digits * 4) | (isValid ? Int(part, radix: 16)! : 0)
        }
        return packed
    }

    private static func isHex(_ text: some StringProtocol) -> Bool { text.utf8.allSatisfy { hexDigit($0) != nil } }
}
