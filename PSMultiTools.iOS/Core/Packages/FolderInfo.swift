import Foundation

/// A folder with a game of any console, or a single PARAM.SFO or param.json with the files next to it.
final class FolderInfo: PackageInfo, @unchecked Sendable {
    private static let mostJson = 4 << 20
    private static let wantedFolders: Set<String> = ["tropdir", "trophy", "trophy2", "changeinfo", "keymap_rp", "livearea"]

    private var stored: [String: StorageFile] = [:]

    /// - Parameter parent: The folder of a single file, or nil when it is not known.
    init(entry: StorageEntry, parent: StorageFolder? = nil) throws {
        super.init(name: entry.name, location: entry.location)
        let file = entry as? StorageFile
        let folder = entry as? StorageFolder
        var found: [(path: String, file: StorageFile)] = []
        if let root = try folder.map(Self.findDetails) ?? parent {
            found = try Self.collect(root)
        } else if let file {
            // Without its folder the file itself is all there is.
            found = [(file.name, file)]
        }
        stored = Dictionary(found.map { ($0.path, $0.file) }) { $1 }
        files = found.map { PackageFile(name: $0.path, size: $0.file.size) }
        func existing(_ name: String) -> StorageFile? { found.first { $0.file.name.equalsIgnoreCase(name) }?.file }

        if let param = file == nil ? existing("param.json") : file.flatMap({ FileNames.ending($0.name) == ".json" ? $0 : nil }) {
            let text = try param.readAll(maxSize: Self.mostJson).text().trimMarks()
            json = text
            console = .ps5
            let values = try Ps5ParamInfo.parse(text)
            titleId = values.titleId
            contentId = values.contentId
            kind = t(values.categoryText)
            region = t(Ps5ParamInfo.regionOf(values.contentId))
            title = oneLine(values.title)
            format = file != nil ? "param.json" : t("Folder")
            describe(nil)
            Ps5Details.add(values) { self.add($0, $1) }
        } else {
            let sfo = try (file ?? existing("PARAM.SFO")).map { try SfoFile.load($0) }
            console = sfo?.console
            format = file != nil ? "PARAM.SFO" : t("Folder")
            describe(sfo)
            describeValues()
        }
        add(t("Folder"), (folder ?? parent)?.location)
    }

    override var canSaveFiles: Bool { false }

    override func openFile(_ file: PackageFile) throws -> RandomSource {
        guard let found = stored[file.name] else { throw Self.missing(file) }
        return try found.open()
    }

    /// The part of a game that holds PARAM.SFO, pictures and music.
    private static func findDetails(_ folder: StorageFolder) throws -> StorageFolder {
        for name in ["PS3_GAME", "PSP_GAME", "sce_sys"] {
            if let found = try folder.find(name) as? StorageFolder { return found }
        }
        return folder
    }

    /// Files next to the parameters and in the folders with trophies, changes and pictures. The game itself is not searched.
    private static func collect(_ root: StorageFolder) throws -> [(path: String, file: StorageFile)] {
        let entries = try root.list().sortedBy { $0.name.lowercased() }
        var found = entries.compactMap { $0 as? StorageFile }.map { (path: $0.name, file: $0) }
        for case let folder as StorageFolder in entries where wantedFolders.contains(folder.name.lowercased()) {
            for (path, entry) in try folder.walk(prefix: folder.name + "/") { if let file = entry as? StorageFile { found.append((path, file)) } }
        }
        return found
    }
}

/// Rows with values of a PS5 param.json.
enum Ps5Details {
    private static let licenses: [String: String] = [
        "standard": mark("license", "Standard"),
        "free": mark("license", "Free"),
        "upgradable": mark("Upgradable"),
        "demo": mark("Demo"),
        "freemium": mark("Freemium"),
    ]

    private static let languages: [String: String] = [
        "ar-AE": mark("Arabic"), "cs-CZ": mark("Czech"), "da-DK": mark("Danish"), "de-DE": mark("German"), "el-GR": mark("Greek"),
        "en-GB": mark("English (UK)"), "en-US": mark("English (US)"), "es-419": mark("Spanish (Latin America)"), "es-ES": mark("Spanish (Spain)"),
        "fi-FI": mark("Finnish"), "fr-CA": mark("French (Canada)"), "fr-FR": mark("French (France)"), "hu-HU": mark("Hungarian"),
        "id-ID": mark("Indonesian"), "it-IT": mark("Italian"), "ja-JP": mark("Japanese"), "ko-KR": mark("Korean"), "nl-NL": mark("Dutch"),
        "no-NO": mark("Norwegian"), "pl-PL": mark("Polish"), "pt-BR": mark("Portuguese (Brazil)"), "pt-PT": mark("Portuguese (Portugal)"),
        "ro-RO": mark("Romanian"), "ru-RU": mark("Russian"), "sv-SE": mark("Swedish"), "th-TH": mark("Thai"), "tr-TR": mark("Turkish"),
        "vi-VN": mark("Vietnamese"), "zh-Hans": mark("Chinese (simplified)"), "zh-Hant": mark("Chinese (traditional)"),
    ]

    static func add(_ param: Ps5ParamInfo, _ add: (String, String?) -> Void) {
        add(t("Version"), param.contentVersion)
        add(t("Master version"), param.masterVersion)
        add(t("Required firmware"), short(param.requiredFirmware).nilIfEmpty ?? t("Any"))
        add(t("SDK version"), short(Ps5ParamInfo.firmwareText(param.sdkVersion)))
        add(t("License"), licenses[param.drmType].map { t($0) } ?? param.drmType)
        add(t("Concept ID"), param.conceptId)
        if let tools = param.root.obj("pubtools") {
            add(t("Build date"), tools.text("creationDate"))
            add(t("Tool version"), tools.text("toolVersion"))
        }
        let names = (param.root.obj("localizedParameters") ?? [:]).filter { $0.value.object != nil }.map { languageName($0.name) }
        add(t("Languages"), Texts.listOf(names.sorted(by: Texts.isBefore)))
    }

    /// "06.50" becomes "6.50", as for the other consoles.
    private static func short(_ version: String) -> String {
        version.count > 1 && version.hasPrefix("0") && !version.hasPrefix("0.") ? String(version.dropFirst()) : version
    }

    private static func languageName(_ code: String) -> String {
        languages[code].map { t($0) } ?? Texts.current.locale.localizedString(forIdentifier: code)?.nilIfEmpty ?? code
    }
}
