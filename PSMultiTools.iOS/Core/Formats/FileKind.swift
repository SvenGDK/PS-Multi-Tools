import Foundation

/// What a chosen file is. Used to offer the matching tools.
enum FileKind: String, CaseIterable, Sendable {
    case unknown
    case ps3Folder
    case pspFolder
    case ps4Folder
    case ps5Folder
    case vitaFolder
    case otherFolder
    case ps3Package
    case pspPackage
    case vitaPackage
    case ps4Package
    case ps5Package
    case paramSfo
    case paramJson
    case manifestJson
    case pkgProject4
    case pkgProject5
    case cue
    case rawImage
    case popsImage
    case ps1Iso
    case ps2Iso
    case ps3Iso
    case pspIso
    case otherIso
    case compressedIso
    case pbp
    case elf
    case signedElf
    case payload
    case javaScript
    case pspResource
    case resource
    case ps3Update
    case ps4Update
    case ps5Update
    case ps5DiscBackup
    case bpsPatch
    case ipsPatch
    case atrac3
    case atrac9
    case wave
    case pakArchive
    case starArchive
    case pnach
    case rawCheats
    case memoryCard
    case tar
    case archive

    var isFolder: Bool {
        switch self {
        case .ps3Folder, .pspFolder, .ps4Folder, .ps5Folder, .vitaFolder, .otherFolder: true
        default: false
        }
    }

    /// Readable name of a kind for messages.
    var label: String {
        switch self {
        case .ps3Folder: t("PS3 game folder")
        case .pspFolder: t("PSP game folder")
        case .ps4Folder: t("PS4 app folder")
        case .ps5Folder: t("PS5 app folder")
        case .vitaFolder: t("PS Vita app folder")
        case .otherFolder: t("Folder")
        case .ps3Package: t("PS3 package")
        case .pspPackage: t("PSP package")
        case .vitaPackage: t("PS Vita package")
        case .ps4Package: t("PS4 package")
        case .ps5Package: t("PS5 package")
        case .paramSfo: "PARAM.SFO"
        case .paramJson: "param.json"
        case .manifestJson: "manifest.json"
        case .pkgProject4: t("PS4 package project")
        case .pkgProject5: t("PS5 package project")
        case .cue: t("CUE sheet")
        case .rawImage: t("Raw CD image")
        case .popsImage: t("POPS image (VCD)")
        case .ps1Iso: t("PS1 disc image")
        case .ps2Iso: t("PS2 disc image")
        case .ps3Iso: t("PS3 disc image")
        case .pspIso: t("PSP disc image")
        case .otherIso: t("Disc image")
        case .compressedIso: t("Compressed disc image")
        case .pbp: t("PBP package")
        case .elf: t("ELF program")
        case .signedElf: t("Signed program")
        case .payload: t("Payload")
        case .javaScript: t("JavaScript payload")
        case .pspResource: t("PSP or PS3 resource file (RCO)")
        case .resource: t("PS Vita, PS4 or PS5 resource file (RCO)")
        case .ps3Update: t("PS3 firmware")
        case .ps4Update: t("PS4 firmware")
        case .ps5Update: t("PS5 firmware")
        case .ps5DiscBackup: t("PS5 disc backup")
        case .bpsPatch: t("BPS patch")
        case .ipsPatch: t("IPS patch")
        case .atrac3: t("ATRAC3 sound")
        case .atrac9: t("ATRAC9 sound")
        case .wave: t("WAV sound")
        case .pakArchive: t("PAK archive")
        case .starArchive: t("STAR package")
        case .pnach: t("PNACH cheats")
        case .rawCheats: t("Cheat codes")
        case .memoryCard: t("PS2 memory card")
        case .tar: t("TAR archive")
        case .archive: t("Archive")
        case .unknown: t("Unknown file")
        }
    }
}
