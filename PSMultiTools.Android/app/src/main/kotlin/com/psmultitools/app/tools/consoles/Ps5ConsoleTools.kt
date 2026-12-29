package com.psmultitools.app.tools.consoles

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.text.mark

private val ps5 = listOf(ConsoleId.PS5)

/** The tools that manage homebrew, databases and settings of a PS5, and the search for game updates. */
internal fun ps5ConsoleTools(): List<ToolInfo> = listOf(
    ToolInfo(
        "ps5.websrv",
        mark("Homebrew manager"),
        mark("Installs and edits the homebrew of the websrv payload."),
        { AppIcons.Gamepad2 },
        ToolGroup.Connection,
        ps5,
        "webman websrv homebrew roms emulator retroarch start page file browser",
        create = ::HomebrewTool,
    ),
    ToolInfo(
        "ps5.notifications",
        mark("Notification manager"),
        mark("Adds shortcuts to the notification list of the PS5, for example to the debug settings or the web browser."),
        { AppIcons.Bell },
        ToolGroup.Connection,
        ps5,
        "notification2.db debug settings browser bookmarks shortcut",
        create = ::NotificationsTool,
    ),
    ToolInfo(
        "ps5.etahen",
        mark("etaHEN settings"),
        mark("Changes the settings of etaHEN on the PS5."),
        { AppIcons.SlidersHorizontal },
        ToolGroup.Connection,
        ps5,
        "configurator config.ini overlay kstuff shortcuts",
        create = ::EtaHenTool,
    ),
    ToolInfo(
        "ps5.app-database",
        mark("Block app updates"),
        mark("Stops the PS5 from asking for app updates, for example for YouTube."),
        { AppIcons.DatabaseZap },
        ToolGroup.Connection,
        ps5,
        "app database updater appinfo.db app.db param.json youtube",
        create = ::AppDatabaseTool,
    ),
    ToolInfo(
        "ps5.browser-app",
        mark("Web browser installer"),
        mark("Puts the web browser of the PS5 on its home screen."),
        { AppIcons.Globe },
        ToolGroup.Connection,
        ps5,
        "internet browser adder NPXS20102 NPXS40169 app.db",
        create = ::BrowserAppTool,
    ),
    ToolInfo(
        "ps5.youtube",
        mark("YouTube toolbox"),
        mark("Tools for the YouTube app with Y2JB: data file, USB update, new installation and payloads."),
        { AppIcons.Tv },
        ToolGroup.Connection,
        ps5,
        "y2jb yt2jb download0.dat lapse autoloader",
        create = ::YouTubeTool,
    ),
    ToolInfo(
        "ps5.patches",
        mark("Game updates"),
        mark("Finds and downloads official game updates from prosperopatches.com."),
        { AppIcons.CloudDownload },
        ToolGroup.Packages,
        ps5,
        "patches prosperopatches update pkg sc merge",
        create = ::UpdatesTool,
    ),
)
