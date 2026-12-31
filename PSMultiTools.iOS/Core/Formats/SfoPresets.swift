import Foundation

/// A new PARAM.SFO with typical values.
final class SfoPreset: CustomStringConvertible, Sendable {
    let console: ConsoleId
    private let text: String
    private let build: @Sendable (SfoFile) throws -> Void

    fileprivate init(_ text: String, _ console: ConsoleId, _ build: @escaping @Sendable (SfoFile) throws -> Void) {
        self.text = text
        self.console = console
        self.build = build
    }

    var name: String { t(text) }

    func create() -> SfoFile {
        let file = SfoFile()
        do {
            try build(file)
        } catch {
            // The values are fixed and fit into their fields.
            preconditionFailure("The preset \(text) is wrong: \(error)")
        }
        return file
    }

    var description: String { text }
}

/// Starting points for new files.
enum SfoPresets {
    static let all: [SfoPreset] = [
        SfoPreset(mark("PS4 game or app"), .ps4) { try ps4App($0, "gd") },
        SfoPreset(mark("PS4 update"), .ps4) { try ps4App($0, "gp") },
        SfoPreset(mark("PS4 add-on"), .ps4) { try ps4AddOn($0) },
        SfoPreset(mark("PS3 HDD game"), .ps3) { try ps3Game($0, "HG") },
        SfoPreset(mark("PS3 disc game"), .ps3) { try ps3Game($0, "DG") },
        SfoPreset(mark("PS3 game data"), .ps3) { try ps3Base($0, "GD") },
        SfoPreset(mark("PSP homebrew"), .psp) { try pspGame($0, "MG", "UCJS10041") },
        SfoPreset(mark("PSP UMD game"), .psp) { try pspDisc($0) },
        SfoPreset(mark("PS Vita app"), .vita) { try vitaApp($0) },
    ]

    private static func ps4App(_ file: SfoFile, _ category: String) throws {
        let isGame = category == "gd"
        try ps4Base(file, category)
        try file.set("APP_TYPE", isGame ? 1 : 0)
        try file.set("APP_VER", isGame ? "01.00" : "01.01")
        try file.set("ATTRIBUTE", 0)
        try file.set("DOWNLOAD_DATA_SIZE", 0)
        try file.set("PARENTAL_LEVEL", 1)
        try file.set("REMOTE_PLAY_KEY_ASSIGN", 1)
        for i in 1...7 { try file.set("SERVICE_ID_ADDCONT_ADD_\(i)", "", maxLength: 20) }
        try file.set("SYSTEM_VER", 0)
    }

    private static func ps4AddOn(_ file: SfoFile) throws {
        try ps4Base(file, "ac")
        try file.set("ATTRIBUTE", 0)
    }

    private static func ps4Base(_ file: SfoFile, _ category: String) throws {
        try file.set("CATEGORY", category)
        try file.set("CONTENT_ID", "EP0000-CUSA00000_00-0000000000000000")
        try file.set("FORMAT", "obs")
        try file.set("TITLE", t("New title"))
        try file.set("TITLE_ID", "CUSA00000", maxLength: 12)
        try file.set("VERSION", "01.00")
    }

    private static func ps3Game(_ file: SfoFile, _ category: String) throws {
        try ps3Base(file, category)
        try file.set("APP_VER", "01.00")
        try file.set("ATTRIBUTE", 0)
        try file.set("BOOTABLE", 1)
        try file.set("PS3_SYSTEM_VER", "01.8000")
        try file.set("RESOLUTION", 0x3F)
        try file.set("SOUND_FORMAT", 0x117)
    }

    private static func ps3Base(_ file: SfoFile, _ category: String) throws {
        try file.set("CATEGORY", category)
        try file.set("PARENTAL_LEVEL", 0)
        try file.set("TITLE", t("New title"))
        try file.set("TITLE_ID", category == "DG" ? "BLES00000" : "NPEB00000")
        try file.set("VERSION", "01.00")
    }

    private static func pspGame(_ file: SfoFile, _ category: String, _ id: String) throws {
        try file.set("BOOTABLE", 1)
        try file.set("CATEGORY", category)
        try file.set("DISC_ID", id)
        try file.set("DISC_VERSION", "1.00")
        try file.set("PARENTAL_LEVEL", 1)
        try file.set("PSP_SYSTEM_VER", "1.00")
        try file.set("REGION", 0x8000)
        try file.set("TITLE", t("New title"))
    }

    private static func pspDisc(_ file: SfoFile) throws {
        try pspGame(file, "UG", "ULES00000")
        try file.set("DISC_NUMBER", 1)
        try file.set("DISC_TOTAL", 1)
    }

    /// The values that vita-mksfoex of the VitaSDK writes.
    private static func vitaApp(_ file: SfoFile) throws {
        try file.set("APP_VER", "01.00")
        try file.set("ATTRIBUTE", 0x8000)
        try file.set("ATTRIBUTE2", 0xC)
        try file.set("ATTRIBUTE_MINOR", 0x10)
        try file.set("CATEGORY", "gd")
        try file.set("CONTENT_ID", "", maxLength: 48)
        try file.set("GC_RO_SIZE", 0)
        try file.set("GC_RW_SIZE", 0)
        try file.set("PARENTAL_LEVEL", 0)
        try file.set("PSP2_DISP_VER", "00.000")
        try file.set("PSP2_SYSTEM_VER", 0)
        try file.set("REGION_DENY", 0)
        try file.set("SAVEDATA_MAX_SIZE", 0x100000)
        try file.set("STITLE", t("New title"))
        try file.set("TITLE", t("New title"))
        try file.set("TITLE_ID", "ABCD00000", maxLength: 12)
        try file.set("VERSION", "01.00")
    }
}
