package com.psmultitools.app.tools.editors

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.json.JsonFileType
import com.psmultitools.core.text.mark

/** Editors for the files that describe a game, and tools that work with these values. */
internal fun editorTools(): List<ToolInfo> = listOf(
    ToolInfo(
        "sfo.editor",
        mark("PARAM.SFO editor"),
        mark("Creates and edits PARAM.SFO files with title, IDs, versions and attributes."),
        { AppIcons.SlidersHorizontal },
        ToolGroup.Editors,
        listOf(ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PSP, ConsoleId.Vita),
        "SFO PSF attribute title id resolution category",
        setOf(FileKind.ParamSfo, FileKind.Ps3Folder, FileKind.PspFolder, FileKind.Ps4Folder, FileKind.VitaFolder),
        ::SfoEditorTool,
    ),
    ToolInfo(
        "ps5.param",
        mark("param.json editor"),
        mark("Creates and edits the param.json of PS5 apps: titles, versions, age limits and all other values."),
        { AppIcons.FileBraces },
        ToolGroup.Editors,
        listOf(ConsoleId.PS5),
        "title language firmware content id json metadata",
        setOf(FileKind.ParamJson, FileKind.Ps5Folder),
    ) { JsonEditorTool(it, JsonFileType.param) },
    ToolInfo(
        "ps5.manifest",
        mark("manifest.json editor"),
        mark("Creates and edits the manifest.json of PS5 system apps."),
        { AppIcons.FileCode },
        ToolGroup.Editors,
        listOf(ConsoleId.PS5),
        "react native rnps json",
        setOf(FileKind.ManifestJson),
    ) { JsonEditorTool(it, JsonFileType.manifest) },
    ToolInfo(
        "files.rename",
        mark("Rename backups"),
        mark("Renames folders, packages and disc images by title, ID, region or version, with preview and undo."),
        { AppIcons.TextCursorInput },
        ToolGroup.Files,
        listOf(ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PS5, ConsoleId.PS1, ConsoleId.PS2, ConsoleId.PSP, ConsoleId.Vita),
        "batch rename redump dkeydb region languages gametitle gameid names organize webman",
        setOf(FileKind.OtherFolder, FileKind.Ps3Folder, FileKind.Ps4Folder, FileKind.Ps5Folder, FileKind.PspFolder, FileKind.VitaFolder),
        ::RenameTool,
    ),
    ToolInfo(
        "ps4.psn-info",
        mark("Store details"),
        mark("Shows the PlayStation Store entry of a package by its content ID."),
        { AppIcons.Globe },
        ToolGroup.Packages,
        listOf(ConsoleId.PS4),
        "psn store product price description picture",
        setOf(FileKind.Ps4Package),
        ::StoreTool,
    ),
)
