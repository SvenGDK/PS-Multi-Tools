package com.psmultitools.core.formats

import com.psmultitools.core.text.t

/** What a chosen file is. Used to offer the matching tools. */
enum class FileKind {
    Unknown,
    Ps3Folder,
    PspFolder,
    Ps4Folder,
    Ps5Folder,
    VitaFolder,
    OtherFolder,
    Ps3Package,
    PspPackage,
    VitaPackage,
    Ps4Package,
    Ps5Package,
    ParamSfo,
    ParamJson,
    ManifestJson,
    PkgProject4,
    PkgProject5,
    Cue,
    RawImage,
    PopsImage,
    Ps1Iso,
    Ps2Iso,
    Ps3Iso,
    PspIso,
    OtherIso,
    CompressedIso,
    Pbp,
    Elf,
    SignedElf,
    Payload,
    JavaScript,
    PspResource,
    Resource,
    Ps3Update,
    Ps4Update,
    Ps5Update,
    Ps5DiscBackup,
    BpsPatch,
    IpsPatch,
    Atrac3,
    Atrac9,
    Wave,
    PakArchive,
    StarArchive,
    Pnach,
    RawCheats,
    MemoryCard,
    Tar,
    Archive,
    ;

    val isFolder: Boolean get() = name.endsWith("Folder")

    /** Readable name of a kind for messages. */
    val label: String
        get() = when (this) {
            Ps3Folder -> t("PS3 game folder")
            PspFolder -> t("PSP game folder")
            Ps4Folder -> t("PS4 app folder")
            Ps5Folder -> t("PS5 app folder")
            VitaFolder -> t("PS Vita app folder")
            OtherFolder -> t("Folder")
            Ps3Package -> t("PS3 package")
            PspPackage -> t("PSP package")
            VitaPackage -> t("PS Vita package")
            Ps4Package -> t("PS4 package")
            Ps5Package -> t("PS5 package")
            ParamSfo -> "PARAM.SFO"
            ParamJson -> "param.json"
            ManifestJson -> "manifest.json"
            PkgProject4 -> t("PS4 package project")
            PkgProject5 -> t("PS5 package project")
            Cue -> t("CUE sheet")
            RawImage -> t("Raw CD image")
            PopsImage -> t("POPS image (VCD)")
            Ps1Iso -> t("PS1 disc image")
            Ps2Iso -> t("PS2 disc image")
            Ps3Iso -> t("PS3 disc image")
            PspIso -> t("PSP disc image")
            OtherIso -> t("Disc image")
            CompressedIso -> t("Compressed disc image")
            Pbp -> t("PBP package")
            Elf -> t("ELF program")
            SignedElf -> t("Signed program")
            Payload -> t("Payload")
            JavaScript -> t("JavaScript payload")
            PspResource -> t("PSP or PS3 resource file (RCO)")
            Resource -> t("PS Vita, PS4 or PS5 resource file (RCO)")
            Ps3Update -> t("PS3 firmware")
            Ps4Update -> t("PS4 firmware")
            Ps5Update -> t("PS5 firmware")
            Ps5DiscBackup -> t("PS5 disc backup")
            BpsPatch -> t("BPS patch")
            IpsPatch -> t("IPS patch")
            Atrac3 -> t("ATRAC3 sound")
            Atrac9 -> t("ATRAC9 sound")
            Wave -> t("WAV sound")
            PakArchive -> t("PAK archive")
            StarArchive -> t("STAR package")
            Pnach -> t("PNACH cheats")
            RawCheats -> t("Cheat codes")
            MemoryCard -> t("PS2 memory card")
            Tar -> t("TAR archive")
            Archive -> t("Archive")
            else -> t("Unknown file")
        }
}
