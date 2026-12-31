// The part that reads UCP archives comes from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

enum TrophyGrade {
    case unknown
    case platinum
    case gold
    case silver
    case bronze

    /// The name for the user, "" for an unknown one.
    var label: String {
        switch self {
        case .unknown: ""
        case .platinum: t(mark("trophy", "Platinum"))
        case .gold: t(mark("trophy", "Gold"))
        case .silver: t(mark("trophy", "Silver"))
        case .bronze: t(mark("trophy", "Bronze"))
        }
    }
}

struct Trophy {
    let id: Int
    let name: String
    let detail: String
    let grade: TrophyGrade
    let isHidden: Bool
    /// The picture as PNG, nil when it is missing.
    let picture: [UInt8]?
}

/// The trophies of a game: TROPHY.TRP of PS3, PS4 and PS Vita or trophy00.ucp of the PS5.
/// PS4 files hold the names encrypted, so only the pictures are listed.
struct TrophySet {
    /// NP communication ID such as NPWR00001_00, "" when unknown.
    let id: String
    let title: String
    let version: String
    /// The icon as PNG, nil when it is missing.
    let icon: [UInt8]?
    let trophies: [Trophy]
    /// Says why the names are missing, or nil.
    var problem: String?

    func count(_ grade: TrophyGrade) -> Int { trophies.reduce(0) { $1.grade == grade ? $0 + 1 : $0 } }

    private static let trp = 0xDCA2_4D00
    private static let ucp = 0xB228_C60A
    private static let row = 0x40
    private static let textElements: Set<String> = ["npcommid", "title-name", "trophyset-version", "name", "detail"]

    /// Reads a trophy file. Nil when the data is something else, for example an encrypted file.
    static func tryRead(_ data: [UInt8]) -> TrophySet? {
        if data.count > row && data.u32be(0) == trp { return try? fromTrp(TrophyArchive(trp: data)) }
        if data.count >= TrophyArchive.ucpHeader && data.u32be(0) == ucp { return try? fromUcp(TrophyArchive(ucp: data)) }
        return nil
    }

    private static func fromTrp(_ archive: TrophyArchive) throws -> TrophySet {
        let icon = archive.read("ICON0.PNG")
        // TROP.SFM holds the names in the default language, TROPCONF.SFM only grades.
        guard let text = archive.text("TROP.SFM") ?? archive.text("TROPCONF.SFM") else {
            let pictures = archive.names.filter { $0.count >= 8 && $0.hasPrefix("TROP") && $0.hasSuffix(".PNG") }.sorted()
            let trophies = pictures.map { picture in
                Trophy(id: idOf(String(picture.dropFirst(4).dropLast(4))), name: "", detail: "", grade: .unknown, isHidden: false, picture: archive.read(picture))
            }
            return TrophySet(id: "", title: "", version: "", icon: icon, trophies: trophies, problem: t("The names and grades are encrypted."))
        }

        var values: [String: String] = [:]
        var trophies: [Trophy] = []
        var inTrophy: [String: String] = [:]
        try XmlText.read(text, { t("The trophy file is damaged.") }, start: { element in
            if element.name == "trophy" { inTrophy = [:] }
            element.keepsText = textElements.contains(element.name)
        }, end: { element in
            if element.isAt(element.name) && values[element.name] == nil { values[element.name] = element.text }
            if element.parent?.name == "trophy" && inTrophy[element.name] == nil { inTrophy[element.name] = element.text.trim() }
            if element.name == "trophy" {
                let id = element.attribute("id")
                trophies.append(Trophy(id: idOf(id), name: inTrophy["name"].orEmpty, detail: inTrophy["detail"].orEmpty, grade: gradeOf(element.attribute("ttype")),
                                       isHidden: element.attribute("hidden") == "yes", picture: archive.read("TROP\(id).PNG")))
            }
        })
        let title = values["title-name"].orEmpty
        return TrophySet(id: values["npcommid"].orEmpty, title: title, version: values["trophyset-version"].orEmpty, icon: icon, trophies: trophies)
    }

