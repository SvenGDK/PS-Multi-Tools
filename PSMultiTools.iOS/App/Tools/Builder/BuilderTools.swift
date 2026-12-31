@MainActor
func builderTools() -> [ToolInfo] {
    [
        ToolInfo(
            "ps5.pkg.builder", mark("Build PS5 package"), mark("Packs the folder of an app or game into a fake-signed package and signs its programs."), .packagePlus, .packages,
            [.ps5], keywords: "pkg builder create pack fpkg debug add-on dlc", accepts: [.ps5Folder]
        ) { BuilderTool($0) },
        ToolInfo(
            "ps5.shortcut", mark("Home screen shortcut"), mark("Creates a small PS5 app that opens a web page, a homebrew app or a system page."), .link, .packages, [.ps5],
            keywords: "shortcut pkg creator url deeplink homebrew media app web"
        ) { ShortcutTool($0) },
    ]
}
