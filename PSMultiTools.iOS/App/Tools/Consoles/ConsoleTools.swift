private let onPs5: [ConsoleId] = [.ps5]

/// The tools that manage homebrew, databases and settings of a PS5, and the search for game updates.
@MainActor
func consoleTools() -> [ToolInfo] {
    [
        ToolInfo(
            "ps5.websrv", mark("Homebrew manager"), mark("Installs and edits the homebrew of the websrv payload."), .gamepad2, .connection, onPs5,
            keywords: "webman websrv homebrew roms emulator retroarch start page file browser"
        ) { HomebrewTool($0) },
        ToolInfo(
            "ps5.notifications", mark("Notification manager"), mark("Adds shortcuts to the notification list of the PS5, for example to the debug settings or the web browser."),
            .bell, .connection, onPs5, keywords: "notification2.db debug settings browser bookmarks shortcut"
        ) { NotificationsTool($0) },
        ToolInfo(
            "ps5.etahen", mark("etaHEN settings"), mark("Changes the settings of etaHEN on the PS5."), .slidersHorizontal, .connection, onPs5,
            keywords: "configurator config.ini overlay kstuff shortcuts"
        ) { EtaHenTool($0) },
        ToolInfo(
            "ps5.app-database", mark("Block app updates"), mark("Stops the PS5 from asking for app updates, for example for YouTube."), .databaseZap, .connection, onPs5,
            keywords: "app database updater appinfo.db app.db param.json youtube"
        ) { AppDatabaseTool($0) },
        ToolInfo(
            "ps5.browser-app", mark("Web browser installer"), mark("Puts the web browser of the PS5 on its home screen."), .globe, .connection, onPs5,
            keywords: "internet browser adder NPXS20102 NPXS40169 app.db"
        ) { BrowserAppTool($0) },
        ToolInfo(
            "ps5.youtube", mark("YouTube toolbox"), mark("Tools for the YouTube app with Y2JB: data file, USB update, new installation and payloads."), .tv, .connection, onPs5,
            keywords: "y2jb yt2jb download0.dat lapse autoloader"
        ) { YouTubeTool($0) },
        ToolInfo(
            "ps5.patches", mark("Game updates"), mark("Finds and downloads official game updates from prosperopatches.com."), .cloudDownload, .packages, onPs5,
            keywords: "patches prosperopatches update pkg sc merge"
        ) { UpdatesTool($0) },
    ]
}
