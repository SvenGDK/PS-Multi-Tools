/// Sends packages, finds consoles and copies their screenshots.
@MainActor
func senderTools() -> [ToolInfo] {
    [
        ToolInfo(
            "ps5.pkg-sender", mark("PKG sender"), mark("Installs packages on a PS4 or PS5 over the network, one or several in a row. Web addresses work, too."),
            .packagePlus, .connection, [.ps5, .ps4], keywords: "remote direct package installer rpi dpi etahen goldhen install web server url fpkg", accepts: [.ps4Package, .ps5Package]
        ) { SenderTool($0) },
        ToolInfo(
            "net.find-consoles", mark("Find consoles"), mark("Searches your network for a PS3, PS4 or PS5 and saves the address for all tools."),
            .satelliteDish, .connection, [.ps5, .ps4, .ps3], keywords: "scan search ip address discovery network"
        ) { FinderTool($0) },
        ToolInfo(
            "net.captures", mark("Screenshots and videos"), mark("Copies the screenshots and videos of a PS4 or PS5 to this device."),
            .images, .connection, [.ps5, .ps4], keywords: "capture gallery media share pictures photos clips recordings hdr jxr webm mp4 jpg"
        ) { CapturesTool($0) },
    ]
}

/// The tools that exchange files, payloads and logs with a console in the home network.
@MainActor
func connectionTools() -> [ToolInfo] {
    [
        ToolInfo(
            "ftp.browser", mark("FTP browser"), mark("Copies, renames and deletes files on a console over FTP."),
            .folderSync, .connection, [.ps5, .ps4, .ps3], keywords: "file manager upload download explorer webMAN GoldHEN etaHEN ftpsrv"
        ) { FtpTool($0) },
        ToolInfo(
            "payload.sender", mark("Payload sender"), mark("Sends payloads to a PS4 or PS5, one or several in a row, and PS2 games to the mast1c0re loader."),
            .send, .connection, [.ps5, .ps4], keywords: "elf bin jar js lua dispatcher loader goldhen etahen mast1c0re inject", accepts: [.elf, .payload, .javaScript, .ps2Iso]
        ) { PayloadTool($0) },
        ToolInfo(
            KernelLogTool.id, mark("Kernel log"), mark("Shows the kernel log of the PS5 live, with colored words and filters."),
            .scrollText, .connection, [.ps5], keywords: "klog klogsrv debug"
        ) { KernelLogTool($0) },
        ToolInfo(
            "ps5.ftp-dump", mark("FTP dump"), mark("Copies the running game, a disc, any folder or the system libraries from the PS5 to this device."),
            .hardDriveDownload, .connection, [.ps5], keywords: "grabber dumper backup metadata trophies self libraries sprx"
        ) { FtpDumpTool($0) },
        ToolInfo(
            "ps5.status", mark("Console info and quick actions"), mark("Reads model, versions, temperatures and disc data, turns kstuff off and on, and clears the error history."),
            .gauge, .connection, [.ps5], keywords: "authid serial temperature shsrv telnet disc info kstuff toggle spoof firmware error history websrv"
        ) { StatusTool($0) },
        ToolInfo(
            "ps5.ports", mark("Port check"), mark("Shows which services of the PS5 answer."),
            .network, .connection, [.ps5], keywords: "port checker open closed elf ftp klog"
        ) { PortsTool($0) },
    ]
}
