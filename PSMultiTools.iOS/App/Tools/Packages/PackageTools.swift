/// Tools that show, check, merge and extract packages, and the one that signs the programs in them.
@MainActor
func packageTools() -> [ToolInfo] {
    [
        ToolInfo(
            "pkg.info", mark("Package info"), mark("Shows title, versions, pictures, files, parameters and trophies of a package."), .packageSearch, .packages, [.ps5, .ps4, .ps3, .psp, .vita],
            keywords: "PKG viewer details content id trophies icon background checksum PBP",
            accepts: [.ps3Package, .pspPackage, .vitaPackage, .ps4Package, .ps5Package, .pbp, .paramSfo, .ps3Folder, .pspFolder, .ps4Folder, .ps5Folder, .vitaFolder]
        ) { PackageInfoTool($0) },
        ToolInfo(
            "ps5.pkg.viewer", mark("PS5 package viewer"), mark("Shows title, pictures, param.json, tables and files of PS5 packages and saves individual parts."), .packageSearch, .packages, [.ps5],
            keywords: "pkg viewer reader entries chunks icon0 pic0", accepts: [.ps5Package]
        ) { Ps5ViewerTool($0) },
        ToolInfo(
            "pkg.merger", mark("Merge split packages"), mark("Merges the parts of PS4 and PS5 games and updates into one package."), .merge, .packages, [.ps4, .ps5],
            keywords: "pkg merger _sc.pkg _0.pkg join", accepts: [.ps5Package, .ps4Package]
        ) { PackageMergerTool($0) },
        ToolInfo(
            "ps5.pkg.check", mark("Check PS5 package"), mark("Shows whether kstuff accepts a package, whether its app can start and whether the file is damaged."), .packageCheck, .packages, [.ps5],
            keywords: "validate verify checksum damaged corrupt install error kstuff fpkg", accepts: [.ps5Package]
        ) { PackageCheckTool($0) },
        ToolInfo(
            "ps5.app-check", mark("Check PS5 app"), mark("Shows whether the app or game in a folder can start, and what keeps it from starting."), .rocket, .packages, [.ps5],
            keywords: "launch readiness start report eboot encrypted signed dump", accepts: [.ps5Folder]
        ) { AppCheckTool($0) },
        ToolInfo(
            "ps5.fself", mark("Fake sign programs"), mark("Adds a fake signature to all decrypted ELF, PRX and SPRX files of a game and restores the originals."), .signature, .system, [.ps5],
            keywords: "make_fself fself elf esbak", accepts: [.ps5Folder]
        ) { FakeSignTool($0) },
        ToolInfo(
            "ps5.disc", mark("PS5 disc backup"), mark("Joins the parts of a PS5 disc into one package and checks them with the checksums of the disc."), .disc3, .packages, [.ps5],
            keywords: "app.json app.crc app_0.pkg app_sc.pkg bluray dump merge verify", accepts: [.ps5DiscBackup]
        ) { DiscBackupTool($0) },
        ToolInfo(
            "ps5.pkg.extractor", mark("Extract PS5 package"),
            mark("Extracts fake-signed packages, other packages with their passcode, and pictures and details from store packages."), .packageOpen, .packages, [.ps5],
            keywords: "pkg extractor unpack passcode", accepts: [.ps5Package]
        ) { Ps5ExtractorTool($0) },
        ToolInfo(
            "ps4.pkg", mark("PS4 package extractor"), mark("Extracts the files of a fake package, or of a retail package with its passcode."), .packageOpen, .packages, [.ps4],
            keywords: "pkg fpkg extract unpack orbis passcode", accepts: [.ps4Package]
        ) { Ps4PackageTool($0) },
        ToolInfo(
            "ps3.pkg", mark("PS3 and PSP package extractor"), mark("Extracts all files of a package for PS3 or PSP."), .packageOpen, .packages, [.ps3, .psp],
            keywords: "PKG unpack decrypt", accepts: [.ps3Package, .pspPackage]
        ) { Ps3PackageTool($0) },
        ToolInfo(
            "vita.pkg", mark("PS Vita package extractor"),
            mark("Extracts games, updates, add-ons and themes for the PS Vita, and PSP and PS1 games for its emulator."), .packageOpen, .packages, [.vita],
            keywords: "pkg pkg2zip extract unpack zrif nonpdrm", accepts: [.vitaPackage, .pspPackage]
        ) { VitaPackageTool($0) },
        ToolInfo(
            "psp.pbp", mark("PBP packer"), mark("Unpacks a PBP file into its parts and builds a PBP from individual files."), .package, .packages, [.psp],
            keywords: "pbp eboot unpack pack sections zpbptool", accepts: [.pbp]
        ) { PbpTool($0) },
    ]
}
