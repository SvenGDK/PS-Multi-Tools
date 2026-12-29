package com.psmultitools.app.tools.connection

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.text.mark

/** The tools that exchange files, payloads and logs with a console in the home network. */
internal fun connectionTools(): List<ToolInfo> = listOf(
    ToolInfo(
        "ftp.browser",
        mark("FTP browser"),
        mark("Copies, renames and deletes files on a console over FTP."),
        { AppIcons.FolderSync },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5, ConsoleId.PS4, ConsoleId.PS3),
        "file manager upload download explorer webMAN GoldHEN etaHEN ftpsrv",
        create = ::FtpTool,
    ),
    ToolInfo(
        "payload.sender",
        mark("Payload sender"),
        mark("Sends payloads to a PS4 or PS5, one or several in a row, and PS2 games to the mast1c0re loader."),
        { AppIcons.Send },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5, ConsoleId.PS4),
        "elf bin jar js lua dispatcher loader goldhen etahen mast1c0re inject",
        setOf(FileKind.Elf, FileKind.Payload, FileKind.JavaScript, FileKind.Ps2Iso),
        ::PayloadTool,
    ),
    ToolInfo(
        KernelLogTool.ID,
        mark("Kernel log"),
        mark("Shows the kernel log of the PS5 live, with colored words and filters."),
        { AppIcons.ScrollText },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5),
        "klog klogsrv debug",
        create = ::KernelLogTool,
    ),
    ToolInfo(
        "ps5.ftp-dump",
        mark("FTP dump"),
        mark("Copies the running game, a disc, any folder or the system libraries from the PS5 to this device."),
        { AppIcons.HardDriveDownload },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5),
        "grabber dumper backup metadata trophies self libraries sprx",
        create = ::FtpDumpTool,
    ),
    ToolInfo(
        "ps5.status",
        mark("Console info and quick actions"),
        mark("Reads model, versions, temperatures and disc data, turns kstuff off and on, and clears the error history."),
        { AppIcons.Gauge },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5),
        "authid serial temperature shsrv telnet disc info kstuff toggle spoof firmware error history websrv",
        create = ::StatusTool,
    ),
    ToolInfo(
        "ps5.ports",
        mark("Port check"),
        mark("Shows which services of the PS5 answer."),
        { AppIcons.Network },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5),
        "port checker open closed elf ftp klog",
        create = ::PortsTool,
    ),
)
