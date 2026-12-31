/// Tools for disc images and for the archives and cheats of the PS2.
@MainActor
func discTools() -> [ToolInfo] {
    [
        ToolInfo(
            "disc.convert", mark("BIN/CUE converter"), mark("Turns CD images into ISO and WAV files, merges or splits their tracks and creates TOC files for the PS4."),
            .disc3, .discImages, [.ps1, .ps2], keywords: "bchunk binmerge cue2toc merge split tracks ISO WAV CDR TOC", accepts: [.cue, .rawImage]
        ) { DiscConvertTool($0) },
        ToolInfo(
            "ps1.pops", mark("POPS converter"), mark("Converts PS1 disc images to VCD files for POPS on the PS2 and PSX, and back to BIN/CUE."),
            .disc2, .discImages, [.ps1, .ps2, .psx], keywords: "cue2pops pops2cue POPStarter VCD IMAGE0 PSX", accepts: [.cue, .rawImage, .popsImage]
        ) { PopsTool($0) },
        ToolInfo(
            "disc.cso", mark("CSO converter"), mark("Compresses PSP disc images to CSO or ZSO and unpacks them back to ISO."),
            .combine, .discImages, [.psp], keywords: "cso zso dax ciso compress maxcso mciso", accepts: [.pspIso, .compressedIso, .otherIso]
        ) { CsoTool($0) },
        ToolInfo(
            "ps2.esr", mark("ESR patcher"), mark("Prepares PS2 DVD images so that a burned disc starts with ESR, and removes the patch again."),
            .disc, .discImages, [.ps2], keywords: "esrpatch esrunpatch DVD video burn", accepts: [.ps2Iso]
        ) { EsrTool($0) },
        ToolInfo(
            "ps3.iso", mark("PS3 ISO tools"), mark("Creates, extracts, patches, splits, joins and decrypts PS3 disc images."),
            .disc3, .discImages, [.ps3], keywords: "makeps3iso extractps3iso patchps3iso splitps3iso ps3dec dkey redump key FAT32 66600 firmware", accepts: [.ps3Iso, .ps3Folder]
        ) { Ps3IsoTool($0) },
        ToolInfo(
            "ps2.pak", mark("PAK archives"), mark("Shows, extracts and creates the PAK archives of PS2 utility discs and PSX update discs."),
            .archive, .packages, [.ps2, .psx], keywords: "PAKerUtility FILES.PAK manifest", accepts: [.pakArchive]
        ) { PakTool($0) },
        ToolInfo(
            "ps2.star", mark("STAR packages"), mark("Shows, extracts and creates packages of the PSX package manager."),
            .star, .packages, [.ps2, .psx], keywords: "stargazer PackmanJr PSX DESR", accepts: [.starArchive]
        ) { StarTool($0) },
        ToolInfo(
            "ps2.pnach", mark("Cheat converter"), mark("Converts PNACH cheats of PCSX2 to RAW codes for Open PS2 Loader, and back."),
            .wandSparkles, .editors, [.ps2], keywords: "PNACH CHT RAW codes OPL PCSX2 PS2_pnach_converter", accepts: [.pnach, .rawCheats]
        ) { PnachTool($0) },
    ]
}
