import Foundation

/// The copy of a file that the user has chosen.
struct ShortcutFile: Codable, Hashable {
    /// Its name in the folder of the app.
    let copy: String
    /// The name that the user knows.
    let name: String
}

/// Everything that the page asks for a shortcut.
struct ShortcutForm: Codable, Hashable {
    /// What a shortcut opens.
    enum Kind: String, Codable, CaseIterable {
        case web, homebrew, system, other

        var label: String {
            switch self {
            case .web: t("Web page")
            case .homebrew: t("Homebrew app (websrv)")
            case .system: t("System page")
            case .other: t("Other address")
            }
        }
    }

    /// Pages of the PS5 that have an address.
    enum SystemPage: String, Codable, CaseIterable {
        case debugSettings, packageInstaller, storage, downloads

        var label: String {
            switch self {
            case .debugSettings: t("Debug settings")
            case .packageInstaller: t("Package installer")
            case .storage: t(mark("page of the PS5 settings", "Storage"))
            case .downloads: t("Downloads")
            }
        }

        var link: String {
            switch self {
            case .debugSettings: "pssettings:play?function=debug_settings"
            case .packageInstaller: "pssettings:play?mode=settings&function=pkginstaller"
            case .storage: "pssettings:play?mode=settings&function=storage&storage=internal&userid="
            case .downloads: "psdlmgmt:show?tab"
            }
        }
    }

    /// The inputs that can be wrong, in their order on the page.
    enum Field: CaseIterable {
        case title, web, program, other, contentId, version, firmware

        /// True for the fields in the card with the details.
        var isDetail: Bool { self == .contentId || self == .version || self == .firmware }
    }

    private static let webAddress = Pattern("https?://[^\\s/?#]+\\S*", ignoreCase: true)

    var contentId: String
    var title = ""
    var isMedia = false
    var kind = Kind.web
    var web = ""
    var program = ""
    var arguments = ""
    var page = SystemPage.debugSettings
    var other = ""
    var icon: ShortcutFile?
    var background: ShortcutFile?
    var music: ShortcutFile?
    var version = "01.000.000"
    var firmware = ""
    var usesHttpCache = false
    var isTwinTurbo = false

    init(contentId: String) { self.contentId = contentId }

    /// Values that another version of the app does not know get their usual content.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ usual: T) -> T { (try? box.decodeIfPresent(T.self, forKey: key)) ?? usual }
        contentId = try box.decode(String.self, forKey: .contentId)
        title = read(.title, "")
        isMedia = read(.isMedia, false)
        kind = read(.kind, .web)
        web = read(.web, "")
        program = read(.program, "")
        arguments = read(.arguments, "")
        page = read(.page, .debugSettings)
        other = read(.other, "")
        icon = read(.icon, nil)
        background = read(.background, nil)
        music = read(.music, nil)
        version = read(.version, "01.000.000")
        firmware = read(.firmware, "")
        usesHttpCache = read(.usesHttpCache, false)
        isTwinTurbo = read(.isTwinTurbo, false)
    }

    /// The address that the console opens.
    var link: String {
        switch kind {
        case .web: web
        case .homebrew: Ps5Shortcut.homebrewLink(program, arguments)
        case .system: page.link
        case .other: other
        }
    }

    /// What the shortcut opens, for the user.
    var target: String {
        switch kind {
        case .web: web
        case .homebrew: program
        case .system: page.label
        case .other: other
        }
    }

    /// The title for lists and the preview.
    var shownTitle: String { title.trim().nilIfEmpty ?? t("No title") }

    var files: [ShortcutFile] { [icon, background, music].compactMap { $0 } }

    /// The inputs as the package needs them. The fields themselves keep every letter as it is.
    var cleaned: ShortcutForm {
        var form = self
        form.contentId = contentId.filter { !$0.isWhitespace }.uppercased()
        form.title = title.trim()
        form.web = web.trim()
        form.program = program.trim()
        form.arguments = arguments.trim()
        form.other = other.trim()
        form.version = version.trim()
        form.firmware = firmware.trim()
        return form
    }

    /// What is wrong with the inputs.
    func findErrors() -> [Field: String] {
        let form = cleaned
        var errors: [Field: String] = [:]
        if form.title.isEmpty { errors[.title] = t("Enter a title.") }
        switch form.kind {
        case .web: if !Self.webAddress.matches(form.web) { errors[.web] = t("Enter an address that starts with http:// or https://.") }
        case .homebrew:
            let isPath = form.program.count > 1 && form.program.hasPrefix("/") && !form.program.hasSuffix("/")
            if !isPath { errors[.program] = t("Enter the full path on the console, for example /data/homebrew/App/app.elf.") }
        case .system: break
        case .other: errors[.other] = Ps5Shortcut.checkLink(form.other)
        }
        errors[.contentId] = Ps5Shortcut.checkContentId(form.contentId)
        errors[.version] = Ps5Shortcut.checkVersion(form.version)
        if Ps5Shortcut.parseFirmware(form.firmware) == nil { errors[.firmware] = t("Enter a firmware version such as 04.50.") }
        return errors
    }
}

/// All that the app remembers of the page.
struct ShortcutList: Codable, Equatable {
    /// The current inputs, nil before the first ones.
    var form: ShortcutForm?
    /// The shortcuts that the user has built or saved, with the newest first. Each one has its own content ID.
    var projects: [ShortcutForm] = []
}
