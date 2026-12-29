package com.psmultitools.app.tools.media

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.text.mark

internal fun mediaTools(): List<ToolInfo> = listOf(
    ToolInfo(
        "sound.at9",
        mark("AT9 sounds"),
        mark("Plays AT9 and WAV sounds and saves AT9 sounds as WAV."),
        { AppIcons.FileMusic },
        ToolGroup.Sound,
        listOf(ConsoleId.PS5, ConsoleId.PS4),
        "atrac9 snd0.at9 wav music home screen player converter",
        setOf(FileKind.Atrac9, FileKind.Wave),
        ::SoundTool,
    ),
    ToolInfo(
        "ps5.assets",
        mark("Game assets"),
        mark("Shows the videos, sounds, pictures and fonts of a game folder."),
        { AppIcons.Images },
        ToolGroup.Files,
        listOf(ConsoleId.PS5),
        "browser preview dds mp4 webm ogg ttf",
        setOf(FileKind.Ps5Folder, FileKind.Ps4Folder),
        ::AssetsTool,
    ),
    ToolInfo(
        "rco.extractor",
        mark("Resource files (RCO)"),
        mark("Shows and extracts pictures, sounds and texts of PS Vita, PS4 and PS5 system apps."),
        { AppIcons.Images },
        ToolGroup.System,
        listOf(ConsoleId.PS5, ConsoleId.PS4, ConsoleId.Vita),
        "rco extractor cxml dds vag resource container dump",
        setOf(FileKind.Resource),
        ::ResourceTool,
    ),
    ToolInfo(
        "ps5.self",
        mark("SELF decrypter"),
        mark("Sends a decrypter or dumper payload to the PS5 and shows its output."),
        { AppIcons.LockOpen },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5),
        "self dumper decrypt payload elf",
        create = ::SelfDecrypterTool,
    ),
    ToolInfo(
        "ps5.bps",
        mark("Library patcher"),
        mark("Applies and creates BPS patches for decrypted PRX libraries and patches libc for firmware 6.xx."),
        { AppIcons.Puzzle },
        ToolGroup.System,
        listOf(ConsoleId.PS5),
        "bps prx sprx rom patcher libc",
        setOf(FileKind.BpsPatch),
        ::LibraryPatchTool,
    ),
    ToolInfo(
        "ps5.backporter",
        mark("Backport"),
        mark("Lowers the SDK version of decrypted games, so they start on older firmware."),
        { AppIcons.ClockFading },
        ToolGroup.System,
        listOf(ConsoleId.PS5),
        "backporter sdk downgrade fakelib",
        setOf(FileKind.Ps5Folder),
        ::BackportTool,
    ),
)
