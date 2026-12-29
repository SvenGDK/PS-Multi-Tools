package com.psmultitools.app.tools.builder

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.text.mark

internal fun builderTools(): List<ToolInfo> = listOf(
    ToolInfo(
        "ps5.pkg.builder",
        mark("Build PS5 package"),
        mark("Packs the folder of an app or game into a fake-signed package and signs its programs."),
        { AppIcons.PackagePlus },
        ToolGroup.Packages,
        listOf(ConsoleId.PS5),
        "pkg builder create pack fpkg debug add-on dlc",
        setOf(FileKind.Ps5Folder),
        ::BuilderTool,
    ),
    ToolInfo(
        "ps5.shortcut",
        mark("Home screen shortcut"),
        mark("Creates a small PS5 app that opens a web page, a homebrew app or a system page."),
        { AppIcons.Link },
        ToolGroup.Packages,
        listOf(ConsoleId.PS5),
        "shortcut pkg creator url deeplink homebrew media app web",
        create = ::ShortcutTool,
    ),
)
