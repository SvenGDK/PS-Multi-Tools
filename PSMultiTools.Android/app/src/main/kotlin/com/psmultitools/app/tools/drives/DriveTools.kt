package com.psmultitools.app.tools.drives

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.text.mark

/** Tools for drives at the USB port of this device. */
internal fun driveTools(): List<ToolInfo> = listOf(
    ToolInfo(
        "drive.writer",
        mark("USB drive writer"),
        mark("Writes an image to a USB drive and checks it. For exploit drives such as exfathax."),
        { AppIcons.HardDriveDownload },
        ToolGroup.Drives,
        listOf(ConsoleId.PS5, ConsoleId.PS4),
        "usb write image dd img iso exfathax burn stick otg",
        setOf(FileKind.RawImage, FileKind.Payload),
        ::DriveWriterTool,
    ),
)
