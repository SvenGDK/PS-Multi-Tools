package com.psmultitools.app.tools.ps3

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.text.mark

/** Tools for the PS3, for firmware files of all consoles and for memory cards of the PS2. */
internal fun ps3Tools(): List<ToolInfo> = listOf(
    ToolInfo(
        "ps3.webman",
        mark("webMAN MOD"),
        mark("Controls the PS3 with the commands and the web interface of webMAN MOD."),
        { AppIcons.Globe },
        ToolGroup.Connection,
        listOf(ConsoleId.PS3),
        "mount eject insert shutdown restart reboot refresh XML install package theme temperature fan browser record games",
        create = ::WebManTool,
    ),
    ToolInfo(
        "ps3.netsrv",
        mark("Share with the PS3"),
        mark("Plays backups from this device on the PS3 over the network."),
        { AppIcons.Server },
        ToolGroup.Connection,
        listOf(ConsoleId.PS3),
        "ps3netsrv server net0 network folder structure GAMES PS3ISO webMAN MOD virtual folders PS2ISO PSXISO PSPISO ROMS GAMEI PKG REDKEY BDISO DVDISO",
        create = ::NetServerTool,
    ),
    ToolInfo(
        "ps3.fix-tar",
        mark("TAR fixer"),
        mark("Writes the owner data that the PS3 updater expects into TAR archives."),
        { AppIcons.FileArchive },
        ToolGroup.System,
        listOf(ConsoleId.PS3),
        "fix_tar update_files firmware PUP",
        setOf(FileKind.Tar),
        ::FixTarTool,
    ),
    ToolInfo(
        "ps3.pup",
        mark("PS3 firmware unpacker"),
        mark("Unpacks a PS3UPDAT.PUP with all archives inside."),
        { AppIcons.ArchiveArrowDown },
        ToolGroup.System,
        listOf(ConsoleId.PS3),
        "PUP pupunpack update_files firmware",
        setOf(FileKind.Ps3Update),
    ) { FirmwareTool(it, Firmware.Ps3) },
    ToolInfo(
        "ps3.self",
        mark("SELF reader"),
        mark("Shows the header of signed PS3 programs."),
        { AppIcons.FileSearch },
        ToolGroup.System,
        listOf(ConsoleId.PS3),
        "readself SPRX EBOOT.BIN fself program information",
        setOf(FileKind.SignedElf),
        ::SelfTool,
    ),
    ToolInfo(
        "pup.extractor",
        mark("PUP unpacker"),
        mark("Splits a decrypted PS4 or PS5 update into its parts."),
        { AppIcons.FileOutput },
        ToolGroup.System,
        listOf(ConsoleId.PS4, ConsoleId.PS5),
        "pup update firmware unpack dec",
        setOf(FileKind.Ps4Update, FileKind.Ps5Update),
    ) { FirmwareTool(it, Firmware.Ps4AndPs5) },
    ToolInfo(
        "ps2.memorycard",
        mark("Memory cards"),
        mark("Opens, creates and formats images of PS2 memory cards and copies saved games to and from them."),
        { AppIcons.MemoryStick },
        ToolGroup.Drives,
        listOf(ConsoleId.PS2),
        "VMC PCSX2 vm2 save game mcd ps2 bin OPL Open PS2 Loader Speicherkarte",
        setOf(FileKind.MemoryCard),
        ::MemoryCardTool,
    ),
)
