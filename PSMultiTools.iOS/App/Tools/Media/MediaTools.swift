/// Tools for the sounds, videos, pictures and libraries of games and system apps.
@MainActor
func mediaTools() -> [ToolInfo] {
    [
        ToolInfo(
            "sound.at9", mark("AT9 sounds"), mark("Plays AT9 and WAV sounds and saves AT9 sounds as WAV."), .fileMusic, .sound, [.ps5, .ps4],
            keywords: "atrac9 snd0.at9 wav music home screen player converter", accepts: [.atrac9, .wave]
        ) { SoundTool($0) },
        ToolInfo(
            "ps5.assets", mark("Game assets"), mark("Shows the videos, sounds, pictures and fonts of a game folder."), .images, .files, [.ps5],
            keywords: "browser preview dds mp4 webm ogg ttf", accepts: [.ps5Folder, .ps4Folder]
        ) { AssetsTool($0) },
        ToolInfo(
            "rco.extractor", mark("Resource files (RCO)"), mark("Shows and extracts pictures, sounds and texts of PS Vita, PS4 and PS5 system apps."), .images, .system, [.ps5, .ps4, .vita],
            keywords: "rco extractor cxml dds vag resource container dump", accepts: [.resource]
        ) { ResourceTool($0) },
        ToolInfo(
            "ps5.self", mark("SELF decrypter"), mark("Sends a decrypter or dumper payload to the PS5 and shows its output."), .lockOpen, .connection, [.ps5],
            keywords: "self dumper decrypt payload elf"
        ) { SelfDecrypterTool($0) },
        ToolInfo(
            "ps5.bps", mark("Library patcher"), mark("Applies and creates BPS patches for decrypted PRX libraries and patches libc for firmware 6.xx."), .puzzle, .system, [.ps5],
            keywords: "bps prx sprx rom patcher libc", accepts: [.bpsPatch]
        ) { LibraryPatchTool($0) },
        ToolInfo(
            "ps5.backporter", mark("Backport"), mark("Lowers the SDK version of decrypted games, so they start on older firmware."), .clockFading, .system, [.ps5],
            keywords: "backporter sdk downgrade fakelib", accepts: [.ps5Folder]
        ) { BackportTool($0) },
    ]
}
