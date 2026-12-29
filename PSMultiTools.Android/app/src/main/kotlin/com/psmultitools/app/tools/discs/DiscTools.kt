package com.psmultitools.app.tools.discs

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.text.mark

/** Tools for disc images and for the archives and cheats of the PS2. */
internal fun discTools(): List<ToolInfo> = listOf(
    ToolInfo(
        "disc.convert",
        mark("BIN/CUE converter"),
        mark("Turns CD images into ISO and WAV files, merges or splits their tracks and creates TOC files for the PS4."),
        { AppIcons.Disc3 },
        ToolGroup.DiscImages,
        listOf(ConsoleId.PS1, ConsoleId.PS2),
        "bchunk binmerge cue2toc merge split tracks ISO WAV CDR TOC",
        setOf(FileKind.Cue, FileKind.RawImage),
        ::DiscConvertTool,
    ),
    ToolInfo(
        "ps1.pops",
        mark("POPS converter"),
        mark("Converts PS1 disc images to VCD files for POPS on the PS2 and PSX, and back to BIN/CUE."),
        { AppIcons.Disc2 },
        ToolGroup.DiscImages,
        listOf(ConsoleId.PS1, ConsoleId.PS2, ConsoleId.PSX),
        "cue2pops pops2cue POPStarter VCD IMAGE0 PSX",
        setOf(FileKind.Cue, FileKind.RawImage, FileKind.PopsImage),
        ::PopsTool,
    ),
    ToolInfo(
        "disc.cso",
        mark("CSO converter"),
        mark("Compresses PSP disc images to CSO or ZSO and unpacks them back to ISO."),
        { AppIcons.Combine },
        ToolGroup.DiscImages,
        listOf(ConsoleId.PSP),
        "cso zso dax ciso compress maxcso mciso",
        setOf(FileKind.PspIso, FileKind.CompressedIso, FileKind.OtherIso),
        ::CsoTool,
    ),
    ToolInfo(
        "ps2.esr",
        mark("ESR patcher"),
        mark("Prepares PS2 DVD images so that a burned disc starts with ESR, and removes the patch again."),
        { AppIcons.Disc },
        ToolGroup.DiscImages,
        listOf(ConsoleId.PS2),
        "esrpatch esrunpatch DVD video burn",
        setOf(FileKind.Ps2Iso),
        ::EsrTool,
    ),
    ToolInfo(
        "ps3.iso",
        mark("PS3 ISO tools"),
        mark("Creates, extracts, patches, splits, joins and decrypts PS3 disc images."),
        { AppIcons.Disc3 },
        ToolGroup.DiscImages,
        listOf(ConsoleId.PS3),
        "makeps3iso extractps3iso patchps3iso splitps3iso ps3dec dkey redump key FAT32 66600 firmware",
        setOf(FileKind.Ps3Iso, FileKind.Ps3Folder),
        ::Ps3IsoTool,
    ),
    ToolInfo(
        "ps2.pak",
        mark("PAK archives"),
        mark("Shows, extracts and creates the PAK archives of PS2 utility discs and PSX update discs."),
        { AppIcons.Archive },
        ToolGroup.Packages,
        listOf(ConsoleId.PS2, ConsoleId.PSX),
        "PAKerUtility FILES.PAK manifest",
        setOf(FileKind.PakArchive),
        ::PakTool,
    ),
    ToolInfo(
        "ps2.star",
        mark("STAR packages"),
        mark("Shows, extracts and creates packages of the PSX package manager."),
        { AppIcons.Star },
        ToolGroup.Packages,
        listOf(ConsoleId.PS2, ConsoleId.PSX),
        "stargazer PackmanJr PSX DESR",
        setOf(FileKind.StarArchive),
        ::StarTool,
    ),
    ToolInfo(
        "ps2.pnach",
        mark("Cheat converter"),
        mark("Converts PNACH cheats of PCSX2 to RAW codes for Open PS2 Loader, and back."),
        { AppIcons.WandSparkles },
        ToolGroup.Editors,
        listOf(ConsoleId.PS2),
        "PNACH CHT RAW codes OPL PCSX2 PS2_pnach_converter",
        setOf(FileKind.Pnach, FileKind.RawCheats),
        ::PnachTool,
    ),
)
