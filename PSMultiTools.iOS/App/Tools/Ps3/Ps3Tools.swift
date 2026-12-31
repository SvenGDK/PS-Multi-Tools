/// Tools for the PS3, for firmware files of all consoles and for memory cards of the PS2.
@MainActor
func ps3Tools() -> [ToolInfo] {
    [
        ToolInfo(
            "ps3.webman", mark("webMAN MOD"), mark("Controls the PS3 with the commands and the web interface of webMAN MOD."), .globe, .connection, [.ps3],
            keywords: "mount eject insert shutdown restart reboot refresh XML install package theme temperature fan browser record games"
        ) { WebManTool($0) },
        ToolInfo(
            "ps3.netsrv", mark("Share with the PS3"), mark("Plays backups from this device on the PS3 over the network."), .server, .connection, [.ps3],
            keywords: "ps3netsrv server net0 network folder structure GAMES PS3ISO webMAN MOD virtual folders PS2ISO PSXISO PSPISO ROMS GAMEI PKG REDKEY BDISO DVDISO"
        ) { NetServerTool($0) },
        ToolInfo(
            "ps3.fix-tar", mark("TAR fixer"), mark("Writes the owner data that the PS3 updater expects into TAR archives."), .fileArchive, .system, [.ps3],
            keywords: "fix_tar update_files firmware PUP", accepts: [.tar]
        ) { FixTarTool($0) },
        ToolInfo(
            "ps3.pup", mark("PS3 firmware unpacker"), mark("Unpacks a PS3UPDAT.PUP with all archives inside."), .archiveArrowDown, .system, [.ps3],
            keywords: "PUP pupunpack update_files firmware", accepts: [.ps3Update]
        ) { FirmwareTool($0, .ps3) },
        ToolInfo(
            "ps3.self", mark("SELF reader"), mark("Shows the header of signed PS3 programs."), .fileSearch, .system, [.ps3],
            keywords: "readself SPRX EBOOT.BIN fself program information", accepts: [.signedElf]
        ) { SelfTool($0) },
        ToolInfo(
            "pup.extractor", mark("PUP unpacker"), mark("Splits a decrypted PS4 or PS5 update into its parts."), .fileOutput, .system, [.ps4, .ps5],
            keywords: "pup update firmware unpack dec", accepts: [.ps4Update, .ps5Update]
        ) { FirmwareTool($0, .ps4AndPs5) },
        ToolInfo(
            "ps2.memorycard", mark("Memory cards"), mark("Opens, creates and formats images of PS2 memory cards and copies saved games to and from them."), .memoryStick,
            .drives, [.ps2], keywords: "VMC PCSX2 vm2 save game mcd ps2 bin OPL Open PS2 Loader Speicherkarte", accepts: [.memoryCard]
        ) { MemoryCardTool($0) },
    ]
}
