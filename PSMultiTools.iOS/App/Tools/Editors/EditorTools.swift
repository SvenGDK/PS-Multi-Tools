/// Editors for the files that describe a game, and tools that work with these values.
@MainActor
func editorTools() -> [ToolInfo] {
    [
        ToolInfo(
            "sfo.editor", mark("PARAM.SFO editor"), mark("Creates and edits PARAM.SFO files with title, IDs, versions and attributes."), .slidersHorizontal, .editors,
            [.ps3, .ps4, .psp, .vita], keywords: "SFO PSF attribute title id resolution category", accepts: [.paramSfo, .ps3Folder, .pspFolder, .ps4Folder, .vitaFolder]
        ) { SfoEditorTool($0) },
        ToolInfo(
            "ps5.param", mark("param.json editor"), mark("Creates and edits the param.json of PS5 apps: titles, versions, age limits and all other values."), .fileBraces,
            .editors, [.ps5], keywords: "title language firmware content id json metadata", accepts: [.paramJson, .ps5Folder]
        ) { JsonEditorTool($0, .param) },
        ToolInfo(
            "ps5.manifest", mark("manifest.json editor"), mark("Creates and edits the manifest.json of PS5 system apps."), .fileCode, .editors, [.ps5],
            keywords: "react native rnps json", accepts: [.manifestJson]
        ) { JsonEditorTool($0, .manifest) },
        ToolInfo(
            "files.rename", mark("Rename backups"), mark("Renames folders, packages and disc images by title, ID, region or version, with preview and undo."), .textCursorInput,
            .files, [.ps3, .ps4, .ps5, .ps1, .ps2, .psp, .vita], keywords: "batch rename redump dkeydb region languages gametitle gameid names organize webman",
            accepts: [.otherFolder, .ps3Folder, .ps4Folder, .ps5Folder, .pspFolder, .vitaFolder]
        ) { RenameTool($0) },
        ToolInfo(
            "ps4.psn-info", mark("Store details"), mark("Shows the PlayStation Store entry of a package by its content ID."), .globe, .packages, [.ps4],
            keywords: "psn store product price description picture", accepts: [.ps4Package]
        ) { StoreTool($0) },
    ]
}