    private static func fromUcp(_ archive: TrophyArchive) throws -> TrophySet? {
        guard let text = archive.text("tropconf.json"), let root = try JsonText.parse(text).object else { return nil }
        let language = string(root, "defaultLanguage")
        let any = archive.names.first { $0.hasPrefix("TROPMETA_") }
        let texts = archive.text("tropmeta_\(language).json") ?? archive.text("tropmeta_en-US.json") ?? any.flatMap { archive.text($0) } ?? "{}"
        let metadata = try JsonText.parse(texts).object?.obj("metadata")
        var names: [String: JsonObject] = [:]
        for item in (metadata?.list("trophyMetadata") ?? []).compactMap(\.object) { names[string(item, "id")] = item }
        let trophies = root.list("trophies").compactMap(\.object).map { item in
            let id = string(item, "id")
            let words = names[id] ?? [:]
            return Trophy(id: idOf(id), name: string(words, "name").trim(), detail: string(words, "detail").trim(), grade: gradeOf(string(item, "grade")),
                          isHidden: item["hidden"] == .word("true"), picture: archive.read("trop\(id).png"))
        }
        let icon = archive.read("icon0_\(language).png") ?? archive.read("icon0.png")
        let title = string(metadata?.obj("titleMetadata") ?? [:], "name")
        return TrophySet(id: string(root, "trophyNpCommId"), title: title, version: string(root, "trophySetVersion"), icon: icon, trophies: trophies)
    }

    /// A text of an object. Numbers do not count.
    private static func string(_ object: JsonObject, _ key: String) -> String {
        if case let .text(text)? = object[key] { text } else { "" }
    }

    private static func idOf(_ text: String) -> Int { text.allSatisfy(\.isAsciiDigit) ? Int(text) ?? 0 : 0 }

    private static func gradeOf(_ letter: String) -> TrophyGrade {
        switch letter.uppercased() {
        case "P": .platinum
        case "G": .gold
        case "S": .silver
        case "B": .bronze
        default: .unknown
        }
    }
}

/// The files of an archive by their names in upper case, because the case differs between the consoles. The data is only copied when it is needed.
private struct TrophyArchive {
    static let ucpHeader = 0x60
    private static let row = 0x40
    private static let name = 0x20

    private let data: [UInt8]
    private var files: [String: (offset: Int, size: Int)] = [:]
    /// In the order of the archive.
    private(set) var names: [String] = []

    init(trp data: [UInt8]) throws {
        self.data = data
        var row = data.u32be(4) >= 3 ? 0x60 : 0x40
        var left = data.u32be(0x10)
        while left > 0 && row + Self.row <= data.count {
            // When a name exists twice, the later file counts.
            guard let part = Self.partAt(data, row) else { throw Self.damaged() }
            let name = data.zeroTerminated(row, Self.name, encoding: .ascii).uppercased()
            if files.updateValue(part, forKey: name) == nil { names.append(name) }
            row += Self.row
            left -= 1
        }
    }

    /// The header has the version 1, the size of the file (8 bytes), the number of files and the size of a row. A row for each file follows.
    init(ucp data: [UInt8]) throws {
        self.data = data
        let count = data.u32be(0x10)
        let tableEnd = Self.ucpHeader + count * Self.row
        if data.u32be(4) != 1 || data.i64be(8) != data.count || data.u32be(0x14) != Self.row || tableEnd > data.count { throw Self.damaged() }
        for i in 0..<count {
            let row = Self.ucpHeader + i * Self.row
            guard let part = Self.partAt(data, row), part.offset >= tableEnd else { throw Self.damaged() }
            let name = data.zeroTerminated(row, Self.name, encoding: .isoLatin1).uppercased()
            if files[name] == nil {
                files[name] = part
                names.append(name)
            }
        }
    }

    func read(_ name: String) -> [UInt8]? { files[name.uppercased()].map { data.part($0.offset, $0.size) } }

    func text(_ name: String) -> String? { files[name.uppercased()].map { data.text($0.offset, $0.size).trimMarks() } }

    /// Place and size behind the name in a row. Nil when they are not inside of the file.
    private static func partAt(_ data: [UInt8], _ row: Int) -> (offset: Int, size: Int)? {
        let offset = data.i64be(row + name)
        let size = data.i64be(row + name + 8)
        return offset >= 0 && offset <= data.count && size >= 0 && size <= data.count - offset ? (offset, size) : nil
    }

    private static func damaged() -> FormatException { FormatException(t("The trophy file is damaged.")) }
}
