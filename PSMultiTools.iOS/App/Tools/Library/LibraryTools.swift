@MainActor
func libraryTools() -> [ToolInfo] {
    [
        ToolInfo(
            "library", mark("Library"), mark("Shows the games, packages and disc images in your folders with covers and details."), .layoutGrid, .files,
            [.ps1, .ps2, .ps3, .ps4, .ps5, .psp, .vita], keywords: "games backups covers collection iso pkg folders"
        ) { LibraryTool($0) },
    ]
}
