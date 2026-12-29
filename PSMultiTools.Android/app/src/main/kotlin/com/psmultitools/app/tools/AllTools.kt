package com.psmultitools.app.tools

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.builder.builderTools
import com.psmultitools.app.tools.connection.CapturesTool
import com.psmultitools.app.tools.connection.FinderTool
import com.psmultitools.app.tools.connection.SenderTool
import com.psmultitools.app.tools.connection.connectionTools
import com.psmultitools.app.tools.consoles.ps5ConsoleTools
import com.psmultitools.app.tools.discs.discTools
import com.psmultitools.app.tools.drives.driveTools
import com.psmultitools.app.tools.editors.editorTools
import com.psmultitools.app.tools.library.libraryTools
import com.psmultitools.app.tools.media.mediaTools
import com.psmultitools.app.tools.packages.packageTools
import com.psmultitools.app.tools.programs.programTools
import com.psmultitools.app.tools.ps3.ps3Tools
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.text.mark

/** Every tool of the app, in the order of the lists. IDs, names and descriptions are the ones of the desktop program where it has the same tool. */
fun allTools(): List<ToolInfo> = senderTools() + connectionTools() + packageTools() + builderTools() + editorTools() + discTools() + libraryTools() + programTools() + driveTools() + ps5ConsoleTools() + ps3Tools() + mediaTools()

private val networkConsoles = listOf(ConsoleId.PS5, ConsoleId.PS4, ConsoleId.PS3)

private fun senderTools() = listOf(
    ToolInfo(
        "ps5.pkg-sender",
        mark("PKG sender"),
        mark("Installs packages on a PS4 or PS5 over the network, one or several in a row. Web addresses work, too."),
        { AppIcons.PackagePlus },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5, ConsoleId.PS4),
        "remote direct package installer rpi dpi etahen goldhen install web server url fpkg",
        setOf(FileKind.Ps4Package, FileKind.Ps5Package),
        ::SenderTool,
    ),
    ToolInfo(
        "net.find-consoles",
        mark("Find consoles"),
        mark("Searches your network for a PS3, PS4 or PS5 and saves the address for all tools."),
        { AppIcons.SatelliteDish },
        ToolGroup.Connection,
        networkConsoles,
        "scan search ip address discovery network",
        create = ::FinderTool,
    ),
    ToolInfo(
        "net.captures",
        mark("Screenshots and videos"),
        mark("Copies the screenshots and videos of a PS4 or PS5 to this device."),
        { AppIcons.Images },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5, ConsoleId.PS4),
        "capture gallery media share pictures photos clips recordings hdr jxr webm mp4 jpg",
        create = ::CapturesTool,
    ),
)
